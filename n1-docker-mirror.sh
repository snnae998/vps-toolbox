#!/bin/sh
# N1 Docker 国内镜像加速：合并 registry-mirrors 到 /etc/docker/daemon.json，重启 dockerd 并验证
set -e
F=/etc/docker/daemon.json
mkdir -p /etc/docker
echo "=== 当前 daemon.json ==="
cat $F 2>/dev/null || echo "(不存在，将新建)"
[ -f $F ] && cp $F $F.bak-$(date +%Y%m%d%H%M%S) && echo "已备份"
python3 - <<'PY'
import json, os
f = '/etc/docker/daemon.json'
cfg = {}
if os.path.exists(f):
    cfg = json.load(open(f))
mirrors = ["https://docker.m.daocloud.io", "https://docker.1ms.run", "https://dockerproxy.com"]
cur = cfg.get('registry-mirrors', [])
for m in mirrors:
    if m not in cur:
        cur.append(m)
cfg['registry-mirrors'] = cur
json.dump(cfg, open(f, 'w'), indent=2)
print('daemon.json 已更新:', cur)
PY
echo "=== 重启 dockerd（容器会自动恢复，约数秒）==="
/etc/init.d/dockerd restart
sleep 5
docker info 2>/dev/null | grep -A4 "Registry Mirrors" || docker info | head -20
echo "=== 测速拉取测试镜像 ==="
time docker pull hello-world
echo "=== 容器状态 ==="
docker ps --format '{{.Names}} {{.Status}}' | head -15
echo "MIRROR SETUP DONE"
