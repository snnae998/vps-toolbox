#!/bin/sh
echo "===== 不良人 S07E01 CAS 计算（直连 v4） ====="
echo "[1/3] 直连下载第一集（679MB）..."
mkdir -p /tmp/cas-test
URL=$(echo "aHR0cHM6Ly9kbC1wYy16Yi5kcml2ZS5xdWFyay5jbi9lZW8yZ0hVWS84NzI3NTgyNzMvNjdlNTZiZTYzNzVjYjkzZWQzMWU0ZWRiYWY2ZDc1M2JhZGI3N2FlNy82N2U1NmJlNmJhOTdiNzE1ODc3NTQ1MDg4YWM5YmFkODdiZGEyOWI5P2FidD04XzBfJmF1dGhfa2V5PTE3OTY0OTIzNzItNjYyOTgxLTI2NTAwLWQwNGMyMTk3ZjMxNjdlYjQ2ZDAxY2NjOTM1NTdhZTgzJnNwPTEwMCZ0b2tlbj01LTA4MDc1MDhkMWU2OTExNDJjZjM1ZDQxNTE0MDlhOTE1LTgtMS01MTIwMC0zM2M3ZjIxMjdkOGY0NTU4ODY3ZmZjY2UxNDljODI1MS0wLTAtMC0wLTE3OTY0NjU4NzIzMTItZjk0OGRmZjJkMDBkYzBlNmMyNjlhYzBjZGE4ZTIxN2Ymb3JrPXAyNjV3Y3hnRTU0MnZCVmIxNDVQRjZVckVmNEhLcHFQMEp6aHlCbVZDJnVkPTE2LTItMS0yLTEtTi00LU4tMS0xNi0wLU4tTi1OLU4mZGZpPTE5MyZmaWxlbmFtZT0lRTclOTQlQkIlRTYlQjElOUYlRTYlQjklOTYlRTQlQjklOEIlRTYlQjglOEQlRTglODklQUYlRTQlQkElQkEuUzA3RTAxLjIwMjUuNEsubXA0" | base64 -d)
rm -f /tmp/cas-test/ep1.mp4; curl -L --connect-timeout 20 -H "Referer: https://pan.quark.cn/" -H "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch" -o /tmp/cas-test/ep1.mp4 "$URL"
SZ=$(stat -c %s /tmp/cas-test/ep1.mp4 2>/dev/null || echo 0)
echo "  下载大小 $SZ / 678893058"
if [ "$SZ" != "678893058" ]; then echo "--- 服务器返回内容（前 300 字节）---"; head -c 300 /tmp/cas-test/ep1.mp4; echo; echo "下载未完成"; exit 1; fi
echo "  ok 下载完成"
echo "[2/3] 计算 CAS..."
python3 - <<'PYEOF'
import hashlib, json, base64, time
path = '/tmp/cas-test/ep1.mp4'
name = '画江湖之不良人.S07E01.2025.4K.mp4'
size = 678893058
SLICE = 10 * 1024 * 1024
whole = hashlib.md5(); slices = []
with open(path, 'rb') as f:
    while True:
        buf = f.read(SLICE)
        if not buf: break
        whole.update(buf); slices.append(hashlib.md5(buf).hexdigest().upper())
md5 = whole.hexdigest().upper()
slice_md5 = md5 if len(slices) <= 1 else hashlib.md5('\n'.join(slices).encode()).hexdigest().upper()
cas = {'name': name, 'size': size, 'md5': md5, 'sliceMd5': slice_md5, 'create_time': time.strftime('%Y-%m-%d %H:%M:%S')}
b64 = base64.b64encode(json.dumps(cas, ensure_ascii=False).encode()).decode()
open('/mnt/usb1_2-3/photos/画江湖之不良人.S07E01.2025.4K.cas','w').write(b64)
print('CAS_MD5', md5)
print('CAS_SLICES', len(slices))
print('CAS_B64', b64)
PYEOF
echo "[3/3] 完成，CAS 已存 /mnt/usb1_2-3/photos/"
echo "===== 全部完成 ====="
