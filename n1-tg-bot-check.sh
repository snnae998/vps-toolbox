#!/bin/sh
echo "===== TG 机器人流量排查 ====="
echo "[1/3] 容器与 IP 对照..."
docker inspect -f '{{.Name}} {{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $(docker ps -q) 2>/dev/null
echo "[2/3] 到 Telegram 机房的连接按来源 IP 汇总（字节/连接数）..."
awk '
/bytes=/ {
    src=""; dst=""; total_b=0;
    for (i=1;i<=NF;i++) {
        if (src=="" && $i ~ /^src=/) { sub(/^src=/,"",$i); src=$i }
        else if (dst=="" && $i ~ /^dst=/) { sub(/^dst=/,"",$i); dst=$i }
        if ($i ~ /^bytes=/) { sub(/^bytes=/,"",$i); total_b += $i }
    }
    if (dst ~ /^(149\.154\.|91\.108\.|95\.161\.)/) { b[src]+=total_b; c[src]++ }
}
END { for (k in b) printf "%s 字节=%d 连接数=%d\n", k, b[k], c[k] }
' /proc/net/nf_conntrack
echo "[3/3] 当前到 Telegram 的连接明细（前 10 条）..."
grep -E 'dst=(149\.154\.|91\.108\.|95\.161\.)' /proc/net/nf_conntrack | head -10
echo "===== 排查完成 ====="
