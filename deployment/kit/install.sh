#!/usr/bin/env bash

set -Eeuo pipefail

umask 077

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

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

[[ "${1:-}" == "--dedicated-offline-vm" ]] ||
    fail "Read INSTALL.md before installation"

[[ -z "${SSH_CONNECTION:-}" ]] ||
    fail "Use the dedicated VM console"

cd "$ROOT"

[[ -f SHA256SUMS && ! -L SHA256SUMS ]] ||
    fail "Use the official deployment ZIP"

sha256sum --check --strict SHA256SUMS ||
    fail "Integrity verification failed"

[[ -r /etc/os-release ]] ||
    fail "Missing operating system identification"

. /etc/os-release

[[ "${ID:-}" == "debian" ]] ||
    fail "Debian required"

[[ "${VERSION_ID:-}" == "13" ]] ||
    fail "Debian 13 required"

for command in \
    python3 nft ip systemctl \
    systemd-detect-virt sysctl \
    sha256sum install cp flock
do
    command -v "$command" >/dev/null ||
        fail "Missing dependency: $command"
done

[[ "$(systemd-detect-virt --vm)" == "oracle" ]] ||
    fail "VirtualBox guest required"

[[ -x /usr/sbin/nft && -x /usr/sbin/ip ]] ||
    fail "Unexpected network tool location"

/usr/bin/python3 -I -c \
    'import dns.resolver, tomllib, ssl' ||
    fail "Missing Python dependencies"

exec 9>/run/cc-isolation-install.lock

flock -n 9 ||
    fail "Another package operation is running"

for path in \
    "$APP" \
    "$CONF" \
    "$BACKUP" \
    "$UNITS/cc-lock.service" \
    "$UNITS/cc-egress-guard.service" \
    "$DROPIN/90-cc-isolation.conf" \
    /etc/sysctl.d/90-cc-isolation.conf
do
    [[ ! -e "$path" && ! -L "$path" ]] ||
        fail "Existing destination: $path"
done

[[ ! -L "$DROPIN" ]] ||
    fail "Unexpected networking drop-in link"

for path in /etc/network/interfaces /etc/resolv.conf
do
    [[ -f "$path" && ! -L "$path" ]] ||
        fail "A regular static network configuration is required"
done

for service in \
    NetworkManager.service \
    systemd-networkd.service \
    systemd-resolved.service \
    firewalld.service \
    nftables.service \
    ufw.service \
    docker.service \
    cloud-init.service
do
    if systemctl is-active --quiet "$service"; then
        fail "Active conflicting service: $service"
    fi

    state="$(systemctl is-enabled "$service" 2>/dev/null || true)"

    case "$state" in
        enabled|enabled-runtime|linked|linked-runtime|alias)
            fail "Enabled conflicting service: $service"
            ;;
    esac
done

/usr/bin/python3 -I - <<'PY'
import json
import subprocess

def ip(*args):
    return json.loads(
        subprocess.check_output(
            ["/usr/sbin/ip", "-j", *args],
            text=True,
        )
    )

links = [
    item for item in ip("link", "show")
    if item["ifname"] != "lo"
]

if len(links) != 1:
    raise SystemExit("Exactly one external interface required")

link = links[0]

if link["ifname"] != "enp0s3":
    raise SystemExit("Expected interface enp0s3")

if "LOWER_UP" in link.get("flags", []):
    raise SystemExit("Disconnect the virtual cable first")

if ip("-4", "route", "show", "default"):
    raise SystemExit("Unexpected IPv4 default route")

if ip("-6", "route", "show", "default"):
    raise SystemExit("Unexpected IPv6 default route")
PY

existing_rules="$(nft list ruleset)" ||
    fail "Unable to inspect firewall"

[[ -z "$existing_rules" ]] ||
    fail "Existing firewall requires manual review"

nft --check -f workstation/lock.nft ||
    fail "Lock rule validation failed"

install -d -m 0700 "$BACKUP"

cp -a /etc/network/interfaces "$BACKUP/interfaces"

cp -a /etc/resolv.conf "$BACKUP/resolv.conf"

cp VERSION "$BACKUP/version"

touch "$BACKUP/prepared"

trap '
    echo "Installation interrupted."
    echo "Keep the virtual network cable disconnected."
    echo "Review the rollback section in INSTALL.md."
' ERR

install -d -m 0755 "$APP"
install -d -m 0700 "$CONF"
install -d -m 0755 "$DROPIN"

install -m 0755 \
    workstation/guard.py \
    "$APP/guard.py"

install -m 0644 \
    workstation/lock.nft \
    "$APP/lock.nft"

install -m 0600 \
    config/site.toml.example \
    "$CONF/site.toml"

install -m 0644 \
    workstation/cc-lock.service \
    "$UNITS/cc-lock.service"

install -m 0644 \
    workstation/cc-egress-guard.service \
    "$UNITS/cc-egress-guard.service"

cat > "$DROPIN/90-cc-isolation.conf" <<'EOF'
[Unit]
Requires=cc-lock.service
After=cc-lock.service
EOF

chmod 0644 "$DROPIN/90-cc-isolation.conf"

cat > /etc/sysctl.d/90-cc-isolation.conf <<'EOF'
net.ipv4.ip_forward = 0
net.ipv6.conf.all.forwarding = 0
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.all.accept_ra = 0
net.ipv6.conf.default.accept_ra = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
EOF

chmod 0644 /etc/sysctl.d/90-cc-isolation.conf

cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback
EOF

chmod 0644 /etc/network/interfaces

cat > /etc/resolv.conf <<'EOF'
nameserver 192.0.2.53
options timeout:2 attempts:1
EOF

chmod 0644 /etc/resolv.conf

sysctl -p /etc/sysctl.d/90-cc-isolation.conf

systemctl daemon-reload

systemctl enable cc-lock.service

systemctl start cc-lock.service

systemctl is-active --quiet cc-lock.service ||
    fail "Boot lock failed"

nft list table inet cc_isolation >/dev/null ||
    fail "Firewall table missing"

sha256sum \
    "$APP/guard.py" \
    "$APP/lock.nft" \
    "$UNITS/cc-lock.service" \
    "$UNITS/cc-egress-guard.service" \
    "$DROPIN/90-cc-isolation.conf" \
    /etc/sysctl.d/90-cc-isolation.conf \
    > "$BACKUP/managed.sha256"

touch "$BACKUP/installed"

trap - ERR

printf '%s\n' \
    'Installation finished in LOCKED mode.' \
    'Business networking remains disabled.' \
    'Review INSTALL.md before connecting the virtual cable.'
