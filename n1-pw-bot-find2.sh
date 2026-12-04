#!/bin/sh
# v2: grep monitor.db directly (BusyBox find -size quirk broke v1); also probe sing-box logs
DB=/mnt/usb1_2-3/docker/monitor/data/monitor.db
T=$(grep -aoEh '[0-9]{8,10}:[A-Za-z0-9_-]{35}' "$DB" "$DB-wal" 2>/dev/null | head -1)
if [ -n "$T" ]; then
    printf 'TG_BOT_TOKEN=%s\nTG_CHAT_ID=149696002\n' "$T" > /etc/pw_mon/bot.env
    chmod 600 /etc/pw_mon/bot.env
    echo "BOT_OK"
else
    echo "BOT_NOT_FOUND"
fi
echo "--- sing-box socks log sample ---"
L=$(ls -t /tmp/etc/passwall/socks_*.log 2>/dev/null | head -1)
echo "log: $L"
[ -n "$L" ] && tail -3 "$L"
echo "--- global instance log candidates ---"
ls -t /tmp/etc/passwall/*.log 2>/dev/null | head -5
