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

  echo "3. 选择伪装域名 SNI（直接输入数字或自定义域名）："
  echo "   [1] www.apple.com (默认/通用)"
  echo "   [2] learn.microsoft.com (美西推荐)"
  echo "   [3] www.samsung.com (欧洲/亚太推荐)"
  read -rp "   请选择 [1-3 或输入域名, 默认 1]: " SNI_INPUT
  case "$SNI_INPUT" in
    ""|"1") SNI="www.apple.com" ;;
    "2") SNI="learn.microsoft.com" ;;
    "3") SNI="www.samsung.com" ;;
    *) SNI="$SNI_INPUT" ;;
  esac

  echo ""
  echo "将创建节点：备注 ${NODE_NAME} | 端口 ${PORT} | SNI ${SNI}"
  read -rp "确认创建？[Y/n]: " CONFIRM
  case "$CONFIRM" in
    n|N) echo "已取消"; return ;;
  esac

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
  LINK="vless://${UUID}@${IP}:${PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${SNI}&fp=chrome&pbk=${PUB_KEY}&sid=${SHORT_ID}&type=tcp#${LINK_NAME}"
  echo "$LINK"
  echo "------------------------------------------"
  echo "地址: ${IP}    端口: ${PORT}"
  echo "UUID: ${UUID}"
  echo "SNI: ${SNI}    公钥: ${PUB_KEY}    ShortID: ${SHORT_ID}"
  echo "=========================================="
  if command -v qrencode >/dev/null 2>&1; then
    qrencode -t ANSIUTF8 "$LINK"
  fi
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
    print("\n--- 节点详情 ---")
    links = []
    for idx, i in enumerate(inbs, 1):
        parts = i.get("tag", "").split("|")
        name = parts[1] if len(parts) > 1 else i.get("tag")
        pbk = parts[2] if len(parts) > 2 else ""
        if not pbk:
            # node created elsewhere: derive the public key from the stored private key
            try:
                import base64
                priv = i["tls"]["reality"]["private_key"]
                k = bytearray(base64.urlsafe_b64decode(priv + "=" * (-len(priv) % 4)))
                k[0] &= 248; k[31] &= 127; k[31] |= 64
                n = int.from_bytes(k, "little")
                p = 2**255 - 19
                x2, z2, x3, z3, swap = 1, 0, 9, 1, 0
                for t in range(254, -1, -1):
                    kt = (n >> t) & 1
                    swap ^= kt
                    if swap:
                        x2, x3 = x3, x2
                        z2, z3 = z3, z2
                    swap = kt
                    A = (x2 + z2) % p; AA = A * A % p
                    B = (x2 - z2) % p; BB = B * B % p
                    E = (AA - BB) % p
                    C = (x3 + z3) % p; D = (x3 - z3) % p
                    DA = D * A % p; CB = C * B % p
                    x3 = (DA + CB) ** 2 % p
                    z3 = 9 * (DA - CB) ** 2 % p
                    x2 = AA * BB % p
                    z2 = E * (AA + 121665 * E) % p
                if swap:
                    x2, x3 = x3, x2
                    z2, z3 = z3, z2
                pub = (x2 * pow(z2, p - 2, p) % p).to_bytes(32, "little")
                pbk = base64.urlsafe_b64encode(pub).decode().rstrip("=")
            except Exception:
                pbk = "<缺失公钥>"
        port = i.get("listen_port")
        try:
            uuid = i["users"][0]["uuid"]
            sni = i["tls"]["server_name"]
            sid = i["tls"]["reality"]["short_id"][0]
        except (KeyError, IndexError, TypeError):
            print(f"[{idx}] 备注: {name} | 端口: {port} | 配置不完整，跳过链接生成\n")
            continue
        link_name = urllib.parse.quote(name)
        link = f"vless://{uuid}@${IP}:{port}?encryption=none&flow=xtls-rprx-vision&security=reality&sni={sni}&fp=chrome&pbk={pbk}&sid={sid}&type=tcp#{link_name}"
        links.append(link)
        print(f"[{idx}] 备注: {name} | 端口: {port} | SNI: {sni}")
        print(f"    {link}\n")
    if links:
        print("--- 批量复制区（可直接全选导入 PassWall）---")
        for l in links:
            print(l)
        print("------------------------------------------")
PY
}

del_node() {
  list_nodes
  read -rp "输入要删除的节点序号或端口号: " DEL_IN
  [ -z "$DEL_IN" ] && return
  if ! [[ "$DEL_IN" =~ ^[0-9]+$ ]]; then
    echo "❌ 请输入数字（序号或端口号）"
    return
  fi
  # small numbers are list indexes; resolve to the real port
  DEL_PORT=$(python3 - << PY
import json
cfg = json.load(open("${CONF}"))
inbs = [i for i in cfg.get("inbounds", []) if i.get("type") == "vless"]
n = int("${DEL_IN}")
ports = [i.get("listen_port") for i in inbs]
if n in ports:
    print(n)
elif 1 <= n <= len(inbs):
    print(inbs[n - 1].get("listen_port"))
else:
    print("")
PY
)
  if [ -z "$DEL_PORT" ]; then
    echo "❌ 没有序号或端口为 ${DEL_IN} 的节点"
    return
  fi
  read -rp "确认删除端口 ${DEL_PORT} 的节点？[y/N]: " CONFIRM
  case "$CONFIRM" in
    y|Y) ;;
    *) echo "已取消"; return ;;
  esac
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

svc_status() {
  if ! command -v sing-box >/dev/null 2>&1; then echo "未安装"; return; fi
  if systemctl is-active --quiet sing-box 2>/dev/null; then echo "运行中"; else echo "未运行"; fi
}

node_ports() {
  [ -f "$CONF" ] || { echo "无"; return; }
  python3 -c "import json; ps=[str(i['listen_port']) for i in json.load(open('$CONF')).get('inbounds', []) if i.get('type') == 'vless']; print(','.join(ps) if ps else '无')" 2>/dev/null || echo "无"
}

node_count() {
  [ -f "$CONF" ] || { echo 0; return; }
  python3 -c "import json; print(len([i for i in json.load(open('$CONF')).get('inbounds', []) if i.get('type') == 'vless']))" 2>/dev/null || echo 0
}

restart_svc() {
  install_sb
  apply_config && echo "✅ sing-box 已重启" || echo "❌ 重启失败，配置已回滚"
}

show_logs() {
  echo "--- sing-box 最近 20 行日志 ---"
  journalctl -u sing-box -n 20 --no-pager 2>/dev/null || echo "（无 systemd 日志）"
}

while true; do
  clear
  echo "=========================================="
  echo "  VLESS Reality 管理（sing-box）"
  echo "  服务状态: $(svc_status)    已有节点: $(node_count) 个"
  echo "  监听端口: $(node_ports)"
  echo "=========================================="
  echo "  1. 生成新节点（指定端口 / 回车随机）"
  echo "  2. 查看节点与订阅链接"
  echo "  3. 删除节点（按序号或端口）"
  echo "  4. 重启 sing-box 服务"
  echo "  5. 查看服务日志"
  echo "  0. 退出"
  echo "=========================================="
  read -rp "请选择 [0-5]: " CHOICE
  case "$CHOICE" in
    1) add_node ;;
    2) list_nodes ;;
    3) del_node ;;
    4) restart_svc ;;
    5) show_logs ;;
    0) echo "退出。"; exit 0 ;;
    "") continue ;;
    *) echo "无效选项，请重新选择！" ;;
  esac
  echo ""
  read -rp "按回车返回菜单..." _
done
