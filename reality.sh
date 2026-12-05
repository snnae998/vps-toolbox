#!/usr/bin/env bash
# VLESS Reality 一键管理脚本（sing-box）
# 生成 / 查看 / 删除 Reality 节点，配置写入 /etc/sing-box/config.json
set -e
CONF="/etc/sing-box/config.json"

install_sb() {
  if ! command -v sing-box >/dev/null 2>&1; then
    echo "正在安装 sing-box..."
    curl -fsSL https://sing-box.app/install.sh | sh
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "正在安装 python3..."
    apt-get update -y >/dev/null 2>&1 && apt-get install -y python3 >/dev/null 2>&1 || yum install -y python3 >/dev/null 2>&1 || true
  fi
}

get_ip() {
  curl -s4 --max-time 5 ifconfig.me 2>/dev/null || curl -s4 --max-time 5 ip.sb 2>/dev/null || echo "<服务器IP>"
}

port_taken() {
  # $1 = port; taken if listening or already present in config
  ss -tlpn 2>/dev/null | grep -q ":$1 " && return 0
  [ -f "$CONF" ] && grep -q "\"listen_port\": $1" "$CONF" && return 0
  return 1
}

apply_config() {
  # validate then restart; roll back on failure
  if ! sing-box check -c "$CONF" >/dev/null 2>&1; then
    echo "❌ 配置校验失败，已回滚，未重启服务"
    [ -f "$CONF.bak" ] && cp "$CONF.bak" "$CONF"
    return 1
  fi
  systemctl enable --now sing-box >/dev/null 2>&1 || true
  systemctl restart sing-box
}

add_node() {
  install_sb
  read -rp "1. 节点备注名 [直接回车默认 Reality-$(hostname -s)]: " NODE_NAME
  NODE_NAME="${NODE_NAME:-Reality-$(hostname -s)}"
  NODE_NAME=$(echo "$NODE_NAME" | tr '|' '-' | tr ' ' '-')

  while true; do
    read -rp "2. 指定端口号 (输入 1-65535，直接回车随机生成): " CUSTOM_PORT
    if [ -z "$CUSTOM_PORT" ]; then
      while true; do
        PORT=$((RANDOM % 35000 + 20000))
        port_taken "$PORT" || break
      done
      echo "   -> 已自动分配空闲端口: ${PORT}"
      break
    elif [[ "$CUSTOM_PORT" =~ ^[0-9]+$ ]] && [ "$CUSTOM_PORT" -ge 1 ] && [ "$CUSTOM_PORT" -le 65535 ]; then
      if port_taken "$CUSTOM_PORT"; then
        echo "   ❌ 端口 ${CUSTOM_PORT} 已被占用，请换一个！"
      else
        PORT="$CUSTOM_PORT"
        break
      fi
    else
      echo "   ❌ 请输入 1 到 65535 之间的有效数字！"
    fi
  done

  read -rp "3. 伪装域名 SNI [直接回车默认 www.apple.com]: " SNI
  SNI="${SNI:-www.apple.com}"

  echo "[1/3] 生成密钥..."
  UUID=$(sing-box generate uuid)
  KEYS=$(sing-box generate reality-keypair)
  PRIV_KEY=$(echo "$KEYS" | awk '/PrivateKey:/ {print $2}')
  PUB_KEY=$(echo "$KEYS" | awk '/PublicKey:/ {print $2}')
  SHORT_ID=$(sing-box generate rand --hex 8)

  echo "[2/3] 写入配置..."
  mkdir -p /etc/sing-box
  [ -f "$CONF" ] && cp "$CONF" "$CONF.bak"
  python3 - << PY
import json, os

conf_path = "${CONF}"
if os.path.exists(conf_path):
    with open(conf_path, "r") as f:
        cfg = json.load(f)
else:
    cfg = {
        "log": {"level": "warn"},
        "inbounds": [],
        "outbounds": [{"type": "direct", "tag": "direct"}]
    }

cfg.setdefault("inbounds", []).append({
    "type": "vless",
    "tag": f"reality-${PORT}|${NODE_NAME}|${PUB_KEY}",
    "listen": "::",
    "listen_port": ${PORT},
    "users": [{"uuid": "${UUID}", "flow": "xtls-rprx-vision"}],
    "tls": {
        "enabled": True,
        "server_name": "${SNI}",
        "reality": {
            "enabled": True,
            "handshake": {"server": "${SNI}", "server_port": 443},
            "private_key": "${PRIV_KEY}",
            "short_id": ["${SHORT_ID}"]
        }
    }
})

with open(conf_path, "w") as f:
    json.dump(cfg, f, indent=2)
PY

  echo "[3/3] 校验并重启服务..."
  apply_config || return 1

  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw allow "${PORT}/tcp" >/dev/null
  fi
  if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --permanent --add-port="${PORT}/tcp" >/dev/null 2>&1 && firewall-cmd --reload >/dev/null 2>&1
  fi

  IP=$(get_ip)
  LINK_NAME=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))" "$NODE_NAME")
  echo ""
  echo "=========================================="
  echo "✅ 生成成功 | 端口: ${PORT} | 备注: ${NODE_NAME}"
  echo "vless://${UUID}@${IP}:${PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${SNI}&fp=chrome&pbk=${PUB_KEY}&sid=${SHORT_ID}&type=tcp#${LINK_NAME}"
  echo "=========================================="
}

