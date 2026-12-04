#!/bin/sh
# Point pw-monitor alerts at a TG group: find group chat id via getUpdates, update bot.env, send test
. /etc/pw_mon/bot.env
echo "fetching bot updates..."
RESP=$(curl -s "https://api.telegram.org/bot${TG_BOT_TOKEN}/getUpdates" --proxy "socks5h://127.0.0.1:1090" --connect-timeout 10)
echo "$RESP" | grep -oE '"chat":\{"id":-?[0-9]+,"title":"[^"]*","type":"(group|supergroup)"' | tail -5
GID=$(echo "$RESP" | grep -oE '"chat":\{"id":-[0-9]+,"title":"[^"]*","type":"(group|supergroup)"' | tail -1 | grep -oE '\-?[0-9]+' | head -1)
if [ -z "$GID" ]; then
    echo "GROUP_NOT_FOUND: add the bot to the group and send /start@<bot> in the group, then rerun."
    exit 1
fi
echo "group chat id: $GID"
printf 'TG_BOT_TOKEN=%s\nTG_CHAT_ID=%s\n' "$TG_BOT_TOKEN" "$GID" > /etc/pw_mon/bot.env
chmod 600 /etc/pw_mon/bot.env
curl -s -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" --proxy "socks5h://127.0.0.1:1090" --connect-timeout 10 -d "chat_id=${GID}" --data-urlencode "text=N1 出口流量监控告警已切换到本群。主出口 5 分钟速率超过 5GB/h 时在此告警。面板：http://192.168.5.3/pw-monitor.html"
echo
echo "GROUP_OK"
