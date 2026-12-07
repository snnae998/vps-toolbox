#!/bin/bash
# SSH 登录提醒上报端统一安装 v3（全队同一条命令）
# 新装:   RELAY_URL='https://中继域名' CODE='批量登记码' bash ssh-alert-client-install.sh [机器名] [--sudo] [--heartbeat]
# 升级:   bash ssh-alert-client-install.sh --upgrade [--sudo] [--heartbeat]   (复用已有密钥，不消耗登记码)
# 卸载:   bash ssh-alert-client-install.sh --uninstall
# 已登记机器用批量码重装会被中继拒绝（409）：重装请先在中继删登记行，或改用一次性码，或用 --upgrade。
set -u

MODE="install"
WANT_SUDO=0
WANT_HB=0
MACHINE_ARG=""
for A in "$@"; do
  case "$A" in
    --uninstall) MODE="uninstall" ;;
    --upgrade) MODE="upgrade" ;;
    --sudo) WANT_SUDO=1 ;;
    --heartbeat) WANT_HB=1 ;;
    *) MACHINE_ARG="$A" ;;
  esac
done

[ "$(id -u)" = "0" ] || { echo 'ERROR: 请用 root 跑'; exit 1; }

install_reporter() {
  cat > /usr/local/bin/ssh-alert-reporter.sh <<'REPORTER_EOF'
#!/bin/bash
# ssh-alert reporter v3: report SSH/sudo events to relay (never blocks login)
# Usage: ssh-alert-reporter.sh [ssh|sudo]   (default ssh)
CONF="/etc/ssh-alert.conf"
EVENT="${1:-ssh}"
[ -f "$CONF" ] || exit 0
[ "${PAM_TYPE:-}" = "open_session" ] || exit 0
if [ "$EVENT" = "ssh" ]; then
  [ -n "${PAM_RHOST:-}" ] || exit 0
fi
. "$CONF" 2>/dev/null || exit 0
[ -n "${RELAY_URL:-}" ] && [ -n "${MACHINE:-}" ] && [ -n "${KEY:-}" ] || exit 0
MACHINE="$(printf '%s' "$MACHINE" | tr -cd 'A-Za-z0-9._-')"
USER="$(printf '%s' "${PAM_USER:-unknown}" | tr -cd 'A-Za-z0-9._@-')"
if [ "$EVENT" = "sudo" ]; then
  RUSER="$(printf '%s' "${PAM_RUSER:-}" | tr -cd 'A-Za-z0-9._@-')"
  [ -n "$RUSER" ] && [ "$RUSER" != "$USER" ] && USER="$RUSER->$USER"
  RHOST="local"
else
  RHOST="$(printf '%s' "$PAM_RHOST" | tr -cd 'A-Za-z0-9._:@-')"
fi
TTY="$(printf '%s' "${PAM_TTY:-none}" | tr -cd 'A-Za-z0-9/_-')"
[ -n "$TTY" ] || TTY="none"
[ -n "$MACHINE" ] && [ -n "$USER" ] && [ -n "$RHOST" ] || exit 0
TS="$(date +%s)"
SIG="$(printf '%s|%s|%s|%s|%s|%s' "$MACHINE" "$EVENT" "$USER" "$RHOST" "$TTY" "$TS" | openssl dgst -sha256 -hmac "$KEY" | awk '{print $NF}')"
if command -v setsid >/dev/null 2>&1; then
  setsid curl -s --max-time 8 -X POST "$RELAY_URL/report" -H 'Content-Type: application/json' \
    -d "{\"machine\":\"$MACHINE\",\"event\":\"$EVENT\",\"user\":\"$USER\",\"rhost\":\"$RHOST\",\"tty\":\"$TTY\",\"ts\":\"$TS\",\"sig\":\"$SIG\"}" </dev/null >/dev/null 2>&1 &
else
  nohup curl -s --max-time 8 -X POST "$RELAY_URL/report" -H 'Content-Type: application/json' \
    -d "{\"machine\":\"$MACHINE\",\"event\":\"$EVENT\",\"user\":\"$USER\",\"rhost\":\"$RHOST\",\"tty\":\"$TTY\",\"ts\":\"$TS\",\"sig\":\"$SIG\"}" </dev/null >/dev/null 2>&1 &
fi
exit 0
REPORTER_EOF
  chmod +x /usr/local/bin/ssh-alert-reporter.sh
}

