#!/bin/bash
# 工具箱版本号：每次改动递增，菜单标题显示，用户可据此确认跑的是哪一版
TOOLBOX_VERSION="v1.1.2"
# ============================================================
# VPS 一键工具箱
# 1. 一键初始化你的VPS（全自动/单项可选）
# 2. 一键加固你的VPS（SSH安全，交互菜单）
# 3. 存储守护（每周自动清理）
# 4. 单、多线程测速（TaierSpeedtest）
# 5. TcpQuality（TCP 线路质量测试）
# 6. NodeQuality（节点综合质量测试）
# 7. 一键Snell（安装 Snell 代理）
# 8. X-UI（安装 X-UI 面板）
# 9. 一键检测送中（Google/Meta 判定 + 流媒体/AI 解锁网格）
# 10. CF隧道升级（平滑升级 cloudflared，Docker/Compose/Systemd/OpenRC）
# 11. SSH登录提醒（Telegram 实时监控 SSH 登录）
# 12. VLESS Reality（sing-box Reality 节点一键管理）
# 13. 重装 Debian 13（自有 DD 镜像：kexec 一键 / 救援 DD，钥匙注入+主机钥匙保留）
# ============================================================

# --- 初始化子功能 ---
init_tools() {
  echo "[装基础工具]..."
  apt update -y && apt install -y curl wget unzip
  echo "✅ 完成"
}

init_ipv4() {
  echo "[IPv4优先]..."
  grep -q '^precedence ::ffff:0:0/96  100' /etc/gai.conf 2>/dev/null || echo 'precedence ::ffff:0:0/96  100' >> /etc/gai.conf
  echo "✅ 完成"
}

init_ipv6() {
  echo "[IPv6检查修复]..."
  S=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null); A=$(ip -6 addr show scope global | grep -c inet6); R=$(ip -6 route show default | grep -c default)
  if [ "$S" = "1" ]; then
    echo "✅ IPv6 已禁用，无需处理"
  elif [ "$A" -gt 0 ] && [ "$R" -gt 0 ]; then
    if ping -6 -c 1 -W 2 2606:4700:4700::1111 >/dev/null 2>&1; then
      echo "✅ IPv6 正常，无需处理"
    else
      echo "❌ IPv6 配了但不通，正在禁用..."
      sysctl -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1
      grep -q "disable_ipv6" /etc/sysctl.conf || echo -e "\nnet.ipv6.conf.all.disable_ipv6 = 1\nnet.ipv6.conf.default.disable_ipv6 = 1" >> /etc/sysctl.conf
      echo "✅ IPv6 已禁用"
    fi
  else
    echo "❌ IPv6 开着但没配好，正在禁用..."
    sysctl -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1
    grep -q "disable_ipv6" /etc/sysctl.conf || echo -e "\nnet.ipv6.conf.all.disable_ipv6 = 1\nnet.ipv6.conf.default.disable_ipv6 = 1" >> /etc/sysctl.conf
    echo "✅ IPv6 已禁用"
  fi
}

init_time() {
  echo "[时间同步修复]..."
  if timedatectl 2>/dev/null | grep -q "System clock synchronized: yes"; then
    echo "✅ 时间同步正常，无需处理"
  else
    echo "❌ 时间未同步，正在修复..."
    apt update && apt install -y systemd-timesyncd
    timedatectl set-ntp true
    sleep 10
    echo "--- 修复后状态 ---"
    date; timedatectl | grep -E "System clock|NTP"
  fi
}

