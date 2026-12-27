#!/usr/bin/env bash

set -Eeuo pipefail

umask 077

APP="/opt/cc-isolation"
CONF="/etc/cc-isolation"
BACKUP="/var/lib/cc-isolation-backup"
UNITS="/etc/systemd/system"
DROPIN="${UNITS}/networking.service.d"

fail() {
    printf 'ERROR: %s\n' "$1" >&2
    exit 1
}

[[ "$EUID" -eq 0 ]] ||
    fail "Root required"

[[ "${1:-}" == "--restore-offline-baseline" ]] ||
    fail "Explicit offline rollback confirmation required"

[[ -z "${SSH_CONNECTION:-}" ]] ||
    fail "Use the VM console"

[[ "$(systemd-detect-virt --vm)" == "oracle" ]] ||
    fail "VirtualBox guest required"

exec 9>/run/cc-isolation-install.lock

flock -n 9 ||
    fail "Another package operation is running"

for directory in "$APP" "$CONF" "$BACKUP" "$DROPIN"
do
    [[ -d "$directory" && ! -L "$directory" ]] ||
        fail "Missing or unsafe directory"
done

for file in \
    "$BACKUP/interfaces" \
    "$BACKUP/resolv.conf" \
    "$BACKUP/version" \
    "$BACKUP/installed" \
    "$BACKUP/managed.sha256"
do
    [[ -f "$file" && ! -L "$file" ]] ||
        fail "Incomplete backup. Use the offline VM snapshot."
done

[[ "$(cat "$BACKUP/version")" == "0.2.0-alpha.1" ]] ||
    fail "Unexpected deployment version"

[[ ! -e "$BACKUP/restored" ]] ||
    fail "Already restored"

[[ ! -e "$BACKUP/last-state" ]] ||
    fail "An interrupted rollback requires review"

for target in \
    /etc/network/interfaces \
    /etc/resolv.conf \
    "$APP/guard.py" \
    "$APP/lock.nft" \
    "$CONF/site.toml" \
    "$UNITS/cc-lock.service" \
    "$UNITS/cc-egress-guard.service" \
    "$DROPIN/90-cc-isolation.conf" \
    /etc/sysctl.d/90-cc-isolation.conf
do
    [[ ! -L "$target" ]] ||
        fail "Unexpected symbolic link"
done

/usr/bin/python3 -I - <<'PY'
import json
import subprocess

links = json.loads(
    subprocess.check_output(
        ["/usr/sbin/ip", "-j", "link", "show"],
        text=True,
    )
)

external = [
    item for item in links
    if item["ifname"] != "lo"
]

if len(external) != 1:
    raise SystemExit("Unexpected interface count")

if external[0]["ifname"] != "enp0s3":
    raise SystemExit("Unexpected interface")

if "LOWER_UP" in external[0].get("flags", []):
    raise SystemExit("Disconnect the virtual cable before rollback")
PY

sha256sum --check --strict "$BACKUP/managed.sha256" ||
    fail "Managed files changed. Use the offline snapshot."

systemctl stop cc-egress-guard.service

/usr/sbin/ip link set dev enp0s3 down

/usr/sbin/nft -f "$APP/lock.nft"

if systemctl is-active --quiet cc-egress-guard.service; then
    fail "Guard is still running"
fi

systemctl disable cc-lock.service

systemctl stop cc-lock.service

install -d -m 0700 "$BACKUP/last-state"

cp -a /etc/network/interfaces "$BACKUP/last-state/interfaces"

cp -a /etc/resolv.conf "$BACKUP/last-state/resolv.conf"

if [[ -f "$CONF/site.toml" ]]; then
    cp -a "$CONF/site.toml" "$BACKUP/last-state/site.toml"
fi

cp -a "$BACKUP/interfaces" /etc/network/interfaces

cp -a "$BACKUP/resolv.conf" /etc/resolv.conf

rm -f -- \
    "$UNITS/cc-lock.service" \
    "$UNITS/cc-egress-guard.service" \
    "$DROPIN/90-cc-isolation.conf" \
    /etc/sysctl.d/90-cc-isolation.conf \
    "$APP/guard.py" \
    "$APP/lock.nft" \
    "$CONF/site.toml"

rmdir "$APP" 2>/dev/null || true
rmdir "$CONF" 2>/dev/null || true

systemctl daemon-reload

touch "$BACKUP/restored"

printf '%s\n' \
    'Original network configuration files restored.' \
    'Backups have been retained.' \
    'Keep the virtual cable disconnected.' \
    'An offline cold restart is required before reusing the guest.'
