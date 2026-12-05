#!/bin/sh
echo "===== 不良人 S07E01 CAS 计算（v6 带凭据下载） ====="
echo "[1/4] 经 WG 取夸克凭据并在本机签直链..."
python3 - <<'PYEOF'
import json, urllib.request
cookie = json.load(urllib.request.urlopen('http://10.66.0.3:18099/', timeout=10))['cookie']
H = {'Cookie': cookie, 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch', 'Referer': 'https://pan.quark.cn/'}
def get(url):
    return json.load(urllib.request.urlopen(urllib.request.Request(url, headers=H), timeout=30))
def ls(fid):
    return get(f'https://drive-pc.quark.cn/1/clouddrive/file/sort?pr=ucpro&fr=pc&pdir_fid={fid}&_page=1&_size=100&_fetch_total=1&_fetch_sub_dirs=0&_sort=file_type:asc,updated_at:desc')['data']['list']
fid = '0'
for name in ['来自：BT磁力链下载', '画江湖之不良人第 7 季']:
    fid = [f for f in ls(fid) if f['file_name'] == name][0]['fid']
ep1 = [f for f in ls(fid) if 'S07E01' in f['file_name']][0]
req = urllib.request.Request('https://drive-pc.quark.cn/1/clouddrive/file/download?pr=ucpro&fr=pc', data=json.dumps({'fids': [ep1['fid']]}).encode(), headers={**H, 'Content-Type': 'application/json'})
r = json.load(urllib.request.urlopen(req, timeout=30))
open('/tmp/cas-url.txt','w').write(r['data'][0]['download_url'])
open('/tmp/cas-cookie.txt','w').write(cookie)
print('  ok 直链已签')
PYEOF
echo "[2/4] 直连下载第一集（679MB）..."
mkdir -p /tmp/cas-test
rm -f /tmp/cas-test/ep1.mp4
curl -L --connect-timeout 20 -H "Cookie: $(cat /tmp/cas-cookie.txt)" -H "Referer: https://pan.quark.cn/" -H "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch" -o /tmp/cas-test/ep1.mp4 "$(cat /tmp/cas-url.txt)"
SZ=$(wc -c < /tmp/cas-test/ep1.mp4 2>/dev/null || echo 0)
echo "  下载大小 $SZ / 678893058"
if [ "$SZ" != "678893058" ]; then echo "--- 服务器返回内容（前 300 字节）---"; head -c 300 /tmp/cas-test/ep1.mp4; echo; echo "下载未完成"; exit 1; fi
echo "  ok 下载完成"
echo "[3/4] 计算 CAS..."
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
echo "[4/4] 完成，CAS 已存 /mnt/usb1_2-3/photos/"
echo "===== 全部完成 ====="
