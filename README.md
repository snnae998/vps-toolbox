# VPS 一键工具箱

新机器到手，一条命令搞定初始化、安全加固、存储守护和送中检测。

## 一键使用

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/vps-toolbox.sh)
```

## 菜单

```
=================================
  VPS 一键工具箱
=================================
1. 一键初始化你的VPS
2. 一键加固你的VPS
3. 存储守护（每周自动清理）
4. 单、多线程测速
5. TcpQuality
6. NodeQuality
7. 一键Snell
8. X-UI
9. 一键检测送中
10. CF隧道升级
11. SSH登录提醒
12. VLESS Reality
13. 重装 Debian 13
0. 退出
=================================
```

## 1. 一键初始化你的VPS

进子菜单，可单跑某一项，也可全部运行：

| 序号 | 功能 | 说明 |
|---|---|---|
| 1 | 改主机名 | 输入新主机名，写入 `/etc/hostname` 并立即生效（留空跳过） |
| 2 | 装基础工具 | 安装 curl、wget、unzip |
| 3 | IPv4优先 | 修改 `/etc/gai.conf`，优先使用 IPv4 |
| 4 | IPv6检查修复 | 检查 IPv6 是否正常，坏了自动禁用 |
| 5 | 时间同步修复 | 检查 NTP 同步，未同步自动安装并开启 |
| 6 | 开启BBR | 检查 TCP 拥塞控制，未开启自动启用 BBR |
| 7 | 改时区 | 设置时区为 Asia/Shanghai |
| 8 | 设置DNS | 设为 1.1.1.1 / 8.8.8.8，自动适配 dhcpcd、systemd-resolved 或直改 resolv.conf，重启不丢失 |
| 9 | 系统更新 | 非交互 `apt upgrade`，配置文件一律保留本地版本，全程不弹窗 |
| 10 | 全部运行 | 依次执行 1–9 |

## 2. 一键加固你的VPS

调用 [key.sh](https://github.com/snnae998/key.sh)，提供交互菜单：

- SSH 密钥登录管理
- 密码登录开关
- Fail2Ban 防护
- SSH 端口修改

## 3. 存储守护

部署每周定时清理（每周一 06:06），自动清理：

- apt 缓存与无用包（`autoremove` / `clean` / `autoclean`）
- systemd 日志（只保留 100M / 7 天）
- 无用的 Docker 镜像与容器日志

防止磁盘被日志和缓存撑爆。

## 4. 单、多线程测速

调用 [TaierSpeedtest](https://github.com/MiaM1ku/taierspeedtest)，单线程与多线程下载测速。

## 5. TcpQuality

调用 [TcpQuality](https://github.com/ibsgss/TcpQuality)，测试 TCP 线路质量（回程路由、丢包、延迟）。

## 6. NodeQuality

调用 [NodeQuality](https://run.NodeQuality.com)，节点综合质量测试（IP 质量、硬件、网络、回程路由、端口）。

## 7. 一键Snell

下载并运行 Snell 一键安装脚本（`https://git.io/Snell.sh`），在 VPS 上部署 Snell 代理服务。

## 8. X-UI

调用 [X-UI](https://github.com/FranzKafkaYu/x-ui) 安装脚本，部署 Xray 可视化管理面板。

## 9. 一键检测送中

调用本仓库的 [songzhong.sh](songzhong.sh)，Google 与 Meta 并列判定本机出口地区：Google 用 YouTube Premium（与 xykt IPQuality 同一口径，查 `www.google.cn` 信号）+ Play 商店双信号；Meta 用 Instagram 首页 SSR 的 `PolarisSiteData country_code`（机制借鉴 magicno meta-locate），本地 DNS 与 DoH 直连双通道对照并标注 DNS 是否改写，Meta 与 Google 判定不一致标「异常」单独一行。IPv4 / IPv6 分开检测并显示各自出口 IP；取不到信号时明确提示无法判定，不会误报。

也可单独运行：

```bash
bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/songzhong.sh)
```

## 10. CF隧道升级

调用本仓库的 [cloudflared-upgrade.sh](cloudflared-upgrade.sh)，把 cloudflared 平滑升级到最新版（当前 2026.11.2），覆盖 Docker / Compose / Systemd / OpenRC / 纯二进制五种部署。先起临时进程接管隧道再替换，升级过程不断连；新版带 GitHub digest 校验、失败自动回滚、检测到多种部署时拒绝猜测。

也可单独运行：

```bash
bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/cloudflared-upgrade.sh)
```

常用参数：`--mode docker|systemd` 指定部署方式，`--service <服务名>` / `--container <容器名>` 指定目标，`--skip-version-check` 强制重装。

## 11. SSH登录提醒

调用本仓库的 [tg-ssh-alert.sh](tg-ssh-alert.sh)，每次有人 SSH 登录这台 VPS，Telegram 立刻收到一条提醒（服务器、登录用户、来源 IP、时间）。机制是 PAM `pam_exec` 钩子：只在登录成功后触发，钩子是 `optional`、通知脚本任何情况下都 `exit 0`，TG 挂了也不会挡住登录。机器人 Token 和用户 ID 只存本机 `/etc/tg-ssh-alert.conf`（仅 root 可读），安装前会先发一条测试消息验证 Token。

也可单独运行：

```bash
bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/tg-ssh-alert.sh)
```

## 12. VLESS Reality

调用 [reality.sh](reality.sh)，部署 VLESS Reality 节点。

## 13. 重装 Debian 13

调用 [debian13-minimal-dd](https://github.com/snnae998/debian13-minimal-dd) 的 `dd-install.sh`（工具箱 v1.0.6）。子菜单先展示当前系统、IP、磁盘列表与将要发生什么，再选模式：

1. kexec 一键重装（推荐：运行系统中直接跑，内存写盘；缺 kexec-tools 自动装）
2. 救援模式 DD（当前已在救援系统、目标盘未挂载时用；传钥匙、检测端口与静态参数）
3. 手动贴 SSH 公钥后 kexec 一键重装

随后显式选盘、汇总复述确认，脚本内仍需输入 `YES`；任意一步可取消。默认自动带入当前 `authorized_keys`、保留主机指纹、root 密码锁定；静态 IPv4/IPv6（含 /32 on-link 网关）自动检测注入。**重装会清空目标盘，操作前先备份业务。**

## 适用系统

- Debian / Ubuntu（apt）
- 需要 root 权限运行

## 致谢

- 存储守护清理脚本源自 [vps99.sh](https://github.com/snnae998/vps99.sh)
- SSH 加固脚本：[key.sh](https://github.com/snnae998/key.sh)
- 单、多线程测速：[TaierSpeedtest](https://github.com/MiaM1ku/taierspeedtest)
- TCP 线路质量测试：[TcpQuality](https://github.com/ibsgss/TcpQuality)
- 节点综合质量测试：[NodeQuality](https://github.com/LloydAsp/NodeQuality)
- Snell 一键安装：[Snell.sh](https://git.io/Snell.sh)
- Xray 可视化面板：[X-UI](https://github.com/FranzKafkaYu/x-ui)
- 送中检测：本仓库 songzhong.sh（判定口径同 [xykt IPQuality](https://github.com/xykt/IPQuality)）
