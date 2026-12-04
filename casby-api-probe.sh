#!/bin/sh
# Casby Emby 接口探针：找条目 ID 格式与 PlaybackInfo 正确姿势
docker run --rm -v /mnt/usb1_2-3/cloud189pro/data:/data:ro alpine sh -c '
apk add -q sqlite curl >/dev/null 2>&1
echo ==TOKEN_SCHEMA==
sqlite3 /data/database.sqlite ".schema emby_token"
T=$(sqlite3 /data/database.sqlite "SELECT token FROM emby_token LIMIT 1;")
U=$(sqlite3 /data/database.sqlite "SELECT userId FROM emby_token LIMIT 1;" 2>/dev/null)
echo UID=$U
echo ==VIEWS==
curl -s "http://192.168.5.3:3000/emby/Users/$U/Views?api_key=$T" | head -c 700; echo
echo ==ITEMS==
curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?Recursive=true&IncludeItemTypes=Episode&Limit=2&api_key=$T" | head -c 900; echo
'
