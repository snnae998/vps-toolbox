#!/bin/sh
# restart PassWall core so SOCKS connections rebuild with log records for domain attribution
echo "===== 重启 PassWall 核心 ====="
echo "[1/4] 重启 PassWall 服务（代理会断几秒）..."
/etc/init.d/passwall restart
echo "  ok 重启命令已执行"
echo "[2/4] 等待核心起来并验证 1090 出口..."
i=0
ok=""
while [ $i -lt 12 ]; do
    printf "."
    sleep 5
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 -x socks5h://127.0.0.1:1090 https://api.telegram.org 2>/dev/null)
    if [ "$code" = "200" ] || [ "$code" = "302" ]; then ok=1; break; fi
    i=$((i + 1))
done
echo ""
if [ -n "$ok" ]; then echo "  ok 1090 出口已恢复（HTTP $code）"; else echo "  警告：1090 暂未验证通过，继续采样，稍后手动确认"; fi
echo "[3/4] 采样并等待 65 秒（让新连接产生归因增量）..."
/usr/local/bin/pw_traffic_guard.sh
i=0
while [ $i -lt 13 ]; do printf "."; sleep 5; i=$((i + 1)); done
echo ""
echo "[4/4] 第二次采样并核对域名映射..."
/usr/local/bin/pw_traffic_guard.sh
echo "----- 当前端口到目标的映射 -----"
cat /tmp/pw_mon/socks_map.txt 2>/dev/null | head -15
echo "----- 历史数据尾部 -----"
grep -o '"h":"[^"]*"' /tmp/pw_mon/history.json | tail -3
echo "===== 全部完成 ====="
echo "刷新 http://192.168.5.3/pw-history.html 看域名构成"
