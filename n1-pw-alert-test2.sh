#!/bin/sh
# Alert test v2: 2x10MB (Cloudflare __down caps per-request size; v1's 15MB returned empty)
GUARD=/usr/local/bin/pw_traffic_guard.sh
sed -i 's/THRESHOLD_5M_BYTES=447392426/THRESHOLD_5M_BYTES=5242880/' "$GUARD"
rm -f /etc/pw_mon/alert.lock
echo "downloading 2x10MB via main exit..."
curl -s -o /dev/null -w "dl1: %{size_download} bytes\n" --socks5-hostname 127.0.0.1:1090 "https://speed.cloudflare.com/__down?bytes=10485760"
curl -s -o /dev/null -w "dl2: %{size_download} bytes\n" --socks5-hostname 127.0.0.1:1090 "https://speed.cloudflare.com/__down?bytes=10485760"
sh "$GUARD"
sed -i 's/THRESHOLD_5M_BYTES=5242880/THRESHOLD_5M_BYTES=447392426/' "$GUARD"
rm -f /etc/pw_mon/alert.lock
echo "TEST_DONE threshold restored:"
grep THRESHOLD_5M_BYTES "$GUARD" | head -1
grep -A3 '"main_lane"' /tmp/pw_mon/status.json
