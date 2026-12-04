#!/bin/sh
echo "--- samples.log ---"
cat /tmp/pw_mon/samples.log
echo "--- nft counters ---"
nft list counters inet pw_mon 2>/dev/null
echo "--- status main_lane ---"
grep -A6 '"main_lane"' /tmp/pw_mon/status.json
echo "--- bot.env check ---"
[ -f /etc/pw_mon/bot.env ] && echo "bot.env exists" || echo "bot.env MISSING"
. /etc/pw_mon/bot.env 2>/dev/null
[ -n "$TG_BOT_TOKEN" ] && echo "token present (len ${#TG_BOT_TOKEN})" || echo "token EMPTY"
echo "chat_id=$TG_CHAT_ID"
echo "--- manual TG send test ---"
curl -s -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" --proxy "socks5h://127.0.0.1:1090" --connect-timeout 10 -d "chat_id=${TG_CHAT_ID}" --data-urlencode "text=N1 出口监控告警链路测试：能收到这条说明 TG 发送正常。"
echo
echo "--- alert lock ---"
ls -la /etc/pw_mon/alert.lock 2>/dev/null || echo "no lock"
