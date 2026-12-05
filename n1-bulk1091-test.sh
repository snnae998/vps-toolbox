#!/bin/sh
echo "===== 大流量车道 1091 测试（约 55MB）====="
read_cnt() { nft list counter inet pw_mon $1 2>/dev/null | grep -oE 'bytes [0-9]+' | awk '{print $2}'; }
O1=$(read_cnt bulk_out_bytes); I1=$(read_cnt bulk_in_bytes)
N1=$(read_cnt node_dedirock_out); N2=$(read_cnt node_dedirock_in)
echo "[1/2] 开始下载（经 1091，目标 speed.cloudflare.com）..."
START=$(date +%s)
curl -s --socks5-hostname 127.0.0.1:1091 -o /dev/null -w "  下载完成：%{size_download} 字节，平均 %{speed_download} 字节/秒，HTTP %{http_code}\n" "https://speed.cloudflare.com/__down?bytes=55000000"
END=$(date +%s)
O2=$(read_cnt bulk_out_bytes); I2=$(read_cnt bulk_in_bytes)
N3=$(read_cnt node_dedirock_out); N4=$(read_cnt node_dedirock_in)
echo "[2/2] 大流量通道增量：上行 $((O2 - O1)) 字节，下行 $((I2 - I1)) 字节，用时 $((END - START)) 秒"
echo "      DediRock 节点增量：上行 $((N3 - N1)) 字节，下行 $((N4 - N2)) 字节"
echo "===== 测试完成 ====="
echo "一分钟后刷新 http://192.168.5.3/pw-history.html 看大流量通道这一小时的量"