install_ping() {
  cat > /usr/local/bin/ssh-alert-ping.sh <<'PING_EOF'
#!/bin/bash
# ssh-alert heartbeat ping: signed liveness report to relay
CONF="/etc/ssh-alert.conf"
[ -f "$CONF" ] || exit 0
. "$CONF" 2>/dev/null || exit 0
[ -n "${RELAY_URL:-}" ] && [ -n "${MACHINE:-}" ] && [ -n "${KEY:-}" ] || exit 0
MACHINE="$(printf '%s' "$MACHINE" | tr -cd 'A-Za-z0-9._-')"
TS="$(date +%s)"
SIG="$(printf '%s|ping|%s' "$MACHINE" "$TS" | openssl dgst -sha256 -hmac "$KEY" | awk '{print $NF}')"
curl -s --max-time 8 -X POST "$RELAY_URL/ping" -H 'Content-Type: application/json' \
  -d "{\"machine\":\"$MACHINE\",\"ts\":\"$TS\",\"sig\":\"$SIG\"}" >/dev/null 2>&1
exit 0
PING_EOF
  chmod +x /usr/local/bin/ssh-alert-ping.sh
  printf '*/5 * * * * root /usr/local/bin/ssh-alert-ping.sh\n' > /etc/cron.d/ssh-alert-ping
}

pam_add() {
  FILE="$1"; LINE="$2"
  [ -f "$FILE" ] || { echo "跳过 $FILE（不存在）"; return; }
  [ -f "$FILE.bak-ssh-alert" ] || cp "$FILE" "$FILE.bak-ssh-alert"
  grep -q "ssh-alert-reporter" "$FILE" 2>/dev/null || echo "$LINE" >> "$FILE"
}

test_report() {
  TS="$(date +%s)"
  SIG="$(printf '%s|%s|%s|%s|%s|%s' "$MACHINE" "ssh" "install-test" "127.0.0.1" "none" "$TS" | openssl dgst -sha256 -hmac "$KEY" | awk '{print $NF}')"
  T="$(curl -s --max-time 10 -X POST "$RELAY_URL/report" -H 'Content-Type: application/json' -d "{\"machine\":\"$MACHINE\",\"event\":\"ssh\",\"user\":\"install-test\",\"rhost\":\"127.0.0.1\",\"tty\":\"none\",\"ts\":\"$TS\",\"sig\":\"$SIG\"}")"
  case "$T" in
    *'"ok": true'*|*'"ok":true'*) echo '测试上报成功，TG 应收到一条 install-test 提醒（陌生来源会立即发）' ;;
    *) echo "测试上报失败: $T"; exit 1 ;;
  esac
}

if [ "$MODE" = "uninstall" ]; then
  echo '[1/3] 摘 PAM 挂载行'
  for F in /etc/pam.d/sshd /etc/pam.d/sudo; do
    [ -f "$F" ] && sed -i '/ssh-alert-reporter/d' "$F"
  done
  echo '[1/3] OK'
  echo '[2/3] 删除上报端文件'
  rm -f /usr/local/bin/ssh-alert-reporter.sh /usr/local/bin/ssh-alert-ping.sh /etc/ssh-alert.conf /etc/cron.d/ssh-alert-ping
  echo '[2/3] OK'
  echo '[3/3] 完成'
  echo 'DONE: 已卸载。记得在 TG 里发 /revoke <机器名> 吊销中继登记（或删中继 keys.json 对应行）'
  exit 0
