#!/usr/bin/env python3
# 经 N1 AList 代理流式读夸克文件，算天翼 CAS（已实证算法），CAS 上传到天翼 cas-test
# 用法: python3 quark-cas-gen.py [集号]   例: python3 quark-cas-gen.py 1  只算 E01 做探针；不带参数算全部
import json, urllib.request, urllib.parse, hashlib, base64, time, os, getpass, sys

ALIST = "http://192.168.5.3:5244"
SRC_DIR = "/夸克云盘/来自：BT磁力链下载/【高清剧集网发布 www.BTHDTV.com】成何体统[全32集][国语音轨+简繁英字幕].How.Dare.You.S01.2026.2160p.IQ.WEB-DL.H265.DDP5.1-ColorWEB"
CAS_DIR = "/天翼云盘/我的视频/影视/cas-test"
SLICE = 10485760
OUT = os.path.expanduser("~/chenghetitong-cas")
os.makedirs(OUT, exist_ok=True)
EPS = [a.zfill(2) for a in sys.argv[1:]] or None

user = input("AList 用户名: ").strip()
pwd = getpass.getpass("AList 密码: ")

def call(path, body=None, tok=None, method=None, raw=None, headers=None):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    h = {"Content-Type": "application/json"}
    if tok:
        h["Authorization"] = tok
    if headers:
        h.update(headers)
    req = urllib.request.Request(ALIST + path, data=data, headers=h, method=method or ("POST" if data else "GET"))
    return json.load(urllib.request.urlopen(req, timeout=30))

otp = input("两步验证码(没有就直接回车): ").strip()
resp = call("/api/auth/login", {"username": user, "password": pwd, "otp_code": otp})
if not resp.get("data"):
    print("登录失败:", resp.get("message"), resp.get("code"))
    sys.exit(1)
tok = resp["data"]["token"]
print("登录成功")

def ls(p):
    r = call("/api/fs/list", {"path": p, "page": 1, "per_page": 200, "refresh": True}, tok)
    return (r.get("data") or {}).get("content") or []

files = [c for c in ls(SRC_DIR) if not c["is_dir"]]
files.sort(key=lambda c: c["name"])
if EPS:
    files = [c for c in files if any(("S01E" + e) in c["name"] for e in EPS)]
print("要算", len(files), "个文件")

for c in files:
    name, size = c["name"], c["size"]
    cas_path = os.path.join(OUT, "." + name + ".cas")
    if os.path.exists(cas_path):
        print("跳过(已有)", name[-40:])
        continue
    md5 = slice_md5s = None
    got = 0
    t0 = time.time()
    for attempt in range(1, 4):
        try:
            r = call("/api/fs/get", {"path": SRC_DIR + "/" + name}, tok)
            url = r["data"]["raw_url"].replace("127.0.0.1:5244", "192.168.5.3:5244")
            md5 = hashlib.md5()
            slice_md5s = []
            cur = hashlib.md5()
            cur_len = 0
            got = 0
            last_print = time.time()
            with urllib.request.urlopen(url, timeout=120) as resp:
                while True:
                    chunk = resp.read(1024 * 1024)
                    if not chunk:
                        break
                    if time.time() - last_print >= 30:
                        last_print = time.time()
                        el = time.time() - t0
                        spd = got / el / 1048576 if el > 0 else 0
                        print(f"进度 {got / size * 100:.1f}%  {got / 1048576:.0f}/{size / 1048576:.0f} MB  {spd:.2f} MB/s  已用 {el:.0f}s", flush=True)
                    md5.update(chunk)
                    off = 0
                    while off < len(chunk):
                        take = min(SLICE - cur_len, len(chunk) - off)
                        cur.update(chunk[off:off + take])
                        cur_len += take
                        off += take
                        if cur_len == SLICE:
                            slice_md5s.append(cur.hexdigest().upper())
                            cur = hashlib.md5()
                            cur_len = 0
                    got += len(chunk)
            if cur_len > 0:
                slice_md5s.append(cur.hexdigest().upper())
            if got != size:
                raise IOError(f"短读 {got}/{size}，连接中途断开")
            break
        except Exception as e:
            print("第", attempt, "次失败:", e)
            time.sleep(5)
    else:
        print("三次都失败，跳过", name[-40:])
        continue
    print("下载字节:", got, "期望:", size)
    if got != size:
        print("大小不对，跳过", name[-40:])
        continue
    file_md5 = md5.hexdigest().upper()
    if len(slice_md5s) <= 1:
        slice_md5 = file_md5
    else:
        slice_md5 = hashlib.md5("\n".join(slice_md5s).encode()).hexdigest().upper()
    cas = {"name": name, "size": size, "md5": file_md5, "sliceMd5": slice_md5,
           "create_time": str(int(time.time()))}
    content = base64.b64encode(json.dumps(cas, ensure_ascii=False).encode()).decode()
    open(cas_path, "w").write(content)
    p = urllib.parse.quote(CAS_DIR + "/." + name + ".cas")
    r2 = call("/api/fs/put", tok=tok, method="PUT", raw=content.encode(),
              headers={"File-Path": p, "Content-Type": "application/octet-stream"})
    print("完成", name[-40:], round(size / 1048576 / max(time.time() - t0, 1), 1), "MB/s", "上传CAS:", r2.get("code"), r2.get("message"))
    print("CAS内容:", content)

print("全部完成，CAS 在", OUT)
