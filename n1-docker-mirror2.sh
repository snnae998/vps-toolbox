#!/bin/sh
# 镜像站重排：可用源置顶（daocloud/1ms），移除已停运的 ustc/baidubce；确认 dockerd 起来
F=/etc/docker/daemon.json
python3 - <<'PY'
import json
f = '/etc/docker/daemon.json'
cfg = json.load(open(f))
cfg['registry-mirrors'] = ["https://docker.m.daocloud.io", "https://docker.1ms.run", "https://dockerproxy.com"]
json.dump(cfg, open(f, 'w'), indent=2)
print('mirrors reordered:', cfg['registry-mirrors'])
PY
/etc/init.d/dockerd restart
echo "等待 dockerd 启动..."
i=0
while [ $i -lt 30 ]; do
  docker info >/dev/null 2>&1 && break
  sleep 2; i=$((i+1))
done
docker info 2>/dev/null | grep -A4 "Registry Mirrors" || { echo "dockerd 未起来，最近日志："; logread | grep -i docker | tail -15; exit 1; }
echo "=== 测速拉取 ==="
time docker pull hello-world
echo "=== 容器状态 ==="
docker ps --format '{{.Names}} {{.Status}}'
echo "MIRROR OK"