fi

echo '[1/5] 检查参数与环境'
command -v curl >/dev/null 2>&1 || { echo 'ERROR: 需要 curl'; exit 1; }
command -v openssl >/dev/null 2>&1 || { echo 'ERROR: 需要 openssl'; exit 1; }
if [ "$MODE" = "upgrade" ]; then
  [ -f /etc/ssh-alert.conf ] || { echo 'ERROR: 未找到 /etc/ssh-alert.conf，升级模式需要已有安装'; exit 1; }
  . /etc/ssh-alert.conf
  MACHINE="$(printf '%s' "${MACHINE:-}" | tr -cd 'A-Za-z0-9._-')"
  [ -n "${RELAY_URL:-}" ] && [ -n "$MACHINE" ] && [ -n "${KEY:-}" ] || { echo 'ERROR: 已有配置不完整'; exit 1; }
  echo "[1/5] OK: 升级模式，复用机器名 $MACHINE 与已有密钥"
else
  RELAY_URL="${RELAY_URL:-}"
  CODE="${CODE:-}"
  MACHINE="$(printf '%s' "${MACHINE_ARG:-$(hostname)}" | tr -cd 'A-Za-z0-9._-')"
  [ -n "$RELAY_URL" ] || { echo 'ERROR: 缺 RELAY_URL（中继域名）'; exit 1; }
  [ -n "$CODE" ] || { echo 'ERROR: 缺 CODE（批量登记码）'; exit 1; }
  [ -n "$MACHINE" ] || { echo 'ERROR: 机器名为空'; exit 1; }
  echo "[1/5] OK: 机器名 $MACHINE，中继 $RELAY_URL"
fi

if [ "$MODE" = "install" ]; then
  echo '[2/5] 生成本机独立密钥并登记到中继'
  KEY="$(openssl rand -hex 32)"
  R="$(curl -s --max-time 10 -X POST "$RELAY_URL/enroll" -H 'Content-Type: application/json' -d "{\"code\":\"$CODE\",\"machine\":\"$MACHINE\",\"key\":\"$KEY\"}")"
  case "$R" in
    *'"ok": true'*|*'"ok":true'*) echo "登记成功: $MACHINE" ;;
    *'machine exists'*) echo "登记失败: $MACHINE 已登记。重装请先在 TG 发 /revoke $MACHINE，或改用一次性登记码，或用 --upgrade"; exit 1 ;;
    *) echo "登记失败: $R"; echo '检查中继域名、批量登记码与剩余次数'; exit 1 ;;
  esac
  echo '[3/5] 写本机配置 /etc/ssh-alert.conf'
  printf "RELAY_URL='%s'\nMACHINE='%s'\nKEY='%s'\n" "$RELAY_URL" "$MACHINE" "$KEY" > /etc/ssh-alert.conf
  chmod 600 /etc/ssh-alert.conf
else
  echo '[2/5] 跳过登记（复用已有密钥）'
  echo '[3/5] 保留已有配置'
fi
echo '[3/5] OK'

echo '[4/5] 安装上报端并挂 PAM'
install_reporter
pam_add /etc/pam.d/sshd "session    optional     pam_exec.so /usr/local/bin/ssh-alert-reporter.sh ssh"
if [ "$WANT_SUDO" = "1" ]; then
  pam_add /etc/pam.d/sudo "session    optional     pam_exec.so /usr/local/bin/ssh-alert-reporter.sh sudo"
  echo '已挂 sudo 提权监控'
fi
if [ "$WANT_HB" = "1" ] || [ -f /etc/cron.d/ssh-alert-ping ]; then
  install_ping
  echo '已装心跳（每 5 分钟）；中继侧需把本机加入 heartbeat.machines 并开启 heartbeat.enabled'
fi
echo '[4/5] OK'

echo '[5/5] 发一条测试上报'
test_report
echo "DONE: $MACHINE 上报端安装完成"
