#!/usr/bin/env python3
# Fleet agent: runs on each VPS, binds WG IP only, token-gated.
# Endpoints: GET /status, GET /logs?kind=service|container&name=&lines=, POST /action
import json, os, re, subprocess, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

BASE = os.environ.get('FLEET_BASE', '/opt/fleet-agent')
TOKEN_FILE = os.path.join(BASE, 'token')
AUDIT_FILE = os.path.join(BASE, 'audit.jsonl')
BIND_IP = os.environ.get('FLEET_BIND', '127.0.0.1')
PORT = int(os.environ.get('FLEET_PORT', '18320'))
NODE_NAME = os.environ.get('FLEET_NODE', 'node')
SINGBOX_CFG = os.environ.get('FLEET_SINGBOX_CFG', '/etc/sing-box-alist/config.json')
SINGBOX_SVC = os.environ.get('FLEET_SINGBOX_SVC', 'sing-box-alist')

try:
    TOKEN = open(TOKEN_FILE).read().strip()
except Exception:
    TOKEN = ''

DANGEROUS_SERVICES = {'wg-quick@wg0', 'docker', 'ssh', 'sshd', 'fleet-agent', 'networking', 'systemd-networkd'}
NAME_RE = re.compile(r'^[A-Za-z0-9_@.\-]{1,80}$')

def run(cmd, timeout=20):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout or '') + (r.stderr or '')
    except Exception as e:
        return 1, str(e)

def audit(action, target, ok, detail=''):
    try:
        with open(AUDIT_FILE, 'a') as f:
            f.write(json.dumps({'ts': int(time.time()), 'action': action, 'target': target, 'ok': ok, 'detail': detail[:200]}) + '\n')
    except Exception:
        pass

def sys_info():
    load = [0.0]
    try:
        load = [round(float(x), 2) for x in open('/proc/loadavg').read().split()[:1]]
    except Exception:
        pass
    mem_pct = None
    try:
        info = {}
        for line in open('/proc/meminfo'):
            parts = line.split(':')
            if len(parts) == 2:
                info[parts[0]] = int(parts[1].split()[0])
        if info.get('MemTotal'):
            mem_pct = round(100 * (1 - info.get('MemAvailable', 0) / info['MemTotal']), 1)
    except Exception:
        pass
    disk_pct = None
    try:
        st = os.statvfs('/')
        disk_pct = round(100 * (1 - st.f_bavail / st.f_blocks), 1)
    except Exception:
        pass
    uptime = None
    try:
        uptime = int(float(open('/proc/uptime').read().split()[0]))
    except Exception:
        pass
    return {'load': load, 'mem_used_pct': mem_pct, 'disk_used_pct': disk_pct, 'uptime_s': uptime}

def wg_info():
    rc, out = run(['wg', 'show', 'wg0', 'dump'], timeout=5)
    if rc != 0:
        return {'present': False}
    lines = out.strip().splitlines()
    peers = []
    for line in lines[1:]:
        f = line.split('\t')
        if len(f) >= 8:
            hs = int(f[4]) if f[4].isdigit() else 0
            peers.append({'endpoint': f[2], 'handshake_age': int(time.time()) - hs if hs else None,
                          'rx': int(f[5]) if f[5].isdigit() else 0, 'tx': int(f[6]) if f[6].isdigit() else 0})
    return {'present': True, 'peers': peers}

def services():
    rc, out = run(['systemctl', 'list-units', '--type=service', '--all', '--no-legend', '--plain'], timeout=15)
    res = []
    if rc != 0:
        return res
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[0].endswith('.service'):
            name = parts[0][:-8]
            res.append({'name': name, 'active': parts[2], 'sub': parts[3]})
    return res

def containers():
    rc, out = run(['docker', 'ps', '-a', '--format', '{{.Names}}\t{{.State}}\t{{.Status}}\t{{.Image}}'], timeout=15)
    res = []
    if rc != 0:
        return res
    for line in out.splitlines():
        f = line.split('\t')
        if len(f) >= 3:
            res.append({'name': f[0], 'state': f[1], 'status': f[2], 'image': f[3] if len(f) > 3 else ''})
    return res

