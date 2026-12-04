#!/bin/sh
# Casby 接口探针 2：逐级找条目 ID 格式并试 PlaybackInfo
docker run --rm -v /mnt/usb1_2-3/cloud189pro/data:/data:ro alpine sh -c '
apk add -q sqlite curl jq >/dev/null 2>&1
T=$(sqlite3 /data/database.sqlite "SELECT token FROM emby_token LIMIT 1;")
U=$(sqlite3 /data/database.sqlite "SELECT userId FROM emby_token LIMIT 1;")
echo ==SERIES_IN_L5==
curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=l_5&Limit=3&api_key=$T" | jq -c ".Items[] | {Id,Name,Type}" 2>/dev/null || curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=l_5&Limit=3&api_key=$T" | head -c 900
echo ==CHILDREN_OF_FIRST==
SID=$(curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=l_5&Limit=1&api_key=$T" | jq -r ".Items[0].Id")
echo SID=$SID
curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=$SID&api_key=$T" | jq -c ".Items[] | {Id,Name,Type}" 2>/dev/null | head -5
echo ==EPISODES==
EID=$(curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=$SID&api_key=$T" | jq -r ".Items[0].Id")
echo EID=$EID
curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=$EID&Limit=2&api_key=$T" | jq -c ".Items[] | {Id,Name,Type}" 2>/dev/null | head -3
EP=$(curl -s "http://192.168.5.3:3000/emby/Users/$U/Items?ParentId=$EID&Limit=1&api_key=$T" | jq -r ".Items[0].Id")
echo ==PLAYBACKINFO EP=$EP==
curl -s -X POST "http://192.168.5.3:3000/emby/Items/$EP/PlaybackInfo?api_key=$T" -H "Content-Type: application/json" -d "{}" | head -c 700; echo
'
