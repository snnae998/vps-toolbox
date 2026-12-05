#!/bin/sh
echo "===== TG 连接归属进程 ====="
echo "[1/2] 到 Telegram 的连接与进程..."
netstat -tnp 2>/dev/null | grep -E '149\.154\.|91\.108\.|95\.161\.'
echo "[2/2] 进程对应的容器..."
for p in $(netstat -tnp 2>/dev/null | grep -E '149\.154\.|91\.108\.|95\.161\.' | grep -oE '[0-9]+/' | tr -d / | sort -u); do
    cid=$(grep -oE 'docker[-/][a-f0-9]{12,}' /proc/$p/cgroup 2>/dev/null | head -1 | sed 's/docker[-/]//')
    name=$(docker inspect -f '{{.Name}}' $cid 2>/dev/null)
    cmd=$(tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | cut -c1-80)
    echo "PID $p 容器=$name 命令=$cmd"
done
echo "===== 完成 ====="
