# Claude Code Isolation Kit — Dependencies

## 项目状态

架构版本 V2.1。

部署资源包处于 Alpha 阶段。

尚未完成组合兼容性测试和生产安全验收。

## 候选版本

| 组件 | 参考版本 | 使用位置 |
|---|---|---|
| VirtualBox | 7.2.24 | 宿主机 |
| OPNsense CE | 26.7.11 | 网关虚拟机 |
| Debian | 13.8 amd64 | 工作虚拟机 |
| WireGuard | 对应网关发行版提供的版本 | 网关 |
| Python | 3.13 系列 | 工作虚拟机 |
| nftables | 1.1.3 系列 | 工作虚拟机 |
| python3-dnspython | 2.7 系列 | 工作虚拟机 |
| systemd | 257 系列 | 工作虚拟机 |
| iproute2 | 6.15 系列 | 工作虚拟机 |
| ifupdown | 0.8.44 系列 | 工作虚拟机 |
| nginx | 1.26 系列 | 独立观察服务器 |
| Claude Code | 2.1.358 参考基线 | 工作虚拟机 |

以上为设计参考版本。

部署时应检查官方维护状态及安全更新，记录实际安装版本。

## 工作虚拟机运行依赖

- python3
- python3-dnspython
- nftables
- iproute2
- systemd
- ifupdown
- ca-certificates
- util-linux
- coreutils
- bash

验收工具：

- tcpdump
- curl
- dnsutils

## 官方来源

VirtualBox：

https://www.virtualbox.org/

https://download.virtualbox.org/virtualbox/

OPNsense：

https://opnsense.org/download/

https://docs.opnsense.org/

Debian：

https://www.debian.org/releases/trixie/

https://packages.debian.org/trixie/

WireGuard：

https://www.wireguard.com/

Claude Code：

https://code.claude.com/docs/en/setup

https://code.claude.com/docs/en/network-config

https://github.com/anthropics/claude-code/releases

nftables：

https://manpages.debian.org/trixie/nftables/nft.8.en.html

nginx：

https://nginx.org/en/docs/

## 硬件规划

网关虚拟机建议以 4 GB RAM 和 40 GB SSD 为起点。

工作虚拟机建议配置 4 至 8 GB RAM 和 40 至 80 GB 磁盘。

宿主机额外预留操作系统、虚拟化和其他工作的资源。

## 第三方软件

资源包不包含第三方安装镜像、账户、许可证密钥和网络凭据。

使用者应从相应官方渠道取得软件并验证签名或校验信息。
