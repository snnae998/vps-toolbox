#!/bin/sh
# N1 拉取 115 STRM（从 Yt-HK 经 WG），解压到 Casby STRM 媒体目录
set -e
DST=/mnt/usb1_2-3/cloud189pro/strm/media
mkdir -p "$DST"
curl -sSL http://10.66.0.3:18080/strm115.tar.gz -o /tmp/strm115.tar.gz
tar -xzf /tmp/strm115.tar.gz -C "$DST"
find "$DST/115网盘" -type d -exec chmod 777 {} \; 2>/dev/null
find "$DST/115网盘" -type f -exec chmod 666 {} \; 2>/dev/null
N=$(find "$DST/115网盘" -name "*.strm" | wc -l)
echo "SYNC OK: $N 个 115 STRM 已到 $DST/115网盘"
# 装定时同步（每 30 分钟）
cat > /etc/cron.d/strm115-sync <<'CRON'
*/30 * * * * root curl -sSL http://10.66.0.3:18080/strm115.tar.gz -o /tmp/strm115.tar.gz && tar -xzf /tmp/strm115.tar.gz -C /mnt/usb1_2-3/cloud189pro/strm/media && find /mnt/usb1_2-3/cloud189pro/strm/media/115网盘 -type d -exec chmod 777 {} \; && find /mnt/usb1_2-3/cloud189pro/strm/media/115网盘 -type f -exec chmod 666 {} \;
CRON
echo "定时同步已装（每 30 分钟）"