def singbox_rules():
    try:
        cfg = json.load(open(SINGBOX_CFG))
    except Exception:
        return None
    rules = []
    for r in cfg.get('route', {}).get('rules', []):
        doms = r.get('domain_suffix') or r.get('domain') or []
        if isinstance(doms, str):
            doms = [doms]
        if doms:
            rules.append({'domains': doms, 'outbound': r.get('outbound', '')})
    outs = [o.get('tag') for o in cfg.get('outbounds', []) if o.get('tag')]
    return {'rules': rules, 'outbounds': outs}

SB_HIST = '/opt/fleet-agent/sb_history.json'
SB_HIST_OLD = '/opt/wg-monitor/sb_history.json'

def sb_collect():
    # parse sing-box-alist journal (last 3 min), append new hits to 24h history
    rc, out = run(['journalctl', '-u', 'sing-box-alist', '--no-pager', '--since', '3 minutes ago'], timeout=15)
    if rc != 0:
        return
    hits = {}
    for line in out.splitlines():
        m = re.search(r'\[(\d+) [\d.]+ms\] (?:inbound/\w+\[\w+\]: inbound connection to|outbound/\w+\[([\w-]+)\]: outbound connection to) ([\w.-]+):(\d+)', line)
        if not m:
            continue
        cid, outbound, domain, port = m.group(1), m.group(2), m.group(3), m.group(4)
        h = hits.setdefault(cid, {'domain': domain, 'port': int(port), 'outbound': ''})
        if outbound:
            h['outbound'] = outbound
    now = int(time.time())
    hist = []
    for f in (SB_HIST, SB_HIST_OLD):
        try:
            hist = json.load(open(f)); break
        except Exception:
            continue
    seen = {(h['ts'] // 60, h['domain'], h['outbound']) for h in hist}
    for h in hits.values():
        d = h['domain']
        if '189.cn' in d or 'ctyun.cn' in d or 'chinatelecom.cn' in d:
            cat = '天翼验证'
        elif 'quark.cn' in d:
            cat = '夸克'
        elif 'baidu.com' in d:
            cat = '百度网盘'
        else:
            cat = '其他域名'
        key = (now // 60, d, h['outbound'])
        if key in seen:
            continue
        hist.append({'ts': now, 'domain': d, 'port': h['port'], 'outbound': h['outbound'], 'cat': cat})
        seen.add(key)
    hist = [h for h in hist if now - h['ts'] < 86400][-300:]
    try:
        tmp = SB_HIST + '.tmp'
        json.dump(hist, open(tmp, 'w'), ensure_ascii=False)
        os.replace(tmp, SB_HIST)
    except Exception:
        pass

def sb_loop():
    while True:
        try:
            sb_collect()
        except Exception:
            pass
        time.sleep(60)

def sb_hits():
    for f in (SB_HIST, SB_HIST_OLD):
        try:
            hist = json.load(open(f))
            counts = {}
            for h in hist:
                counts[h['cat']] = counts.get(h['cat'], 0) + 1
            return hist[-300:], counts
        except Exception:
            continue
    return [], {}


# ---- per-flow ledger (conntrack deltas, 60s) ----
FLOW_PREV = {}
FLOWS = []
FLOW_LOCK = threading.Lock()

def own_ips():
    ips = {BIND_IP}
    rc, out = run(['ip', '-o', 'addr', 'show'], timeout=10)
    for m in re.finditer(r'inet (\d+\.\d+\.\d+\.\d+)', out):
        ips.add(m.group(1))
    return ips

OWN_IPS = None

def parse_conntrack():
    entries = {}
    try:
        lines = open('/proc/net/nf_conntrack').read().splitlines()
    except Exception:
        return entries
    for line in lines:
        parts = line.split()
        if len(parts) < 8:
            continue
        proto = parts[2]
        kv = {}
        seq = []
        for tok in parts[3:]:
            if '=' in tok:
                k, v = tok.split('=', 1)
                seq.append((k, v))
        # original tuple first src/dst/sport/dport/bytes, reply tuple second
        srcs = [v for k, v in seq if k == 'src']
        dsts = [v for k, v in seq if k == 'dst']
        sports = [v for k, v in seq if k == 'sport']
        dports = [v for k, v in seq if k == 'dport']
        bytess = [v for k, v in seq if k == 'bytes']
        if not (srcs and dsts):
            continue
        src, dst = srcs[0], dsts[0]
        sport = sports[0] if sports else ''
        dport = dports[0] if dports else ''
        ob = int(bytess[0]) if bytess else 0
        rb = int(bytess[1]) if len(bytess) > 1 else 0
        key = (proto, src, sport, dst, dport)
        entries[key] = (ob, rb)
    return entries

def flow_collect():
    global OWN_IPS
    if OWN_IPS is None:
        OWN_IPS = own_ips()
    cur = parse_conntrack()
    flows = []
    for (proto, src, sport, dst, dport), (ob, rb) in cur.items():
        if dport == '51820' or sport == '51820':
            continue
        pob, prb = FLOW_PREV.get((proto, src, sport, dst, dport), (ob, rb))
        dob, drb = ob - pob, rb - prb
        if dob < 0: dob = ob
        if drb < 0: drb = rb
        if dob == 0 and drb == 0:
            continue
        if src in OWN_IPS:
            up, down, remote, rport, lport = dob, drb, dst, dport, sport
        elif dst in OWN_IPS:
            up, down, remote, rport, lport = drb, dob, src, sport, dport
        else:
            continue
        if remote == '10.66.0.2':
            cat = '经N1'
        elif remote.startswith('10.66.0.'):
            cat = '内网互通'
        elif remote.startswith('127.') or remote == '::1':
            cat = '本机'
        else:
            cat = '外网'
        flows.append({'src': src, 'sport': sport, 'dst': dst, 'dport': dport,
                      'proto': proto, 'cat': cat, 'up': up, 'down': down})
    FLOW_PREV.clear(); FLOW_PREV.update(cur)
    flows.sort(key=lambda f: -(f['up'] + f['down']))
    with FLOW_LOCK:
        FLOWS.clear(); FLOWS.extend(flows[:200])

def flow_loop():
    # enable conntrack accounting if permitted
    run(['sysctl', '-w', 'net.netfilter.nf_conntrack_acct=1'], timeout=10)
    while True:
        try:
            flow_collect()
        except Exception:
            pass
        time.sleep(60)

def node_flows():
    with FLOW_LOCK:
        return list(FLOWS)


PUBIP = {'ts': 0, 'ip': None}
def pub_ip():
    now = int(time.time())
    if PUBIP['ip'] and now - PUBIP['ts'] < 300:
        return PUBIP['ip']
    ip = None
    for url in ('https://api.ipify.org', 'https://ifconfig.me/ip'):
        rc, out = run(['curl', '-s', '-m', '8', url], timeout=12)
        cand = out.strip()
        if re.match(r'^\d+\.\d+\.\d+\.\d+$', cand):
            ip = cand
            break
    if not ip:
        rc, out = run(['ip', 'route', 'get', '1.1.1.1'], timeout=8)
        m = re.search(r'src (\d+\.\d+\.\d+\.\d+)', out)
        if m:
            ip = m.group(1)
    if ip:
        PUBIP['ip'] = ip; PUBIP['ts'] = now
    return PUBIP['ip']

def collect():
    sb = singbox_rules()
    hits, counts = sb_hits() if sb else ([], {})
    return {
        'node': NODE_NAME, 'ts': int(time.time()),
        'sys': sys_info(), 'wg': wg_info(),
        'services': services(), 'containers': containers(),
        'singbox': sb, 'sb_hits': hits, 'sb_counts': counts, 'flows': node_flows(),
        'pub_ip': pub_ip(),
    }

CACHE = {'ts': 0, 'data': None}
LOCK = threading.Lock()

def collect_cached():
    with LOCK:
        if CACHE['data'] and time.time() - CACHE['ts'] < 20:
            return CACHE['data']
        data = collect()
        CACHE['ts'] = time.time(); CACHE['data'] = data
        return data

def do_action(action, target, extra):
    if action in ('restart-service', 'start-service', 'stop-service'):
        if not NAME_RE.match(target or ''):
            return False, 'bad service name'
        if action == 'stop-service' and target in DANGEROUS_SERVICES:
            return False, 'protected service'
        verb = {'restart-service': 'restart', 'start-service': 'start', 'stop-service': 'stop'}[action]
        rc, out = run(['systemctl', verb, target], timeout=40)
        return rc == 0, out.strip()[-200:]
    if action in ('restart-container', 'start-container', 'stop-container', 'pause-container', 'unpause-container'):
        if not NAME_RE.match(target or ''):
            return False, 'bad container name'
        verb = action.split('-')[0]
        rc, out = run(['docker', verb, target], timeout=60)
        return rc == 0, out.strip()[-200:]
    if action == 'set-n1-endpoint':
        ep = (payload.get('endpoint') or '').strip()
        if not re.match(r'^\d+\.\d+\.\d+\.\d+$', ep):
            return {'ok': False, 'error': 'bad endpoint'}
        try:
            conf_path = '/etc/wireguard/wg0.conf'
            conf = open(conf_path).read()
            if 'Endpoint =' in conf:
                conf = re.sub(r'Endpoint = .*', 'Endpoint = %s:51820' % ep, conf)
            else:
                conf = conf.replace('AllowedIPs = 10.66.0.2/32', 'AllowedIPs = 10.66.0.2/32\nEndpoint = %s:51820\nPersistentKeepalive = 25' % ep)
            if 'PersistentKeepalive' not in conf:
                conf = conf.replace('Endpoint = %s:51820' % ep, 'Endpoint = %s:51820\nPersistentKeepalive = 25' % ep)
            open(conf_path, 'w').write(conf)
            run(['wg', 'set', 'wg0', 'peer', 'M3pPRHbhVs/R0peSc2ZzkJj1jhmRt1g0sx9D69gQOzw=', 'endpoint', '%s:51820' % ep, 'persistent-keepalive', '25'], timeout=10)
            audit('set-n1-endpoint', ep, True)
            return {'ok': True}
        except Exception as e:
            return {'ok': False, 'error': str(e)}

    if action == 'set-token':
        nt = (payload.get('token') or '').strip()
        if len(nt) < 16:
            return {'ok': False, 'error': 'token too short'}
        try:
            tmp = TOKEN_FILE + '.tmp'
            with open(tmp, 'w') as f:
                f.write(nt)
            os.chmod(tmp, 0o600)
            os.replace(tmp, TOKEN_FILE)
            globals()['TOKEN'] = nt
            audit('set-token', '', True)
            return {'ok': True}
        except Exception as e:
            return {'ok': False, 'error': str(e)}

    if action == 'restart-wg':
        def later():
            time.sleep(1)
            run(['systemctl', 'restart', 'wg-quick@wg0'], timeout=30)
        threading.Thread(target=later, daemon=True).start()
        return True, 'wg restart scheduled'
    if action in ('rule-add', 'rule-del', 'rule-set'):
        return singbox_rule_edit(action, extra or {})
    return False, 'unknown action'

def singbox_rule_edit(action, extra):
    domain = (extra.get('domain') or '').strip().lower()
    outbound = (extra.get('outbound') or '').strip()
    if not re.match(r'^[a-z0-9.\-]{3,80}$', domain):
        return False, 'bad domain'
    try:
        cfg = json.load(open(SINGBOX_CFG))
    except Exception as e:
        return False, 'config unreadable: %s' % e
    outs = [o.get('tag') for o in cfg.get('outbounds', [])]
    if action in ('rule-add', 'rule-set') and outbound not in outs:
        return False, 'unknown outbound'
    rules = cfg.setdefault('route', {}).setdefault('rules', [])
    def doms_of(r):
        d = r.get('domain_suffix') or r.get('domain') or []
        return [d] if isinstance(d, str) else d
    if action == 'rule-add':
        rules.insert(0, {'domain_suffix': [domain], 'outbound': outbound})
    elif action == 'rule-del':
        hit = False
        kept = []
        for r in rules:
            doms = doms_of(r)
            if domain in doms:
                hit = True
                doms = [d for d in doms if d != domain]
                if not doms:
                    continue
                key = 'domain_suffix' if r.get('domain_suffix') else 'domain'
                r = dict(r); r[key] = doms
            kept.append(r)
        if not hit:
            return False, 'rule not found'
        rules[:] = kept
    elif action == 'rule-set':
        hit = False
        for r in rules:
            if domain in doms_of(r):
                r['outbound'] = outbound; hit = True
        if not hit:
            return False, 'rule not found'
    bak = SINGBOX_CFG + '.bak-fleet'
    try:
        open(bak, 'w').write(open(SINGBOX_CFG).read())
        tmp = SINGBOX_CFG + '.tmp'
        json.dump(cfg, open(tmp, 'w'), indent=2, ensure_ascii=False)
        rc, out = run(['sing-box', 'check', '-c', tmp], timeout=20)
        if rc != 0:
            os.remove(tmp)
            return False, 'check failed: ' + out.strip()[-200:]
        os.replace(tmp, SINGBOX_CFG)
        rc, out = run(['systemctl', 'restart', SINGBOX_SVC], timeout=40)
        if rc != 0:
            os.replace(bak, SINGBOX_CFG)
            run(['systemctl', 'restart', SINGBOX_SVC], timeout=40)
            return False, 'restart failed, rolled back'
        return True, 'rule applied'
    except Exception as e:
        return False, str(e)

def get_logs(kind, name, lines, since=0):
    lines = max(10, min(int(lines or 80), 300))
    if not NAME_RE.match(name or ''):
        return 'bad name'
    try:
        since = int(since or 0)
    except Exception:
        since = 0
    if kind == 'container':
        cmd = ['docker', 'logs', '--tail', str(lines)]
        if since > 0:
            cmd += ['--since', str(since)]
        cmd.append(name)
        rc, out = run(cmd, timeout=20)
    else:
        cmd = ['journalctl', '-u', name, '--no-pager', '-n', str(lines)]
        if since > 0:
            cmd += ['--since', '@' + str(since)]
        rc, out = run(cmd, timeout=20)
    return out[-12000:]

class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def reply(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def authed(self):
        return TOKEN and self.headers.get('X-Fleet-Token') == TOKEN
    def do_GET(self):
        if not self.authed():
            return self.reply(403, {'ok': False, 'error': 'unauthorized'})
        u = urlparse(self.path)
        if u.path == '/rules':
            return self.reply(200, {'singbox': singbox_rules()})
        if u.path == '/status':
            return self.reply(200, collect_cached())
        if u.path == '/logs':
            q = parse_qs(u.query)
            txt = get_logs(q.get('kind', ['service'])[0], q.get('name', [''])[0], q.get('lines', ['80'])[0], q.get('since', ['0'])[0])
            return self.reply(200, {'ok': True, 'log': txt})
        if u.path == '/audit':
            try:
                rows = [json.loads(x) for x in open(AUDIT_FILE).read().splitlines()[-50:]]
            except Exception:
                rows = []
            return self.reply(200, {'ok': True, 'audit': rows})
        return self.reply(404, {'ok': False, 'error': 'not found'})
    def do_POST(self):
        if not self.authed():
            return self.reply(403, {'ok': False, 'error': 'unauthorized'})
        u = urlparse(self.path)
        if u.path != '/action':
            return self.reply(404, {'ok': False, 'error': 'not found'})
        try:
            body = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))) or b'{}')
        except Exception:
            return self.reply(400, {'ok': False, 'error': 'bad json'})
        action = body.get('action', '')
        target = body.get('target', '')
        ok, detail = do_action(action, target, body)
        audit(action, target, ok, detail)
        with LOCK:
            CACHE['ts'] = 0
        return self.reply(200, {'ok': ok, 'detail': detail})

if __name__ == '__main__':
    threading.Thread(target=sb_loop, daemon=True).start()
    threading.Thread(target=flow_loop, daemon=True).start()
    ThreadingHTTPServer((BIND_IP, PORT), H).serve_forever()
