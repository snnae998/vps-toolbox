#!/bin/sh
# PassWall/Sing-Box update acceptance check (read-only)
echo "== versions =="
SBV=$(sing-box version 2>/dev/null | head -1)
echo "sing-box: $SBV"
case "$SBV" in *1.14.7*) echo "PASS sing-box 1.14.7";; *) echo "CHECK sing-box version above";; esac
PWV=$(opkg list-installed 2>/dev/null | grep -i "luci-app-passwall " )
echo "passwall: $PWV"
case "$PWV" in *26.12.1*) echo "PASS passwall 26.12.1";; *) echo "CHECK passwall version above";; esac
echo "== node types (should be sing-box, not xray) =="
uci show passwall 2>/dev/null | grep "\.type=" | sort | uniq -c
echo "== SOCKS exits 1081-1086 =="
for P in 1081 1082 1083 1084 1085 1086; do
  IP=$(curl -s -m 10 --socks5-hostname 127.0.0.1:$P https://api.ipify.org)
  if [ -n "$IP" ]; then echo "PASS $P -> $IP"; else echo "FAIL $P no exit"; fi
done
echo "== main exit 1090 =="
IP=$(curl -s -m 10 --socks5-hostname 127.0.0.1:1090 https://api.ipify.org)
if [ -n "$IP" ]; then echo "PASS 1090 -> $IP"; else echo "FAIL 1090 no exit"; fi
CODE=$(curl -s -m 10 -o /dev/null -w "%{http_code}" --socks5-hostname 127.0.0.1:1090 https://www.google.com)
echo "google via 1090: HTTP $CODE"
echo "== 1090 auto-switch config =="
uci show passwall 2>/dev/null | grep -iE "auto_switch|1090" | head -10
echo "== done =="
