#!/bin/sh
# Find TG bot token in monitor hub data (db/config files only), write /etc/pw_mon/bot.env
echo "--- monitor mounts ---"
docker inspect monitor --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}' 2>/dev/null
T=""
for d in $(docker inspect monitor --format '{{range .Mounts}}{{.Source}} {{end}}' 2>/dev/null); do
    [ -d "$d" ] || continue
    FILES=$(find "$d" -maxdepth 3 -type f \( -name '*.db' -o -name '*.sqlite*' -o -name '*.json' -o -name '*.yaml' -o -name '*.yml' -o -name '*.env' -o -name '*.conf' -o -name '*.toml' \) -size -100M 2>/dev/null | head -30)
    [ -n "$FILES" ] || continue
    echo "scanning in $d:"; echo "$FILES"
    T=$(grep -aoEh '[0-9]{8,10}:[A-Za-z0-9_-]{35}' /dev/null $FILES 2>/dev/null | head -1)
    [ -n "$T" ] && break
done
if [ -n "$T" ]; then
    printf 'TG_BOT_TOKEN=%s\nTG_CHAT_ID=149696002\n' "$T" > /etc/pw_mon/bot.env
    chmod 600 /etc/pw_mon/bot.env
    echo "BOT_OK"
else
    echo "BOT_NOT_FOUND"
fi
