#!/bin/sh
# iStoreOS 的 dockerd 由 UCI 生成配置：改 UCI 镜像列表才生效；并核对全部容器
echo "=== 当前 UCI 镜像配置 ==="
uci show dockerd 2>/dev/null | grep -i mirror || echo "(UCI 无 mirror 项)"
uci -q delete dockerd.globals.registry_mirrors
uci add_list dockerd.globals.registry_mirrors='https://docker.m.daocloud.io'
uci add_list dockerd.globals.registry_mirrors='https://docker.1ms.run'
uci add_list dockerd.globals.registry_mirrors='https://dockerproxy.com'
uci commit dockerd
echo "UCI 已更新:"
uci show dockerd | grep -i mirror
/etc/init.d/dockerd restart
echo "等待 dockerd 启动..."
i=0
while [ $i -lt 40 ]; do
  docker info >/dev/null 2>&1 && break
  sleep 2; i=$((i+1))
done
echo "=== docker info 镜像列表 ==="
docker info 2>/dev/null | grep -A6 "Registry Mirrors"
echo "=== 全部容器（含未运行）==="
docker ps -a --format '{{.Names}} {{.Status}}'
echo "=== 拉 python:3.12-slim 测速（约 50MB）==="
time docker pull python:3.12-slim
echo "MIRROR3 DONE"
