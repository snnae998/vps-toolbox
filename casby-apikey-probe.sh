#!/bin/sh
# 探针：系统 API 密钥存哪张表、能不能当 api_key 用（不打印密钥本身）
docker run --rm -v /mnt/usb1_2-3/cloud189pro/data:/data:ro alpine sh -c '
apk add -q sqlite curl >/dev/null 2>&1
echo ==CONFIG_TABLES==
sqlite3 /data/database.sqlite ".tables" | tr " " "\n" | grep -iE "config|setting|sys|option"
echo ==TRY_KEY==
for TBL in $(sqlite3 /data/database.sqlite ".tables" | tr " " "\n" | grep -iE "config|setting|sys|option"); do
  echo "-- $TBL --"
  sqlite3 /data/database.sqlite ".schema $TBL" | head -3
done
'