list_nodes() {
  if [ ! -f "$CONF" ]; then
    echo "暂无配置文件。"
    return
  fi
  IP=$(get_ip)
  python3 - << PY
import json, urllib.parse
with open("${CONF}") as f:
    cfg = json.load(f)
inbs = [i for i in cfg.get("inbounds", []) if i.get("type") == "vless"]
if not inbs:
    print("当前没有任何 Reality 节点。")
else:
    print("\n当前已生成的 Reality 节点列表：")
    for idx, i in enumerate(inbs, 1):
        parts = i.get("tag", "").split("|")
        name = parts[1] if len(parts) > 1 else i.get("tag")
        pbk = parts[2] if len(parts) > 2 else "<缺失公钥>"
        port = i.get("listen_port")
        try:
            uuid = i["users"][0]["uuid"]
            sni = i["tls"]["server_name"]
            sid = i["tls"]["reality"]["short_id"][0]
        except (KeyError, IndexError, TypeError):
            print(f"[{idx}] 备注: {name} | 端口: {port} | 配置不完整，跳过链接生成\n")
            continue
        link_name = urllib.parse.quote(name)
        print(f"[{idx}] 备注: {name} | 端口: {port} | SNI: {sni}")
        print(f"    vless://{uuid}@${IP}:{port}?encryption=none&flow=xtls-rprx-vision&security=reality&sni={sni}&fp=chrome&pbk={pbk}&sid={sid}&type=tcp#{link_name}\n")
PY
}

del_node() {
  list_nodes
  read -rp "输入要删除的节点端口号: " DEL_PORT
  [ -z "$DEL_PORT" ] && return
  if ! [[ "$DEL_PORT" =~ ^[0-9]+$ ]]; then
    echo "❌ 端口号必须是数字"
    return
  fi
  cp "$CONF" "$CONF.bak"
  REMOVED=$(python3 - << PY
import json
with open("${CONF}") as f:
    cfg = json.load(f)
before = len(cfg.get("inbounds", []))
cfg["inbounds"] = [i for i in cfg.get("inbounds", []) if i.get("listen_port") != int("${DEL_PORT}")]
with open("${CONF}", "w") as f:
    json.dump(cfg, f, indent=2)
print(before - len(cfg["inbounds"]))
PY
)
  if [ "$REMOVED" = "0" ]; then
    echo "❌ 没有找到端口 ${DEL_PORT} 的节点，未做改动"
    cp "$CONF.bak" "$CONF"
    return
  fi
  apply_config || return 1
  echo "✅ 已删除端口 ${DEL_PORT} 的节点（共移除 ${REMOVED} 条）"
}

while true; do
  echo "====== VLESS Reality 管理菜单 ======"
  echo "1. 生成新 Reality 节点（支持指定端口 / 回车随机）"
  echo "2. 查看所有已生成节点及订阅链接"
  echo "3. 按端口删除指定节点"
  echo "0. 退出"
  read -rp "请选择 [0-3]: " CHOICE
  case "$CHOICE" in
    1) add_node ;;
    2) list_nodes ;;
    3) del_node ;;
    0) exit 0 ;;
    *) echo "无效选项，请重新选择！" ;;
  esac
  echo ""
done
