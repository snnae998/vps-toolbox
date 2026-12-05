#!/bin/sh
echo "===== 机器人轮询配置排查 ====="
for c in musicbot 189pro-bot; do
    echo "----- 容器 $c -----"
    echo "[挂载]"
    docker inspect -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}' $c 2>/dev/null
    echo "[环境变量名]"
    docker inspect -f '{{range .Config.Env}}{{.}}{{"\n"}}{{end}}' $c 2>/dev/null | cut -d= -f1
    echo "[工作目录文件]"
    docker exec $c sh -c 'pwd; ls' 2>/dev/null | head -20
    echo "[轮询相关代码行]"
    docker exec $c sh -c 'grep -rnE "poll|getUpdates|timeout|sleep|interval" --include="*.py" . 2>/dev/null | grep -viE "token|secret|password" | head -20' 2>/dev/null
done
echo "===== 排查完成 ====="
