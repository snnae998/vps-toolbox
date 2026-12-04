#!/bin/sh
# 恢复被 dockerd 重启带停的容器 + 提升并发下载数
echo "=== 等待 20 秒看容器是否自恢复 ==="
sleep 20
docker ps -a --format '{{.Names}} {{.Status}}'
echo "=== 启动被重启带停的容器（xiaoya 与 fix85 回滚位不动）==="
for c in casby-binder cdt-management cloud189pro 189pro-bot navidrome; do
  st=$(docker inspect -f '{{.State.Status}}' $c 2>/dev/null)
  echo "$c: $st"
  [ "$st" = "exited" ] && docker start $c && echo "  started"
done
sleep 10
echo "=== 提升并发下载数 ==="
uci show dockerd | grep -i concurrent || echo "(UCI 无 concurrent 项)"
uci set dockerd.globals.max_concurrent_downloads='5' 2>/dev/null && uci commit dockerd && echo "UCI concurrent=5 已设" || echo "UCI 设置失败，跳过"
/etc/init.d/dockerd restart
i=0
while [ $i -lt 40 ]; do
  docker info >/dev/null 2>&1 && break
  sleep 2; i=$((i+1))
done
sleep 15
docker ps -a --format '{{.Names}} {{.Status}}'
echo "=== 服务探活 ==="
sleep 8
curl -s http://127.0.0.1:8282/api/health; echo " <- CDT"
curl -s http://127.0.0.1:8310/ | grep -o "v1.1.1.40"; echo " <- casby-binder"
curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:3000/; echo " <- cloud189pro"
echo "=== 复测拉取速度 ==="
docker rmi python:3.12-slim >/dev/null 2>&1
time docker pull python:3.12-slim
echo "FIX4 DONE"
