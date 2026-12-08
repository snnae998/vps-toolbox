#!/bin/sh
# Fleet install (plan A): sh fleet-bootstrap-a.sh <WG_IP> <TOKEN> <NODE_ID>
set -e
WG_IP="$1"; TOKEN="$2"; NODE_ID="$3"
N1_PUB="M3pPRHbhVs/R0peSc2ZzkJj1jhmRt1g0sx9D69gQOzw="
AGENT_URL="https://raw.githubusercontent.com/snnae998/vps-toolbox/c93ac121d52e721a928108e4eb5f89ac3f8eb4af/fleet_agent.py"
if [ -z "$WG_IP" ] || [ -z "$TOKEN" ] || [ -z "$NODE_ID" ]; then echo "参数不全"; exit 1; fi
echo "[1/4] 检查 wireguard-tools 与 python3..."
if ! command -v wg-quick >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq && apt-get install -y -qq wireguard-tools >/dev/null 2>&1 || { echo "wireguard-tools 安装失败"; exit 1; }
fi
command -v python3 >/dev/null 2>&1 || { echo "需要 python3"; exit 1; }
echo "[1/4] ok"
echo "[2/4] 生成 WG 密钥与隧道配置..."
mkdir -p /etc/wireguard
if [ ! -f /etc/wireguard/fleet_privatekey ]; then
  umask 077; wg genkey > /etc/wireguard/fleet_privatekey
fi
PUB=$(wg pubkey < /etc/wireguard/fleet_privatekey)
cat > /etc/wireguard/wg0.conf <<CONF
[Interface]
Address = $WG_IP/32
ListenPort = 51820
PrivateKey = $(cat /etc/wireguard/fleet_privatekey)

[Peer]
PublicKey = $N1_PUB
AllowedIPs = 10.66.0.2/32
CONF
chmod 600 /etc/wireguard/wg0.conf
systemctl enable wg-quick@wg0 >/dev/null 2>&1 || true
systemctl restart wg-quick@wg0
echo "[2/4] ok"
echo "[3/4] 安装 fleet agent..."
mkdir -p /opt/fleet-agent
curl -fsSL "$AGENT_URL" -o /opt/fleet-agent/fleet_agent.py
printf %s "$TOKEN" > /opt/fleet-agent/token
chmod 600 /opt/fleet-agent/token
cat > /etc/systemd/system/fleet-agent.service <<UNIT
[Unit]
Description=Fleet Agent
After=network.target wg-quick@wg0.service

[Service]
Environment=FLEET_BIND=$WG_IP
Environment=FLEET_PORT=18321
Environment=FLEET_NODE=$NODE_ID
ExecStart=/usr/bin/python3 /opt/fleet-agent/fleet_agent.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable fleet-agent >/dev/null 2>&1 || true
systemctl restart fleet-agent
printf 'net.netfilter.nf_conntrack_acct=1\n' > /etc/sysctl.d/99-fleet-conntrack.conf
sysctl -w net.netfilter.nf_conntrack_acct=1 >/dev/null 2>&1 || true
echo "[3/4] ok"
echo "[4/4] 自测..."
sleep 2
curl -s -H "X-Fleet-Token: $TOKEN" "http://$WG_IP:18321/status" -o /tmp/fleet_status.json || true
python3 -c "import json; d=json.load(open('/tmp/fleet_status.json')); print('agent ok, node:', d['node'])" || echo "agent 自测未通过，检查 systemctl status fleet-agent"
echo "=================================================="
echo "把下面这行公钥粘回面板点「绑定公钥」即可上线："
echo "$PUB"
echo "=================================================="
