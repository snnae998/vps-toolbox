#!/bin/sh
echo "--- nft table ---"
nft list table inet pw_mon 2>&1
echo "--- counter before ---"
nft list counter inet pw_mon main_out_bytes 2>&1
nft list counter inet pw_mon main_in_bytes 2>&1
echo "--- download 10MB via 1090 ---"
curl -s -o /dev/null -w "downloaded: %{size_download} bytes, http: %{http_code}\n" --socks5-hostname 127.0.0.1:1090 "https://speed.cloudflare.com/__down?bytes=10485760"
echo "--- counter after ---"
nft list counter inet pw_mon main_out_bytes 2>&1
nft list counter inet pw_mon main_in_bytes 2>&1
echo "--- conntrack to Ali node ---"
grep "47.76.88.248" /proc/net/nf_conntrack 2>/dev/null | head -3
