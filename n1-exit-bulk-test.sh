#!/bin/sh
echo "===== 主出口大流量测试（约 55MB）====="
read_cnt() { nft list counter inet pw_mon $1 2>/dev/null | grep -oE 'bytes [0-9]+' | awk '{print $2}'; }
O1=$(read_cnt main_out_bytes); I1=$(read_cnt main_in_bytes)
echo "[1/2] 开始下载（经主出口 1090，目标 speed.cloudflare.com）..."
START=$(date +%s)
curl -s --socks5-hostname 127.0.0.1:1090 -o /dev/null -w "  下载完成：%{size_download} 字节，平均 %{speed_download} 字节/秒，HTTP %{http_code}\n" "https://speed.cloudflare.com/__down?bytes=55000000"
END=$(date +%s)
O2=$(read_cnt main_out_bytes); I2=$(read_cnt main_in_bytes)
echo "[2/2] 主出口计数增量：上行 $((O2 - O1)) 字节，下行 $((I2 - I1)) 字节，用时 $((END - START)) 秒"
echo "===== 测试完成 ====="
echo "一分钟后刷新 http://192.168.5.3/pw-history.html，域名榜应出现 speed.cloudflare.com 约 55MB"
