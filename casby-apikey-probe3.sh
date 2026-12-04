#!/bin/sh
# 探针 3：系统设置可能在配置文件里（只列文件名和键名，不打印值）
ls -la /mnt/usb1_2-3/cloud189pro/data/ | head -30
echo ==JSON_KEYS==
for f in /mnt/usb1_2-3/cloud189pro/data/*.json; do
  [ -f "$f" ] || continue
  echo "-- $f --"
  grep -o '"[A-Za-z]*[Kk]ey[A-Za-z]*"' "$f" | sort -u | head -10
done
