#!/bin/sh
# Fleet one-command registration: sh fleet-bootstrap.sh <CODE>
set -e
CODE="$1"
REG_URL="https://fleetreg.clawcloud.de/cgi-bin/fleetreg"
AGENT_URL="https://raw.githubusercontent.com/snnae998/vps-toolbox/BOOTSTRAP_COMMIT/fleet_agent.py"
if [ -z "$CODE" ]; then echo "用法: sh fleet-bootstrap.sh <登记码>"; exit 1; fi
echo "[1/5] 检查 wireguard-tools 与 python3..."
if ! command -v wg-quick >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq && apt-get install -y -qq wireguard-tools >/dev/null 2>&1 || { echo "wireguard-tools 安装失败"; exit 1; }
fi
command -v python3 >/dev/null 2>&1 || { echo "需要 python3"; exit 1; }
echo "[1/5] ok"
echo "[2/5] 生成 WG 密钥..."
mkdir -p /etc/wireguard
if [ ! -f /etc/wireguard/fleet_privatekey ]; then
  umask 077; wg genkey > /etc/wireguard/fleet_privatekey
fi
PUB=$(wg pubkey < /etc/wireguard/fleet_privatekey)
echo "[2/5] ok"
echo "[3/5] 向 N1 登记（一次性码）..."
RESP=$(curl -fsS -X POST "$REG_URL" -H 'Content-Type: application/json' -d "{\"code\":\"$CODE\",\"pubkey\":\"$PUB\"}") || { echo "登记请求失败（网络或入口未通）"; exit 1; }
echo "$RESP" > /tmp/fleet_reg.json
python3 - <<'PYEOF'
import json, sys
d = json.load(open('/tmp/fleet_reg.json'))
if not d.get('ok'):
    print('登记失败:', d.get('error')); sys.exit(1)
open('/tmp/fleet_reg.env', 'w').write('%s %s %s %s' % (d['node_id'], d['wg_ip'], d['token'], d['n1_pubkey']))
print('登记成功:', d['node_id'], d['wg_ip'])
PYEOF
set -- $(cat /tmp/fleet_reg.env)
NODE_ID="$1"; WG_IP="$2"; TOKEN="$3"; N1_PUB="$4"
echo "[3/5] ok"
echo "[4/5] 配置隧道与 agent..."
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
echo "[4/5] ok"
echo "[5/5] 自测..."
sleep 3
curl -s -H "X-Fleet-Token: $TOKEN" "http://$WG_IP:18321/status" -o /tmp/fleet_status.json || true
python3 -c "import json; d=json.load(open('/tmp/fleet_status.json')); print('node:', d['node'], 'services:', len(d['services']), 'containers:', len(d['containers']))" || echo "自测未通过，检查 systemctl status fleet-agent"
wg show wg0 latest-handshakes || true
echo "===== $NODE_ID 登记安装完成，约 1 分钟后面板上线 ====="