init_bbr() {
  echo "[开启BBR]..."
  if [ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" = "bbr" ]; then
    echo "✅ BBR 已开启，无需处理"
  else
    echo "❌ BBR 未开启，正在开启..."
    grep -q "net.core.default_qdisc=fq" /etc/sysctl.conf || echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf
    grep -q "net.ipv4.tcp_congestion_control=bbr" /etc/sysctl.conf || echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf
    sysctl -p >/dev/null 2>&1
    echo "--- 开启后状态 ---"
    sysctl net.ipv4.tcp_congestion_control
  fi
}

init_timezone() {
  echo "[改时区]..."
  timedatectl set-timezone Asia/Shanghai
  date
  echo "✅ 完成"
}

init_hostname() {
  echo "[改主机名]..."
  read -rp "输入新主机名（留空跳过）: " hn
  if [ -z "$hn" ]; then
    echo "已跳过"
    return
  fi
  echo "$hn" > /etc/hostname
  hostname "$hn"
  if grep -q '^127\.0\.1\.1' /etc/hosts 2>/dev/null; then
    sed -i "s/^127\.0\.1\.1.*/127.0.1.1 $hn/" /etc/hosts
  fi
  echo "✅ 主机名已改为 $hn（新开终端后提示符生效）"
}

init_dns() {
  echo "[设置DNS]..."
  if grep -q "nameserver 1.1.1.1" /etc/resolv.conf 2>/dev/null && grep -q "nameserver 8.8.8.8" /etc/resolv.conf 2>/dev/null; then
    echo "✅ DNS 已是 1.1.1.1 / 8.8.8.8，无需处理"
    return
  fi
  if [ -f /etc/dhcpcd.conf ]; then
    IFACE=$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')
    [ -z "$IFACE" ] && IFACE=eth0
    grep -q "static domain_name_servers" /etc/dhcpcd.conf || printf 'interface %s\nstatic domain_name_servers=1.1.1.1 8.8.8.8\n' "$IFACE" >> /etc/dhcpcd.conf
    systemctl restart dhcpcd 2>/dev/null || service dhcpcd restart
  elif [ -L /etc/resolv.conf ] && readlink /etc/resolv.conf | grep -q systemd; then
    mkdir -p /etc/systemd/resolved.conf.d
    printf '[Resolve]\nDNS=1.1.1.1 8.8.8.8\n' > /etc/systemd/resolved.conf.d/dns.conf
    systemctl restart systemd-resolved
  else
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf
  fi
  echo "--- 设置后状态 ---"
  grep nameserver /etc/resolv.conf
  echo "✅ 完成"
}

init_update() {
  echo "[系统更新]..."
  DEBIAN_FRONTEND=noninteractive apt update && DEBIAN_FRONTEND=noninteractive apt upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"
  echo "✅ 完成"
}

init_all() {
  init_hostname; init_tools; init_ipv4; init_ipv6; init_time; init_bbr; init_timezone; init_dns; init_update
  echo "==================== 初始化全部完成 ===================="
}

# --- 初始化子菜单 ---
init_menu() {
  while true; do
    clear
    echo "================ 一键初始化你的VPS ================"
    echo "1. 改主机名"
    echo "2. 装基础工具"
    echo "3. IPv4优先"
    echo "4. IPv6检查修复"
    echo "5. 时间同步修复"
    echo "6. 开启BBR"
    echo "7. 改时区"
    echo "8. 设置DNS（1.1.1.1 / 8.8.8.8）"
    echo "9. 系统更新"
    echo "10. 全部运行"
    echo "0. 返回主菜单"
    echo "======================================================"
    read -rp "请选择 [0-10]: " c
    case "$c" in
      1) init_hostname ;;
      2) init_tools ;;
      3) init_ipv4 ;;
      4) init_ipv6 ;;
      5) init_time ;;
      6) init_bbr ;;
      7) init_timezone ;;
      8) init_dns ;;
      9) init_update ;;
      10) init_all ;;
      0) return ;;
      "") ;;  # 空输入：手机端易误触回车，直接重显菜单，不报错
      *) echo "无效选项！"; sleep 1 ;;
    esac
    echo ""
    read -rp "按回车继续..." _
  done
}

# --- 存储守护 ---
storage_guard() {
  CLEAN_PATH="/root/vps99clean.sh"
  if [ -f "$CLEAN_PATH" ] && crontab -l 2>/dev/null | grep -q "$CLEAN_PATH"; then
    echo "存储守护已部署，每周一 06:06 自动清理。"
    read -rp "是否重新部署？[y/N]: " r
    [ "$r" != "y" ] && [ "$r" != "Y" ] && return
  fi
  if ! command -v crontab >/dev/null 2>&1; then
    echo "❌ 未找到 crontab，请先安装 cron（apt install cron）"
    return
  fi
  cat > "$CLEAN_PATH" <<'CLEANEOF'
#!/bin/sh
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
if command -v apt >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt autoremove --purge -y >/dev/null 2>&1
  apt clean -y >/dev/null 2>&1
  apt autoclean -y >/dev/null 2>&1
  if command -v journalctl >/dev/null 2>&1; then
    journalctl --rotate >/dev/null 2>&1
    journalctl --vacuum-time=7d >/dev/null 2>&1
    journalctl --vacuum-size=100M >/dev/null 2>&1
  fi
fi
if command -v docker >/dev/null 2>&1; then
  docker image prune -a -f >/dev/null 2>&1
  find /var/lib/docker/containers/ -name "*.log" -exec truncate -s 0 {} \; 2>/dev/null
fi
CLEANEOF
  chmod +x "$CLEAN_PATH"
  if (crontab -l 2>/dev/null | grep -v "$CLEAN_PATH"; printf '6 6 * * 1 %s > /dev/null 2>&1\n' "$CLEAN_PATH") | crontab - 2>/dev/null; then
    if crontab -l 2>/dev/null | grep -q "$CLEAN_PATH"; then
      echo "✅ 存储守护已部署（每周一 06:06）"
    else
      echo "❌ 写入 crontab 后校验失败"
    fi
  else
    echo "❌ 写入 crontab 失败"
  fi
}


