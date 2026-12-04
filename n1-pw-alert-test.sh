#!/bin/sh
# Alert end-to-end test: lower threshold, generate traffic via 1090, run guard, restore
GUARD=/usr/local/bin/pw_traffic_guard.sh
sed -i 's/THRESHOLD_5M_BYTES=447392426/THRESHOLD_5M_BYTES=5242880/' "$GUARD"
rm -f /etc/pw_mon/alert.lock
echo "threshold lowered to 5MB/5min, generating 15MB via main exit..."
curl -s -o /dev/null --socks5-hostname 127.0.0.1:1090 "https://speed.cloudflare.com/__down?bytes=15000000"
sh "$GUARD"
sed -i 's/THRESHOLD_5M_BYTES=5242880/THRESHOLD_5M_BYTES=447392426/' "$GUARD"
rm -f /etc/pw_mon/alert.lock
echo "TEST_DONE threshold restored. Check Telegram for the alert."
grep THRESHOLD_5M_BYTES "$GUARD"
