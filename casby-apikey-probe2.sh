#!/bin/sh
# 探针 2：找键值型配置表（不打印任何值）
docker run --rm -v /mnt/usb1_2-3/cloud189pro/data:/data:ro alpine sh -c '
apk add -q sqlite >/dev/null 2>&1
for TBL in $(sqlite3 /data/database.sqlite ".tables"); do
  COLS=$(sqlite3 /data/database.sqlite "PRAGMA table_info($TBL);" | cut -d"|" -f2 | tr "\n" ",")
  case "$COLS" in
    *key*value*|*name*value*|*configKey*|*settingKey*) echo "$TBL :: $COLS";;
  esac
done
echo ==ALL_TABLES==
sqlite3 /data/database.sqlite ".tables"
'
