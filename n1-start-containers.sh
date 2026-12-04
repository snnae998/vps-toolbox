#!/bin/sh
# 启动被 dockerd 重启带停的 3 个容器并探活（不再重启 dockerd）
for c in casby-binder cloud189pro navidrome; do
  st=$(docker inspect -f '{{.State.Status}}' $c 2>/dev/null)
  echo "$c: $st"
  [ "$st" = "exited" ] && docker start $c
done
echo "等待服务起来..."
sleep 25
docker ps -a --format '{{.Names}} {{.Status}}'
echo "=== 探活 ==="
curl -s http://127.0.0.1:8282/api/health; echo " <- CDT"
curl -s http://127.0.0.1:8310/ | grep -o "v1.1.1.[0-9]*" | head -1; echo " <- casby-binder 版本"
curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:3000/; echo " <- cloud189pro"
curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:4533/; echo " <- navidrome"
echo "START DONE"
