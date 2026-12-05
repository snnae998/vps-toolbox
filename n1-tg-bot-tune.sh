#!/bin/sh
echo "===== TG 机器人轮询调优 ====="
echo "[1/5] 备份原文件..."
cp /root/musicbot/bot.py /root/musicbot/bot.py.bak-poll-20261205
cp /mnt/usb1_2-3/189pro-bot/main.py /mnt/usb1_2-3/189pro-bot/main.py.bak-poll-20261205
echo "  ok 备份完成"
echo "[2/5] 修改轮询超时..."
sed -i 's/app.run_polling(allowed_updates=Update.ALL_TYPES, drop_pending_updates=True)/app.run_polling(allowed_updates=Update.ALL_TYPES, drop_pending_updates=True, timeout=30)/' /root/musicbot/bot.py
sed -i 's/app.run_polling()/app.run_polling(timeout=30)/' /mnt/usb1_2-3/189pro-bot/main.py
python3 - <<'PY'
p='/root/musicbot/bot.py'
s=open(p).read()
old="""    async def heartbeat():
        while True:
            await asyncio.sleep(60)"""
new="""    async def heartbeat():
        while True:
            await asyncio.sleep(300)"""
assert old in s, "heartbeat block not found"
open(p,'w').write(s.replace(old,new,1))
print("heartbeat 60->300 ok")
PY
echo "  ok 修改完成，核对："
grep -n 'run_polling' /root/musicbot/bot.py /mnt/usb1_2-3/189pro-bot/main.py
grep -nA2 'async def heartbeat' /root/musicbot/bot.py | head -4
echo "[3/5] 语法检查..."
docker exec musicbot python -m py_compile /app/bot.py && echo "  musicbot 语法 ok"
docker exec 189pro-bot python -m py_compile /app/main.py && echo "  189pro-bot 语法 ok"
echo "[4/5] 重启两个机器人容器..."
docker restart musicbot 189pro-bot
sleep 8
docker ps --format '{{.Names}} {{.Status}}' | grep -E 'musicbot|189pro-bot'
echo "[5/5] 测一分钟 TG 流量速率..."
B1=$(awk '/bytes=/{d="";t=0; for(i=1;i<=NF;i++){ if(d=="" && $i~/^dst=/){sub(/^dst=/,"",$i);d=$i} if($i~/^bytes=/){sub(/^bytes=/,"",$i);t+=$i} } if(d~/^(149\.154\.|91\.108\.|95\.161\.)/) s+=t} END{print s+0}' /proc/net/nf_conntrack)
i=0
while [ $i -lt 12 ]; do printf "."; sleep 5; i=$((i + 1)); done
echo ""
B2=$(awk '/bytes=/{d="";t=0; for(i=1;i<=NF;i++){ if(d=="" && $i~/^dst=/){sub(/^dst=/,"",$i);d=$i} if($i~/^bytes=/){sub(/^bytes=/,"",$i);t+=$i} } if(d~/^(149\.154\.|91\.108\.|95\.161\.)/) s+=t} END{print s+0}' /proc/net/nf_conntrack)
echo "  一分钟 TG 流量增量：$((B2 - B1)) 字节（调优前约 30000 字节/分钟）"
echo "===== 调优完成 ====="
