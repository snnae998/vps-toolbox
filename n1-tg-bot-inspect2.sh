#!/bin/sh
echo "===== 轮询细节 ====="
echo "--- musicbot 关键行 ---"
grep -nE 'HEALTH_CHECK_INTERVAL|CHECK_URL|run_polling|Application|Updater' /root/musicbot/bot.py | head -15
echo "--- musicbot 440-470 行 ---"
sed -n '440,470p' /root/musicbot/bot.py
echo "--- 189pro-bot main.py 轮询行 ---"
grep -nE 'poll|getUpdates|run_polling|start_polling|Updater|Application|sleep' /mnt/usb1_2-3/189pro-bot/main.py | head -20
echo "--- 189pro-bot config.yaml 轮询项 ---"
grep -nEi 'poll|interval|timeout' /mnt/usb1_2-3/189pro-bot/config.yaml | head -10
echo "===== 完成 ====="