# --- 重装 Debian 13（自有 DD 镜像） ---
# 调用 snnae998/debian13-minimal-dd 的 dd-install.sh：显式选盘 + YES 确认
# 在 dd-install.sh 内完成，这里只做信息展示、模式/钥匙选择与汇总复述，
# 不削弱、不跳过它的确认。取消随时可退，下载前不改系统任何东西。
reinstall_menu() {
  local DD_URL="https://raw.githubusercontent.com/snnae998/debian13-minimal-dd/main/dd-install.sh"
  while true; do
    clear
    echo "================ 重装 Debian 13 ================"
    echo "当前系统：$(hostname 2>/dev/null) / $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-未知}") / 内核 $(uname -r)"
    echo "当前 IP ：$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')"
    echo "本机磁盘："
    lsblk -d -o NAME,SIZE,MODEL -e 1,7,11 2>/dev/null || lsblk -d -o NAME,SIZE,MODEL 2>/dev/null
    echo "------------------------------------------------"
    echo "将要发生：目标盘全部数据清空，写入 Debian 13 极简镜像（1GiB，"
    echo "          BIOS+UEFI 双启动，大盘自动扩容），写完重启进新系统。"
    echo "保留什么：SSH 主机钥匙（指纹不变）；注入公钥后只许钥匙登录、"
    echo "          root 密码锁定。网络静态参数自动检测带入新系统。"
    echo "------------------------------------------------"
    if [ -s /root/.ssh/authorized_keys ]; then
      echo "钥匙：自动带入当前 /root/.ssh/authorized_keys（$(grep -c . /root/.ssh/authorized_keys) 行）"
    else
      echo "钥匙：当前无 authorized_keys，可选 3 手动贴公钥；不贴则新系统"
      echo "      用默认 root 密码（首次登录立即改）。"
    fi
    echo "------------------------------------------------"
    echo "1. kexec 一键重装（推荐：运行系统中直接跑，内存写盘；缺 kexec-tools 自动装）"
    echo "2. 救援模式 DD（当前已在救援系统、目标盘未挂载时用）"
    echo "3. 手动贴 SSH 公钥后 kexec 一键重装"
    echo "0. 返回主菜单"
    echo "================================================"
    read -rp "请选择 [0-3]: " c
    local mode="" ssh_key_arg="" ssh_key_file="" ssh_port_arg="" static_args=()
    case "$c" in
      1) mode="oneclick" ;;
      2)
        mode="rescue"
        echo "救援模式：当前环境的 authorized_keys 多半是商家救援的钥匙、不是你的。"
        echo "粘贴你的 SSH 公钥（一行；直接回车=用当前 authorized_keys，请确认那是你的）:"
        read -rp "> " pasted_key
        case "$pasted_key" in
          ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*\ *|sk-ssh-ed25519@openssh.com\ *|sk-ecdsa-sha2-nistp256@openssh.com\ *)
            ssh_key_arg="$pasted_key" ;;
          "")
            if [ -s /root/.ssh/authorized_keys ]; then
              ssh_key_file="/root/.ssh/authorized_keys"
              echo "将用当前 authorized_keys（$(grep -c . /root/.ssh/authorized_keys) 行）注入新系统。"
            else
              echo "无公钥：新系统用默认 root 密码（首次登录立即改）。"
            fi ;;
          *) echo "这不像 SSH 公钥，已取消，未做任何改动。"; sleep 1; continue ;;
        esac
        # 救援环境里检测当前 SSH 端口与静态网络，一并传给 dd-install.sh，
        # 否则新系统会落回 22 端口 + DHCP（/32 商家直接失联）。
        ssh_port_arg="$(awk '/^[[:space:]]*Port[[:space:]]+/ {print $2; exit}' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null)"
        case "$ssh_port_arg" in ''|*[!0-9]*) ssh_port_arg="" ;; esac
        _nic="$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')"
        _sip=""; _gw=""; _dns=""
        if [ -n "$_nic" ]; then
          _sip="$(ip -4 addr show dev "$_nic" 2>/dev/null | awk '/inet / {print $2; exit}')"
          _gw="$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')"
        fi
        _dns="$(awk '/^nameserver[[:space:]]+/ {print $2}' /etc/resolv.conf 2>/dev/null | grep -v '^127\.' | head -n 2 | paste -sd, - 2>/dev/null)"
        if [ -n "$_sip" ] && [ -n "$_gw" ]; then
          static_args=(--static-ip "$_sip" --static-gw "$_gw")
          [ -n "$_dns" ] && static_args+=(--static-dns "$_dns")
        fi
        ;;
      3)
        echo "粘贴 SSH 公钥（一行，ssh-ed25519/ssh-rsa/ecdsa- 开头，直接回车取消）:"
        read -rp "> " pasted_key
        case "$pasted_key" in
          ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*\ *|sk-ssh-ed25519@openssh.com\ *|sk-ecdsa-sha2-nistp256@openssh.com\ *)
            mode="oneclick"; ssh_key_arg="$pasted_key" ;;
          "") echo "已取消，未做任何改动。"; sleep 1; continue ;;
          *) echo "这不像 SSH 公钥，已取消，未做任何改动。"; sleep 1; continue ;;
        esac
        ;;
      0) return ;;
      "") continue ;;
      *) echo "无效选项！"; sleep 1; continue ;;
    esac
    echo ""
    echo "选目标盘（整盘，不要选带数字的分区；直接回车取消）:"
    lsblk -d -o NAME,SIZE,MODEL -e 1,7,11 2>/dev/null || lsblk -d -o NAME,SIZE,MODEL 2>/dev/null
    read -rp "输入目标盘名（例如 /dev/sda）: " disk
    if [ -z "$disk" ]; then
      echo "已取消，未做任何改动。"
      sleep 1
      continue
    fi
    if [ ! -b "$disk" ]; then
      echo "错误：$disk 不是块设备，已取消，未做任何改动。"
      sleep 1
      continue
    fi
    echo ""
    echo "================ 汇总确认 ================"
    if [ "$mode" = "oneclick" ]; then
      echo "模式：kexec 一键（内存写盘，失败可 SSH 进内存系统看日志）"
    else
      echo "模式：救援 DD（写完需在面板切回硬盘启动）"
    fi
    echo "目标盘：$disk（$(lsblk -d -n -o SIZE,MODEL "$disk" 2>/dev/null)）全部数据清空"
    if [ -n "$ssh_key_arg" ]; then
      echo "钥匙：手动贴的公钥注入新系统，root 密码锁定"
    elif [ -n "$ssh_key_file" ]; then
      echo "钥匙：当前 authorized_keys 注入新系统，root 密码锁定"
    elif [ "$mode" = "oneclick" ] && [ -s /root/.ssh/authorized_keys ]; then
      echo "钥匙：自动带入当前 authorized_keys，root 密码锁定"
    else
      echo "钥匙：无，新系统默认 root 密码（首次登录立即改）"
    fi
    if [ "$mode" = "rescue" ]; then
      echo "SSH 端口：${ssh_port_arg:-22（未检测到，默认）}"
      if [ "${#static_args[@]}" -gt 0 ]; then
        echo "静态网络：${static_args[*]}（/32 自动 onlink）"
      else
        echo "静态网络：未检测到，新系统走 DHCP（/32 商家慎用，先确认）"
      fi
    fi
    # 小内存机（<1GiB）自动给新系统带 zram swap，防 OOM
    zram_args=()
    _mem_kb="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)"
    case "$_mem_kb" in ''|*[!0-9]*) _mem_kb=0 ;; esac
    if [ "$_mem_kb" -gt 0 ] && [ "$_mem_kb" -lt 1048576 ]; then
      zram_args=(--zram)
      echo "zram：内存 $((_mem_kb / 1024))MB <1GiB，新系统自动带 zram swap"
    fi
    if [ "$mode" = "oneclick" ]; then
      echo "主机名：带入当前 $(hostname 2>/dev/null)，重装后不变"
    else
      echo "主机名：救援脚本里确认（留空为镜像默认 debian13）"
    fi
    echo "主机钥匙：保留（救援模式从目标盘旧分区扫描），指纹不变"
    echo "下一步：下载 dd-install.sh 后它会再让你完整输入 YES 才真正写盘；"
    echo "        在那之前随时 Ctrl+C 取消，系统未动。"
    echo "=========================================="
    read -rp "继续下载并进入装机脚本？[y/N]: " go
    if [ "$go" != "y" ] && [ "$go" != "Y" ]; then
      echo "已取消，未做任何改动。"
      sleep 1
      continue
    fi
    echo "正在下载 dd-install.sh ..."
    if ! curl -fsSL "$DD_URL" -o /tmp/dd-install.sh; then
      echo "❌ 下载失败，未做任何改动。"
      sleep 1
      continue
    fi
    if ! grep -q -- '--ssh-key' /tmp/dd-install.sh; then
      echo "⚠️ 线上 dd-install.sh 还没有钥匙注入参数（P0 未发布）。"
      read -rp "仍按旧版继续（无钥匙注入/主机钥匙保留）？[y/N]: " go2
      if [ "$go2" != "y" ] && [ "$go2" != "Y" ]; then
        echo "已取消，未做任何改动。"
        sleep 1
        continue
      fi
      ssh_key_arg=""
      if [ "$mode" = "oneclick" ]; then
        bash /tmp/dd-install.sh --oneclick "$disk"
      else
        bash /tmp/dd-install.sh "$disk"
      fi
    elif [ "$mode" = "oneclick" ]; then
      if [ -n "$ssh_key_arg" ]; then
        bash /tmp/dd-install.sh --oneclick "$disk" --hostname "$(hostname)" --ssh-key "$ssh_key_arg" "${zram_args[@]}"
      else
        bash /tmp/dd-install.sh --oneclick "$disk" --hostname "$(hostname)" "${zram_args[@]}"
      fi
    else
      _args=("$disk" "${zram_args[@]}")
      [ -n "$ssh_key_arg" ] && _args+=(--ssh-key "$ssh_key_arg")
      [ -n "$ssh_key_file" ] && _args+=(--ssh-key-file "$ssh_key_file")
      [ -n "$ssh_port_arg" ] && _args+=(--ssh-port "$ssh_port_arg")
      [ "${#static_args[@]}" -gt 0 ] && _args+=("${static_args[@]}")
      bash /tmp/dd-install.sh "${_args[@]}"
    fi
    echo ""
    read -rp "按回车返回重装菜单..." _
  done
}

