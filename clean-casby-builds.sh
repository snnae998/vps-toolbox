#!/bin/sh
# 清理 casby-binder 今天构建留下的悬空镜像与构建缓存（先列清单，确认后删）
echo "=== 当前 casby-binder 容器 ==="
docker ps -a --filter name=casby-binder --format '{{.Names}} {{.Image}} {{.Status}}'
echo "=== 悬空镜像（<none>，逐个核对无容器引用才删）==="
IDS=""
for id in $(docker images -f dangling=true -q); do
  refs=$(docker ps -a --filter ancestor=$id -q | wc -l)
  sz=$(docker image inspect $id --format '{{.Size}}' 2>/dev/null)
  echo "IMAGE $id size=$sz container_refs=$refs"
  [ "$refs" = "0" ] && IDS="$IDS $id"
done
echo "=== 构建缓存占用 ==="
docker system df | grep -i "build cache"
echo "=== /tmp 构建残留 ==="
ls -la /tmp/cb*.sh /tmp/casby-binder-build 2>/dev/null | head -20
echo "=================="
printf "确认清理？将删除上面 container_refs=0 的悬空镜像 + 全部构建缓存 + /tmp 残留。输入 y 继续: "
read ans
[ "$ans" = "y" ] || { echo "已取消，未删除任何东西"; exit 0; }
for id in $IDS; do
  docker rmi $id && echo "REMOVED IMAGE $id"
done
docker builder prune -f
rm -rf /tmp/casby-binder-build /tmp/cb*.sh
echo "=== 清理后 ==="
docker system df
docker ps --filter name=casby-binder --format '{{.Names}} {{.Status}}'
sleep 2
curl -s http://127.0.0.1:8310/ | grep -o "v1.1.1.40" && echo "casby-binder 仍正常"