# --- 主菜单 ---
while true; do
  clear
  echo "================================="
  echo "  VPS 一键工具箱  ${TOOLBOX_VERSION}"
  echo "================================="
  echo "1. 一键初始化你的VPS"
  echo "2. 一键加固你的VPS"
  echo "3. 存储守护（每周自动清理）"
  echo "4. 单、多线程测速"
  echo "5. TcpQuality"
  echo "6. NodeQuality"
  echo "7. 一键Snell"
  echo "8. X-UI"
  echo "9. 出口地区判定（流媒体/AI 解锁）"
  echo "10. CF隧道升级"
  echo "11. SSH登录提醒"
  echo "12. VLESS Reality"
  echo "13. 重装 Debian 13"
  echo "0. 退出"
  echo "================================="
  read -rp "请选择 [0-13]: " choice
  case "$choice" in
    1) init_menu ;;
    2) bash <(curl -fsSL https://raw.githubusercontent.com/snnae998/key.sh/721eddb5d34d15d3a87d5052f63b9fb0fe2dd890/key.sh) ;;
    3) storage_guard ;;
    4) bash <(curl -fsSL https://raw.githubusercontent.com/MiaM1ku/taierspeedtest/main/run.sh) ;;
    5) bash <(curl -fsSL https://raw.githubusercontent.com/ibsgss/TcpQuality/main/runTcpQuality.sh) ;;
    6) bash <(curl -sL https://run.NodeQuality.com) ;;
    7) wget -O snell.sh --no-check-certificate https://git.io/Snell.sh && chmod +x snell.sh && ./snell.sh ;;
    8) bash <(curl -Ls https://raw.githubusercontent.com/FranzKafkaYu/x-ui/master/install.sh) ;;
    9) bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/songzhong.sh) ;;
    10) bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/cloudflared-upgrade.sh) ;;
    11) bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/tg-ssh-alert.sh) ;;
    12) bash <(curl -sL https://raw.githubusercontent.com/snnae998/vps-toolbox/main/reality.sh) ;;
    13) reinstall_menu ;;
    0) echo "退出。"; exit 0 ;;
    "") ;;  # 空输入：手机端易误触回车，直接重显菜单，不报错
    *) echo "无效选项，请重新选择！"; sleep 1 ;;
  esac
  echo ""
  read -rp "按回车返回主菜单..." _
done
