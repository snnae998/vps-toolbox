#!/bin/bash
# 一键检测送中：Google 与 Meta 对本机出口 IP 的地区判定 + 流媒体/AI 解锁网格
#   流媒体 TikTok/Disney+/Netflix/YouTube/AmazonPV/HBOMax/iQiyi，AI ChatGPT/Claude/Gemini/MetaAI/Grok/Reddit/Wikipedia
#   Google 信号一 YouTube（与 xykt IPQuality 同一口径）：premium 页是否跳 google.cn
#   Google 信号二 Google Play 商店首页显示的判定国家（申诉表 9308722 修的就是它）
#   Meta 信号 Instagram 首页 SSR 的 PolarisSiteData country_code
#     （机制借鉴 magicno meta-locate.sh，自己实现；Meta 单独一行，
#       与 Google 判定地区不一致标「异常」，不污染 Google 结论）
# 双通道对照（借鉴 google-locate.sh 的 DoH 直连思路）：
#   本地路走系统 DNS；直连路用 DoH 拿官方解析、钉 IP 直连。
#   两路地区不一致 = 本地 DNS 被改写（DNS 解锁 / fake-ip / 商家劫持），
#   本地路测到的是假地区，真判定以直连路为准。
# 用法：bash songzhong.sh        或        bash <(curl -sL <脚本地址>)

COOKIE='YSC=BiCUU3-5Gdk; CONSENT=YES+cb.20220301-11-p0.en+FX+700; GPS=1; VISITOR_INFO1_LIVE=4VwPMkB7W5A; PREF=tz=Asia.Shanghai; _gcl_au=1.1.1809531354.1646633279'
URL='https://www.youtube.com/premium'
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36'

# 颜色开关必须在主 shell 先定好：status_cell 等函数在 $(...) 子 shell 里执行，
# 子 shell 的 stdout 是管道，[ -t 1 ] 恒假，现场判断会把色块全吞掉。
if [ -z "$NO_COLOR" ] && { [ -t 1 ] || [ -n "$SZ_COLOR" ]; }; then SZ_COLOR=1; else SZ_COLOR=''; fi

fetch_yt() {
    local stack="$1"; shift
    curl -"$stack" -sL --max-time 15 "$@" "$URL" -b "$COOKIE" -H "user-agent: $UA" 2>/dev/null
}

# 判定口径与 xykt/IPQuality 一致：页面含 google.cn 即送中；
# 地区取 contentRegion 首个出现值（与探针 agent 同口径）
classify() {
    local body="$1"
    case "$body" in
        *google.cn*) echo "CN"; return ;;
    esac
    printf '%s' "$body" | grep -o '"contentRegion":"[A-Z][A-Z]"' | head -1 | cut -d'"' -f4
}

play_country() {
    local stack="$1"
    curl -"$stack" -sL --max-time 15 'https://play.google.com/' \
        -H 'accept-language: en-US;q=0.9' -H "user-agent: $UA" 2>/dev/null \
        | grep -o 'class="yVZQTb">[^<(]*' | head -1 | sed 's/.*>//' | sed 's/[[:space:]]*$//'
}

# DoH 拿指定域名的官方解析 IP 集（1.1.1.1 → dns.google）
doh_ips() {
    local stack="$1" host="${2:-www.youtube.com}" type out
    [ "$stack" = "6" ] && type="AAAA" || type="A"
    out=$(curl -s --max-time 10 "https://1.1.1.1/dns-query?name=$host&type=$type" -H 'accept: application/dns-json' 2>/dev/null \
        | grep -o '"data":"[^"]*"' | cut -d'"' -f4 | grep -E '^[0-9a-fA-F:.]+$')
    if [ -z "$out" ]; then
        out=$(curl -s --max-time 10 "https://dns.google/resolve?name=$host&type=$type" 2>/dev/null \
            | grep -o '"data":"[^"]*"' | cut -d'"' -f4 | grep -E '^[0-9a-fA-F:.]+$')
    fi
    printf '%s' "$out"
}

# ---- Meta（Instagram）----
# 首页 SSR 的 PolarisSiteData 里 country_code 即边缘按出口 IP 判定的国家；
# 裸请求会吃登录墙，需带浏览器头集才拿得到 SSR 首屏。
fetch_ig() {
    local stack="$1"; shift
    curl -"$stack" -sL --max-time 15 "$@" 'https://www.instagram.com/' \
        -H "user-agent: $UA" \
        -H 'accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' \
        -H 'accept-language: en-US,en;q=0.9' \
        -H 'sec-fetch-dest: document' -H 'sec-fetch-mode: navigate' \
        -H 'sec-fetch-site: none' -H 'upgrade-insecure-requests: 1' 2>/dev/null
}

meta_region() {
    printf '%s' "$1" | grep -o '"country_code":"[A-Za-z][A-Za-z]"' | tail -1 \
        | cut -d'"' -f4 | tr 'a-z' 'A-Z'
}

fetch_ig_direct() {
    local stack="$1" body real_ip
    body=$(fetch_ig "$stack" --doh-url "https://1.1.1.1/dns-query")
    if [ -z "$(meta_region "$body")" ]; then
        body=$(fetch_ig "$stack" --doh-url "https://dns.google/resolve")
    fi
    if [ -z "$(meta_region "$body")" ]; then
        real_ip=$(doh_ips "$stack" www.instagram.com | head -1)
        if [ -n "$real_ip" ]; then
            case "$real_ip" in
                *:*) body=$(fetch_ig "$stack" --resolve "www.instagram.com:443:[${real_ip}]") ;;
                *)   body=$(fetch_ig "$stack" --resolve "www.instagram.com:443:${real_ip}") ;;
            esac
        fi
    fi
    printf '%s' "$body"
}

# Play 国家名 → 代码（输出并列时与 YouTube 代码同口径）
play_code() {
    case "$1" in
        "United States") echo US ;; "Hong Kong") echo HK ;; China) echo CN ;;
        Singapore) echo SG ;; Japan) echo JP ;; Germany) echo DE ;;
        "United Kingdom") echo GB ;; Taiwan) echo TW ;; "South Korea") echo KR ;;
        Malaysia) echo MY ;; Canada) echo CA ;; Australia) echo AU ;;
        France) echo FR ;; Netherlands) echo NL ;; India) echo IN ;;
        Brazil) echo BR ;; *) echo "$1" ;;
    esac
}

fetch_yt_direct() {
    local stack="$1" body real_ip
    body=$(fetch_yt "$stack" --doh-url "https://1.1.1.1/dns-query")
    if [ -z "$body" ]; then
        body=$(fetch_yt "$stack" --doh-url "https://dns.google/resolve")
    fi
    if [ -z "$body" ]; then
        real_ip=$(doh_ips "$stack" | head -1)
        [ -n "$real_ip" ] && body=$(fetch_yt "$stack" --resolve "www.youtube.com:443:${real_ip}")
    fi
    printf '%s' "$body"
}

# 本地解析 www.youtube.com（dig → nslookup → getent）
resolve_local() {
    local stack="$1" host="${2:-www.youtube.com}" out=""
    if command -v dig >/dev/null 2>&1; then
        out=$(dig +short "-$stack" "$host" "$([ "$stack" = "6" ] && echo AAAA || echo A)" 2>/dev/null \
            | grep -E '^[0-9a-fA-F:.]+$' | head -1)
    fi
    if [ -z "$out" ] && command -v nslookup >/dev/null 2>&1; then
        out=$(nslookup "-type=$([ "$stack" = "6" ] && echo AAAA || echo A)" "$host" 2>/dev/null \
            | awk '/^Address: /{print $2}' | grep -E '^[0-9a-fA-F:.]+$' | head -1)
    fi
    if [ -z "$out" ] && command -v getent >/dev/null 2>&1; then
        out=$(getent ahosts "$host" 2>/dev/null | awk '{print $1}' | grep -E '^[0-9a-fA-F:.]+$' \
            | { if [ "$stack" = "6" ]; then grep ':'; else grep -v ':'; fi; } | head -1)
    fi
    printf '%s' "$out"
}

is_private_ip() {
    case "$1" in
        10.*|127.*|0.*|192.168.*|169.254.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*|198.1[89].*|::1|fe80:*|fc*|fd*) return 0 ;;
        *) return 1 ;;
    esac
}

# IP 打码：v4 隐藏后两段；v6 保留前两组与末组、中间打码
mask_ip() {
    local ip="$1"
    case "$ip" in
        *:*)
            local g1 g2 last
            g1=$(printf '%s' "$ip" | cut -d: -f1)
            g2=$(printf '%s' "$ip" | cut -d: -f2)
            last=$(printf '%s' "$ip" | awk -F: '{print $NF}')
            [ -z "$last" ] && last="1"
            printf '%s:%s:xxxx::%s' "$g1" "$g2" "$last"
            ;;
        *)
            printf '%s' "$ip" | awk -F. '{print $1"."$2".xxx.xxx"}'
            ;;
    esac
}

# ---------- 流媒体 / AI 解锁网格 ----------
# 判定标准逐项对齐 xykt IPQuality（端点/特征/状态分类/地区提取），代码自写。
# 状态：yes解锁 limited受约束 pending待支持 readonly只读 noipv6无IPv6 blocked/no屏蔽
#       cn中国 org仅自制 web仅网页 app仅APP idc机房 captcha需验证 noprem禁会员 bad失败
# 方式：原生 / DNS（本地解析私网·与DNS同/24·随机子域通配符 = DNS 改写）

dns_type() {
    local stack="$1" host="$2" lip srv rnd
    lip=$(resolve_local "$stack" "$host")
    if [ -n "$lip" ] && is_private_ip "$lip"; then echo "DNS"; return; fi
    if command -v nslookup >/dev/null 2>&1; then
        srv=$(nslookup "$host" 2>/dev/null | awk '/^Server:/{print $2}' | head -1)
        case "$lip" in *.*.*.*)
            case "$srv" in *.*.*.*)
                if [ "$(printf '%s' "$lip" | cut -d. -f1-3)" = "$(printf '%s' "$srv" | cut -d. -f1-3)" ]; then
                    echo "DNS"; return
                fi ;;
            esac ;;
        esac
    fi
    rnd="test$RANDOM$RANDOM.$host"
    if [ -n "$(resolve_local "$stack" "$rnd")" ] && [ -z "$(doh_ips "$stack" "$rnd")" ]; then
        echo "DNS"; return
    fi
    echo "原生"
}
has_aaaa() { # v6 前置：域名无 AAAA 直接无IPv6（xykt resolve_aaaa 口径）
    [ "$1" != "6" ] && return 0
    local ip=""
    if command -v dig >/dev/null 2>&1; then
        ip=$(dig +short +time=2 +tries=1 AAAA "$2" 2>/dev/null | grep -E '^[0-9a-fA-F:]+$' | grep ':' | head -1)
    fi
    if [ -z "$ip" ] && command -v getent >/dev/null 2>&1; then
        ip=$(getent ahostsv6 "$2" 2>/dev/null | awk '$1 ~ /:/ && $1 !~ /^::ffff:/ {print $1; exit}')
    fi
    [ -n "$ip" ]
}
http_get() { local stack="$1" url="$2"; shift 2
    curl -"$stack" -sL --max-time 10 -A "$UA" -H 'accept-language: en-US,en;q=0.9' \
        "$@" -w '\n%{http_code}' "$url" 2>/dev/null; }
body_of() { printf '%s' "$1" | sed '$d'; }
code_of() { printf '%s' "$1" | tail -n 1 | tr -d '\r'; }
trace_loc() { curl -"$1" -s --max-time 8 -A "$UA" "https://$2/cdn-cgi/trace" 2>/dev/null \
        | sed -n 's/^loc=//p' | head -1 | tr -d '\r'; }
blocked_cc() { case "$1" in HK|MO|RU|BY|IR|KP|SY|CU) return 0;; *) return 1;; esac; }
fail_st() { if [ "$1" = "6" ]; then echo noipv6; else echo bad; fi; }

probe_tiktok() {
    has_aaaa "$1" www.tiktok.com || { echo "noipv6|--|--"; return; }
    local r reg rc=0 first
    # 地区值不止两字母国家码（UUU-HK 实测 "ALISG"），取页面最后一个
    # "region":"..." 的完整值，与 xykt 贪婪提取同口径
    tt_region() { printf '%s' "$1" | tr '\n' ' ' \
        | sed -n 's/.*"region":"\([A-Za-z0-9_-]*\)".*/\1/p'; }
    r=$(curl -"$1" -sL --max-time 10 -A "$UA" 'https://www.tiktok.com/' 2>/dev/null) || rc=$?
    if [ "$1" = "6" ] && [ "$rc" -eq 6 ]; then echo "noipv6|--|--"; return; fi
    first="$r"
    case "$r" in *"Please wait..."*)
        r=$(curl -"$1" -sL --max-time 10 -A "$UA" 'https://www.tiktok.com/explore' 2>/dev/null) ;;
    esac
    reg=$(tt_region "$r")
    if [ -n "$reg" ]; then echo "yes|$reg|$(dns_type "$1" tiktok.com)"; return; fi
    # 二次 gzip 请求能取到地区 = 机房 IP 档；首抓 Please wait 时改抓 /explore
    local tt_url='https://www.tiktok.com'
    case "$first" in *"Please wait..."*) tt_url='https://www.tiktok.com/explore' ;; esac
    r=$(curl -"$1" -sL --max-time 10 -A "$UA" \
        -H 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.9' \
        -H 'Accept-Encoding: gzip' -H 'Accept-Language: en' \
        "$tt_url" 2>/dev/null | gunzip 2>/dev/null)
    reg=$(tt_region "$r")
    if [ -n "$reg" ]; then echo "idc|$reg|$(dns_type "$1" tiktok.com)";
    else echo "$(fail_st "$1")|--|--"; fi
}
probe_disney() {
    has_aaaa "$1" disney.api.edge.bamgrid.com || { echo "noipv6|--|--"; return; }
    # devices→token 真播放校验：forbidden-location/403=屏蔽；再 graphql 取地区与支持状态
    local auth='ZGlzbmV5JmJyb3dzZXImMS4wLjA.Cu56AgSfBTDag5NiRA81oLHkDZfu5L3CKadnefEAY84'
    local dev assertion tok refresh gql reg sup eff
    dev=$(curl -"$1" -s --max-time 10 -A "$UA" -X POST 'https://disney.api.edge.bamgrid.com/devices' \
        -H "authorization: Bearer $auth" -H 'content-type: application/json; charset=UTF-8' \
        -d '{"deviceFamily":"browser","applicationRuntime":"chrome","deviceProfile":"windows","attributes":{}}' 2>/dev/null)
    assertion=$(printf '%s' "$dev" | grep -oE '"assertion":"[^"]+"' | head -1 | cut -d'"' -f4)
    if [ -z "$assertion" ]; then echo "$(fail_st "$1")|--|--"; return; fi
    tok=$(curl -"$1" -s --max-time 10 -A "$UA" -X POST 'https://disney.api.edge.bamgrid.com/token' \
        -H "authorization: Bearer $auth" -H 'content-type: application/x-www-form-urlencoded' \
        -d "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Atoken-exchange&latitude=0&longitude=0&platform=browser&subject_token=$assertion&subject_token_type=urn%3Abamtech%3Aparams%3Aoauth%3Atoken-type%3Adevice" 2>/dev/null)
    case "$tok" in
        *forbidden-location*|*'403 ERROR'*) echo "blocked|--|--"; return ;;
    esac
    refresh=$(printf '%s' "$tok" | grep -oE '"refresh_token":"[^"]+"' | head -1 | cut -d'"' -f4)
    if [ -z "$refresh" ]; then echo "bad|--|--"; return; fi
    gql=$(curl -"$1" -sL --max-time 10 -A "$UA" -X POST 'https://disney.api.edge.bamgrid.com/graph/v1/device/graphql' \
        -H "authorization: $auth" \
        -d "{\"query\":\"mutation refreshToken(\$input: RefreshTokenInput!) { refreshToken(refreshToken: \$input) { activeSession { sessionId } } }\",\"variables\":{\"input\":{\"refreshToken\":\"$refresh\"}}}" 2>/dev/null)
    reg=$(printf '%s' "$gql" | grep -oE '"countryCode":"[A-Z][A-Z]"' | head -1 | cut -d'"' -f4)
    sup=$(printf '%s' "$gql" | grep -oE '"inSupportedLocation":(true|false)' | head -1 | cut -d: -f2)
    eff=$(curl -"$1" -sL -o /dev/null --max-time 10 -A "$UA" -w '%{url_effective}' 'https://disneyplus.com' 2>/dev/null)
    if [ "$reg" = "JP" ]; then echo "yes|JP|$(dns_type "$1" disneyplus.com)";
    elif [ -n "$reg" ] && [ "$sup" = "false" ]; then
        case "$eff" in *unavailable*) echo "blocked|--|--" ;;
            *) echo "pending|$reg|$(dns_type "$1" disneyplus.com)" ;; esac
    elif [ -n "$reg" ] && [ "$sup" = "true" ]; then echo "yes|$reg|$(dns_type "$1" disneyplus.com)";
    elif [ -z "$reg" ]; then echo "blocked|--|--";
    else echo "bad|--|--"; fi
}
probe_netflix() {
    has_aaaa "$1" www.netflix.com || { echo "noipv6|--|--"; return; }
    local r1 r2 reg
    r1=$(curl -"$1" -fsL --max-time 10 --tlsv1.3 -A "$UA" 'https://www.netflix.com/title/81280792' 2>/dev/null)
    r2=$(curl -"$1" -fsL --max-time 10 --tlsv1.3 -A "$UA" 'https://www.netflix.com/title/70143836' 2>/dev/null)
    if [ -z "$r1" ] || [ -z "$r2" ]; then echo "$(fail_st "$1")|--|--"; return; fi
    reg=$(printf '%s' "$r1" | sed -n 's/.*"id":"\([^"]*\)".*"countryName":"[^"]*".*/\1/p' | head -1)
    [ -n "$reg" ] && reg=$(printf '%s' "$r2" | sed -n 's/.*"id":"\([^"]*\)".*"countryName":"[^"]*".*/\1/p' | head -1)
    case "$r1" in *'Oh no!'*) r1=1;; *) r1=0;; esac
    case "$r2" in *'Oh no!'*) r2=1;; *) r2=0;; esac
    if [ "$r1" -eq 1 ] && [ "$r2" -eq 1 ]; then echo "org|${reg:---}|$(dns_type "$1" www.netflix.com)";
    elif [ "$r1" -eq 0 ] || [ "$r2" -eq 0 ]; then echo "yes|${reg:---}|$(dns_type "$1" www.netflix.com)";
    else echo "blocked|--|--"; fi
}
probe_youtube() {
    has_aaaa "$1" www.youtube.com || { echo "noipv6|--|--"; return; }
    local r reg
    r=$(curl -"$1" -sSL --max-time 10 -H 'Accept-Language: en' -b "$COOKIE" \
        'https://www.youtube.com/premium' 2>/dev/null)
    if [ -z "$r" ]; then echo "$(fail_st "$1")|--|--"; return; fi
    case "$r" in *www.google.cn*) echo "cn|CN|--"; return ;; esac
    reg=$(printf '%s' "$r" | sed -n 's/.*"contentRegion":"\([^"]*\)".*/\1/p' | head -1)
    case "$r" in *'Premium is not available in your country'*) echo "noprem|--|--"; return ;; esac
    case "$r" in *ad-free*)
        echo "yes|${reg:---}|$(dns_type "$1" www.youtube.com)"; return ;; esac
    echo "bad|--|--"
}
probe_amazon() {
    has_aaaa "$1" www.primevideo.com || { echo "noipv6|--|--"; return; }
    local r reg
    r=$(curl -"$1" -sL --max-time 10 -A "$UA" 'https://www.primevideo.com' 2>/dev/null)
    if [ -z "$r" ]; then echo "$(fail_st "$1")|--|--"; return; fi
    # currentTerritory 后空格数不定（xykt 用 \s*），放宽匹配；取不到重试一次
    reg=$(printf '%s' "$r" | grep -oE '"currentTerritory":[[:space:]]*"[A-Z][A-Z]"' | head -1 | grep -oE '[A-Z][A-Z]"$' | cut -c1-2)
    if [ -z "$reg" ]; then
        r=$(curl -"$1" -sL --max-time 10 -A "$UA" 'https://www.primevideo.com' 2>/dev/null)
        reg=$(printf '%s' "$r" | grep -oE '"currentTerritory":[[:space:]]*"[A-Z][A-Z]"' | head -1 | grep -oE '[A-Z][A-Z]"$' | cut -c1-2)
    fi
    if [ -n "$reg" ]; then echo "yes|$reg|$(dns_type "$1" www.primevideo.com)";
    else echo "blocked|--|--"; fi
}
probe_hbo() {
    has_aaaa "$1" www.max.com || { echo "noipv6|--|--"; return; }
    local r code reg
    r=$(curl -"$1" -sLi --max-time 10 -A "$UA" -w '\n%{http_code}' 'https://www.max.com/' 2>/dev/null)
    code=$(code_of "$r")
    if [ -z "$code" ] || [ "$code" = "000" ]; then echo "$(fail_st "$1")|--|--"; return; fi
    reg=$(printf '%s' "$r" | grep -oE 'countryCode=[A-Z][A-Z]' | head -1 | cut -d= -f2)
    case "$r" in *geo-availability*) echo "blocked|--|--"; return ;; esac
    if [ "$code" = "403" ] || [ "$code" = "451" ]; then echo "blocked|--|--";
    elif [ -n "$reg" ] && [ "$code" = "200" ]; then echo "yes|$reg|$(dns_type "$1" www.max.com)";
    else echo "blocked|--|--"; fi
}
probe_iqiyi() {
    has_aaaa "$1" www.iq.com || { echo "noipv6|--|--"; return; }
    local hdrs reg
    hdrs=$(curl -"$1" -sSL -D - -o /dev/null --max-time 8 -A "$UA" 'https://www.iq.com/' 2>/dev/null)
    reg=$(printf '%s' "$hdrs" | grep -oE 'mod=[a-z]+' | head -1 | cut -d= -f2 | tr 'a-z' 'A-Z')
    [ "$reg" = "NTW" ] && reg="TW"
    if [ -n "$reg" ]; then echo "yes|$reg|$(dns_type "$1" www.iq.com)";
    else echo "$(fail_st "$1")|--|--"; fi
}
probe_chatgpt() {
    if [ "$1" = "6" ] && ! has_aaaa 6 ios.chat.openai.com && ! has_aaaa 6 api.openai.com; then
        echo "noipv6|--|--"; return
    fi
    local a b cc web=0 app=0 code
    a=$(curl -"$1" -s --max-time 10 -A "$UA" 'https://api.openai.com/compliance/cookie_requirements' 2>/dev/null)
    b=$(curl -"$1" -s --max-time 10 -A "$UA" 'https://ios.chat.openai.com/' 2>/dev/null)
    case "$a" in *unsupported_country*) app=1 ;; esac
    if [ "$app" -eq 1 ]; then
        code=$(curl -"$1" -s -o /dev/null --max-time 10 -A "$UA" -w '%{http_code}' 'https://chatgpt.com/favicon.ico' 2>/dev/null)
        [ "$code" != "403" ] && app=0
    fi
    case "$b" in *VPN*) web=1 ;; esac
    cc=$(trace_loc "$1" chat.openai.com)
    if [ "$web" -eq 0 ] && [ "$app" -eq 0 ] && [ -n "$a" ] && [ -n "$b" ]; then
        echo "yes|${cc:---}|$(dns_type "$1" chat.openai.com)"
    elif [ "$web" -eq 1 ] && [ "$app" -eq 1 ]; then echo "blocked|--|--"
    elif [ "$app" -eq 0 ] && [ "$web" -eq 1 ] && [ -n "$a" ]; then
        echo "web|${cc:---}|$(dns_type "$1" chat.openai.com)"
    elif [ "$app" -eq 1 ] && [ "$web" -eq 0 ]; then
        echo "app|${cc:---}|$(dns_type "$1" chat.openai.com)"
    elif [ -z "$a" ] && [ "$web" -eq 1 ]; then echo "blocked|--|--"
    elif [ "$1" = "6" ] && [ "$web" -eq 0 ] && [ -n "$b" ]; then
        echo "yes|${cc:---}|$(dns_type "$1" chat.openai.com)"
    else echo "bad|--|--"; fi
}
probe_claude() {
    if [ "$1" = "6" ] && ! has_aaaa 6 api.anthropic.com && ! has_aaaa 6 claude.ai; then
        echo "noipv6|--|--"; return
    fi
    local r code eff cc
    r=$(http_get "$1" 'https://api.anthropic.com/v1/messages')
    code=$(code_of "$r")
    eff=$(curl -"$1" -sL -o /dev/null --max-time 8 -A "$UA" -w '%{url_effective}' 'https://claude.ai/' 2>/dev/null)
    cc=$(trace_loc "$1" claude.ai)
    if { [ -z "$code" ] || [ "$code" = "000" ]; } && [ -z "$cc" ]; then echo "bad|--|--"; return; fi
    case "$eff" in *app-unavailable-in-region*)
        if [ "$cc" = "CN" ]; then echo "cn|CN|--"; else echo "blocked|${cc:---}|--"; fi; return ;;
    esac
    case "$(body_of "$r")" in *forbidden*)
        if [ "$code" = "403" ]; then
            if [ "$cc" = "CN" ]; then echo "cn|CN|--"; else echo "blocked|${cc:---}|--"; fi; return
        fi ;;
    esac
    if [ "$cc" = "CN" ]; then echo "cn|CN|--";
    elif blocked_cc "$cc"; then echo "blocked|$cc|--";
    else case "$code" in
        405|401|400) echo "yes|${cc:---}|$(dns_type "$1" claude.ai)" ;;
        403) echo "blocked|${cc:---}|--" ;;
        *) echo "bad|${cc:---}|--" ;;
    esac; fi
}
probe_gemini() {
    has_aaaa "$1" gemini.google.com || { echo "noipv6|--|--"; return; }
    local raw app code eff a3 reg="" loc=""
    raw=$(curl -"$1" -s --max-time 10 -A "$UA" -H 'Accept-Language: en-US,en;q=0.9' \
        -b 'CONSENT=YES+cb.20220301-11-p0.en+FX+700' \
        --data-urlencode 'f.req=[[["K4WWud","[[0],[\"en-US\"]]",null,"generic"]]]' \
        'https://gemini.google.com/_/BardChatUi/data/batchexecute?rpcids=K4WWud&hl=en' 2>/dev/null)
    app=$(curl -"$1" -sSL --max-time 10 -A "$UA" -H 'Accept-Language: en-US,en;q=0.9' \
        -b 'CONSENT=YES+cb.20220301-11-p0.en+FX+700' \
        -w '\n%{http_code}|%{url_effective}' 'https://gemini.google.com/app?hl=en' 2>/dev/null)
    code=$(printf '%s' "$app" | tail -1 | cut -d'|' -f1)
    eff=$(printf '%s' "$app" | tail -1 | cut -d'|' -f2)
    loc=$(printf '%s' "$raw" | sed -n 's/.*\[\[\\"\([^\\"]*\)\\",\\"SWML_DESCRIPTION.*/\1/p' | head -1)
    a3=$(printf '%s' "$app" | grep -oE ',2,1,200,"[A-Z]{3}"' | head -1 | cut -d'"' -f2)
    case "$a3" in USA) reg=US;; HKG) reg=HK;; CHN) reg=CN;; JPN) reg=JP;; SGP) reg=SG;;
        GBR) reg=GB;; DEU) reg=DE;; TWN) reg=TW;; KOR) reg=KR;; CAN) reg=CA;; AUS) reg=AU;;
        MYS) reg=MY;; IND) reg=IN;; BRA) reg=BR;; FRA) reg=FR;; NLD) reg=NL;; esac
    if [ -z "$reg" ]; then
        case "$loc" in *"United States"*) reg=US;; *"Hong Kong"*) reg=HK;; China) reg=CN;;
            Japan) reg=JP;; Singapore) reg=SG;; *"United Kingdom"*) reg=GB;; Germany) reg=DE;;
            Taiwan) reg=TW;; *"South Korea"*|Korea) reg=KR;; Canada) reg=CA;; Australia) reg=AU;; esac
    fi
    if [ -z "$loc" ] && [ -z "$reg" ] && { [ -z "$code" ] || [ "$code" = "000" ]; }; then
        echo "bad|--|--"; return
    fi
    case "$eff" in *google.cn*) echo "cn|CN|--"; return ;; esac
    if [ "$reg" = "CN" ]; then echo "cn|CN|--"; return; fi
    case "$eff" in *google.com/sorry*) echo "captcha|${reg:---}|--"; return ;; esac
    case "$raw" in *google.com/sorry*) echo "captcha|${reg:---}|--"; return ;; esac
    if [ "$code" = "429" ]; then echo "captcha|${reg:---}|--"; return; fi
    case "$eff" in */faq*|*unavailable*|*support.google.com*)
        echo "blocked|${reg:---}|--"; return ;; esac
    if [ "$code" = "403" ] || [ "$code" = "451" ]; then echo "blocked|${reg:---}|--"; return; fi
    if blocked_cc "$reg"; then echo "blocked|$reg|--";
    elif [ -n "$loc" ] || [ -n "$reg" ] || [ "$code" = "200" ]; then
        echo "yes|${reg:---}|$(dns_type "$1" gemini.google.com)"
    else echo "bad|${reg:---}|--"; fi
}
probe_metaai() { # stack meta_region(IG)
    has_aaaa "$1" www.meta.ai || { echo "noipv6|--|--"; return; }
    local r code allowed cc="$2" tos
    r=$(curl -"$1" -sSL --max-time 10 -A 'Twitterbot/1.0' \
        -H 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' \
        -H 'Accept-Language: en-US,en;q=0.9' -w '\n%{http_code}' 'https://www.meta.ai/' 2>/dev/null)
    code=$(code_of "$r")
    allowed=$(body_of "$r" | grep -oE '\\?"isAllowed\\?":(true|false)' | head -1 | grep -oE '(true|false)')
    if [ -z "$cc" ]; then
        tos=$(body_of "$r" | sed -n 's/.*\\"isAllowed\\":[^,]*,\\"blockReason\\":[^,]*,\\"tosRegion\\":\\"\([A-Z][A-Z]\)\\".*/\1/p' | head -1)
        [ "$tos" = "UK" ] && tos="GB"
        [ "$tos" != "EU" ] && cc="$tos"
    fi
    if [ "$cc" = "CN" ]; then echo "cn|CN|--"; return; fi
    if [ -z "$code" ] || [ "$code" = "000" ]; then echo "bad|${cc:---}|--"; return; fi
    if blocked_cc "$cc"; then echo "blocked|$cc|--"; return; fi
    case "$(body_of "$r")" in *AbraGeoBlockedErrorRoot*) echo "blocked|${cc:---}|--"; return ;; esac
    case "$(body_of "$r" | tr 'A-Z' 'a-z')" in *"not yet available in your country"*)
        echo "blocked|${cc:---}|--"; return ;; esac
    if [ "$allowed" = "false" ]; then echo "blocked|${cc:---}|--";
    elif [ "$allowed" = "true" ]; then echo "yes|${cc:---}|$(dns_type "$1" www.meta.ai)";
    elif [ "$code" = "200" ]; then
        case "$(body_of "$r")" in *KadabraRootContainer*|*AbraRoot*)
            echo "yes|${cc:---}|$(dns_type "$1" www.meta.ai)"; return ;; esac
        echo "bad|${cc:---}|--"
    elif [ "$code" = "403" ] || [ "$code" = "451" ]; then echo "blocked|${cc:---}|--";
    elif [ "$code" = "429" ]; then echo "limited|${cc:---}|--";
    else echo "bad|${cc:---}|--"; fi
}
probe_grok() {
    has_aaaa "$1" api.x.ai || { echo "noipv6|--|--"; return; }
    local code cc
    code=$(curl -"$1" -s -o /dev/null --max-time 8 -A "$UA" -w '%{http_code}' 'https://api.x.ai/v1/models' 2>/dev/null)
    cc=$(trace_loc "$1" grok.com)
    if [ -z "$code" ] || [ "$code" = "000" ]; then echo "bad|--|--"; return; fi
    if [ "$cc" = "CN" ]; then echo "cn|CN|--";
    else case "$cc" in RU|BY|IR|KP|SY|CU) echo "blocked|$cc|--"; return ;; esac
        case "$code" in
            401|200|400) echo "yes|${cc:---}|$(dns_type "$1" grok.com)" ;;
            403) echo "blocked|${cc:---}|--" ;;
            *) echo "limited|${cc:---}|$(dns_type "$1" grok.com)" ;;
        esac
    fi
}
probe_reddit() {
    local extra="" dip
    if [ "$1" = "6" ]; then
        dip=$(doh_ips 6 reddit.com | head -1)
        [ -z "$dip" ] && dip=$(doh_ips 6 dualstack.reddit.map.fastly.net | head -1)
        if [ -n "$dip" ]; then extra="--resolve www.reddit.com:443:[${dip}]";
        else echo "noipv6|--|--"; return; fi
    fi
    local r code1 code2="" reg
    r=$(curl -"$1" -fsL --http2 --max-time 10 -A "$UA" -H 'Accept: */*' \
        -H 'Referer: https://www.reddit.com/' -H 'Origin: https://www.reddit.com' \
        --compressed $extra -w '\n%{http_code}' 'https://www.reddit.com/svc/shreddit/reddit-chat' 2>/dev/null)
    code1=$(code_of "$r")
    if [ "$code1" != "200" ]; then
        r=$(curl -"$1" -fsL --http2 --tlsv1.3 --tls-max 1.3 --max-time 10 -A "$UA" -H 'Accept: */*' \
            -H 'Referer: https://www.reddit.com/' -H 'Origin: https://www.reddit.com' \
            --compressed $extra -w '\n%{http_code}' 'https://www.reddit.com/svc/shreddit/reddit-chat' 2>/dev/null)
        code2=$(code_of "$r")
    fi
    reg=$(body_of "$r" | grep -oE 'country="[^"]+"' | head -1 | cut -d'"' -f2)
    if [ "$code1" = "200" ]; then echo "yes|${reg:---}|$(dns_type "$1" reddit.com)";
    elif [ "$code2" = "200" ]; then echo "limited|${reg:---}|$(dns_type "$1" reddit.com)";
    elif [ "$code2" = "403" ]; then echo "blocked|--|--";
    else echo "bad|--|--"; fi
}
probe_wikipedia() {
    has_aaaa "$1" zh.wikipedia.org || { echo "noipv6|--|--"; return; }
    local r code reg home
    r=$(curl -"$1" -sSL -i --max-time 10 -A "$UA" \
        -w '\n%{http_code}' 'https://zh.wikipedia.org/w/index.php?title=Wikipedia%3A%E6%B2%99%E7%9B%92&action=edit' 2>/dev/null)
    code=$(code_of "$r")
    reg=$(printf '%s' "$r" | grep -i '^set-cookie:' | grep -ioE 'GeoIP=[A-Za-z][A-Za-z]([:;]|$)' | head -1 | cut -d= -f2 | cut -c1-2 | tr 'a-z' 'A-Z')
    [ "$reg" = "XX" ] && reg=""
    if [ -z "$code" ] || [ "$code" = "000" ]; then echo "bad|${reg:---}|--"; return; fi
    if [ "$code" = "403" ] || { [ "$code" = "200" ] && printf '%s' "$r" | grep -qi 'Banned'; }; then
        home=$(curl -"$1" -sSL -i --max-time 10 -A "$UA" -o /dev/null -D - \
            -w '\n%{http_code}' 'https://zh.wikipedia.org/' 2>/dev/null)
        if [ -z "$reg" ]; then
            reg=$(printf '%s' "$home" | grep -i '^set-cookie:' | grep -ioE 'GeoIP=[A-Za-z][A-Za-z]([:;]|$)' | head -1 | cut -d= -f2 | cut -c1-2 | tr 'a-z' 'A-Z')
            [ "$reg" = "XX" ] && reg=""
        fi
        case "$(code_of "$home")" in
            403) echo "blocked|${reg:---}|--" ;;
            200) echo "readonly|${reg:---}|$(dns_type "$1" zh.wikipedia.org)" ;;
            *) echo "bad|${reg:---}|--" ;;
        esac
    elif [ "$code" = "200" ] && [ -n "$(body_of "$r")" ]; then
        echo "yes|${reg:---}|$(dns_type "$1" zh.wikipedia.org)"
    else echo "bad|${reg:---}|--"; fi
}

# 紧凑网格（照 xykt 近景密度）：每列固定宽 11，服务名/色块/地区全部居中，
# 行标签蓝色、服务商青色斜体、地区绿字；整体宽约 87，普通终端一屏内。
# 色块统一宽 9，列内左右各留 1 空格；地区 [ALISG] 宽 7 居中不撑列。
color_block() { # bg fg txt -> 宽 9 色块（块外不补，列居中另补）
    if [ -n "$SZ_COLOR" ]; then printf '\033[%s;%sm%s\033[0m' "$1" "$2" "$3";
    else printf '%s' "$3"; fi
}
status_cell() {
    case "$1" in
        yes)     color_block 42  37 '  解锁   ' ;;
        limited) color_block 43  30 '  受约束 ' ;;
        pending) color_block 43  30 '  待支持 ' ;;
        readonly) color_block 43 30 '  只读   ' ;;
        noipv6)  color_block 43  30 ' 无IPv6  ' ;;
        blocked) color_block 41  37 '  屏蔽   ' ;;
        org)     color_block 43  30 '  仅自制 ' ;;
        no)      color_block 41  37 '  屏蔽   ' ;;
        web)     color_block 43  30 '  仅网页 ' ;;
        app)     color_block 43  30 '  仅APP  ' ;;
        idc)     color_block 43  30 '  机房   ' ;;
        captcha) color_block 43  30 '  需验证 ' ;;
        noprem)  color_block 41  37 '  禁会员 ' ;;
        cn)      color_block 41  37 '  中国   ' ;;
        *)       color_block 41  37 '  失败   ' ;;
    esac
}
region_cell() { # 绿字 [US]/[ALISG] 居中宽 9（超宽截断保对齐）
    local r="$1" t n l rr
    if [ "$r" = "--" ] || [ -z "$r" ]; then t='--'; else t="[$r]"; fi
    [ "${#t}" -gt 9 ] && t=$(printf '%s' "$t" | cut -c1-9)
    n=${#t}; l=$(( (9 - n) / 2 )); rr=$(( 9 - n - l ))
    if [ "$t" != "--" ] && [ -n "$SZ_COLOR" ]; then
        printf '%*s\033[32m%s\033[0m%*s' "$l" '' "$t" "$rr" ''
    else printf '%*s%s%*s' "$l" '' "$t" "$rr" ''; fi
}
type_cell() {
    case "$1" in
        原生) color_block 42 37 '  原生   ' ;;
        DNS) color_block 43 30 '   DNS   ' ;;
        *) printf '    --   ' ;;
    esac
}
center10() { # ASCII 居中到列宽 11
    local t="$1" n=${#1} l r
    l=$(( (11 - n) / 2 )); r=$(( 11 - n - l ))
    printf '%*s%s%*s' "$l" '' "$t" "$r" ''
}

print_grid_row() { # entries: Name|status|region|type ...
    local names stats regs types e name st reg ty
    local LB='' LE=''
    if [ -n "$SZ_COLOR" ]; then LB=$(printf '\033[34m'); LE=$(printf '\033[0m'); fi
    names="  ${LB}服务商：${LE}"; stats="  ${LB}状态：  ${LE}"
    regs="  ${LB}地区：  ${LE}"; types="  ${LB}方式：  ${LE}"
    for e in "$@"; do
        name=$(printf '%s' "$e" | cut -d'|' -f1)
        st=$(printf '%s' "$e" | cut -d'|' -f2)
        reg=$(printf '%s' "$e" | cut -d'|' -f3)
        ty=$(printf '%s' "$e" | cut -d'|' -f4)
        if [ -n "$SZ_COLOR" ]; then
            names="$names\033[36;3m$(center10 "$name")\033[0m"
        else
            names="$names$(center10 "$name")"
        fi
        stats="$stats $(status_cell "$st") "
        regs="$regs $(region_cell "$reg") "
        types="$types $(type_cell "$ty") "
    done
    printf '%b\n%b\n%b\n%b\n' "$names" "$stats" "$regs" "$types"
}

print_unlock_grid() { # stack google_region meta_region
    local stack="$1" greg="$2" mreg="$3" tmpd
    tmpd=$(mktemp -d) || return
    printf '  ── 流媒体及 AI 服务解锁检测（并行探活，约 10 秒）──\n'
    probe_tiktok  "$stack" > "$tmpd/tiktok"  &
    probe_disney  "$stack" > "$tmpd/disney"  &
    probe_netflix "$stack" > "$tmpd/netflix" &
    probe_amazon  "$stack" > "$tmpd/amazon"  &
    probe_hbo     "$stack" > "$tmpd/hbo"     &
    probe_iqiyi   "$stack" > "$tmpd/iqiyi"   &
    probe_chatgpt "$stack" > "$tmpd/chatgpt" &
    probe_claude  "$stack" > "$tmpd/claude"  &
    probe_gemini  "$stack" > "$tmpd/gemini"  &
    probe_metaai  "$stack" "$mreg" > "$tmpd/metaai" &
    probe_grok    "$stack" > "$tmpd/grok"    &
    probe_reddit  "$stack" > "$tmpd/reddit"  &
    probe_wikipedia "$stack" > "$tmpd/wiki"  &
    probe_youtube "$stack" > "$tmpd/youtube" &
    wait
    print_grid_row \
        "TikTok|$(cat "$tmpd/tiktok")" \
        "Disney+|$(cat "$tmpd/disney")" \
        "Netflix|$(cat "$tmpd/netflix")" \
        "Youtube|$(cat "$tmpd/youtube")" \
        "AmazonPV|$(cat "$tmpd/amazon")" \
        "HBOMax|$(cat "$tmpd/hbo")" \
        "iQiyi|$(cat "$tmpd/iqiyi")"
    print_grid_row \
        "ChatGPT|$(cat "$tmpd/chatgpt")" \
        "Claude|$(cat "$tmpd/claude")" \
        "Gemini|$(cat "$tmpd/gemini")" \
        "MetaAI|$(cat "$tmpd/metaai")" \
        "Grok|$(cat "$tmpd/grok")" \
        "Reddit|$(cat "$tmpd/reddit")" \
        "Wikipedia|$(cat "$tmpd/wiki")"
    rm -rf "$tmpd"
}

check_stack() {
    local stack="$1" label="$2" ip="$3"
    local C_G="" C_Y="" C_R="" C_N=""
    if [ -n "$SZ_COLOR" ]; then C_G=$'[32m'; C_Y=$'[33m'; C_R=$'[31m'; C_N=$'[0m'; fi
    echo
    printf '    [%s]     %s
' "$label" "$(mask_ip "$ip")"

    # ---------- Google（YouTube + Play 双信号）----------
    local body region play pcode expected
    body=$(fetch_yt "$stack")
    region=$(classify "$body")
    play=$(play_country "$stack")
    pcode=""; [ -n "$play" ] && pcode=$(play_code "$play")
    expected="${region:-$pcode}"
    # 一致性：取到的信号里与基准地区一致的个数 / 取到总数
    local g_ok=0 g_total=0
    if [ -n "$region" ]; then g_total=$((g_total+1)); [ "$region" = "$expected" ] && g_ok=$((g_ok+1)); fi
    if [ -n "$pcode" ]; then g_total=$((g_total+1)); [ "$pcode" = "$expected" ] && g_ok=$((g_ok+1)); fi
    local g_verdict g_color
    if [ "$g_total" -eq 0 ]; then
        g_verdict="无法判定（YouTube/Play 均未取到）"; g_color="$C_Y"
    elif [ "$expected" = "CN" ]; then
        g_verdict="中国（CN）· ${g_ok}/${g_total} 一致"; g_color="$C_R"
    elif [ "$g_ok" -eq "$g_total" ]; then
        g_verdict="正常（${expected}）· ${g_ok}/${g_total} 一致"; g_color="$C_G"
    else
        g_verdict="地区不一致（${expected}）· ${g_ok}/${g_total} 一致"; g_color="$C_Y"
    fi
    printf '      Google   %s%s%s     [YouTube: %s / Play: %s]\n' \
        "$g_color" "$g_verdict" "$C_N" "${region:-取不到}" "${pcode:-取不到}"

    # ---------- Meta（Instagram 本地 DNS / DoH 双通道）----------
    local m_local m_direct m_ip rewritten=0
    m_local=$(meta_region "$(fetch_ig "$stack")")
    m_direct=$(meta_region "$(fetch_ig_direct "$stack")")
    m_ip=$(resolve_local "$stack" www.instagram.com)
    if [ -n "$m_ip" ] && is_private_ip "$m_ip"; then rewritten=1; fi
    if [ -n "$(resolve_local "$stack" "test$RANDOM$RANDOM.www.instagram.com")" ]; then rewritten=1; fi
    local m_region="${m_direct:-$m_local}"
    local m_ok=0 m_total=0
    if [ -n "$m_local" ]; then m_total=$((m_total+1)); [ "$m_local" = "$m_region" ] && m_ok=$((m_ok+1)); fi
    if [ -n "$m_direct" ]; then m_total=$((m_total+1)); [ "$m_direct" = "$m_region" ] && m_ok=$((m_ok+1)); fi
    local dns_note
    if [ -n "$m_local" ] && [ -n "$m_direct" ] && [ "$m_local" != "$m_direct" ]; then
        dns_note="DNS 已改写，真判定以 DoH 为准"
    elif [ "$rewritten" -eq 1 ]; then
        dns_note="本地解析疑似改写（fake-ip/通配符），未改变归属"
    else
        dns_note="DNS 未改写"
    fi
    local m_verdict m_color
    if [ "$m_total" -eq 0 ]; then
        m_verdict="无法判定（Instagram 未取到地区信号）"; m_color="$C_Y"
    elif [ "$m_region" = "CN" ] || { [ -n "$expected" ] && [ "$m_region" != "$expected" ]; }; then
        m_verdict="异常（${m_region}）· ${m_ok}/${m_total} 一致"; m_color="$C_R"
    else
        m_verdict="正常（${m_region}）· ${m_ok}/${m_total} 一致"; m_color="$C_G"
    fi
    printf '      Meta     %s%s%s     [Local DNS: %s / DoH: %s · %s]\n' \
        "$m_color" "$m_verdict" "$C_N" "${m_local:-取不到}" "${m_direct:-取不到}" "$dns_note"

    # 总判定：Google 与 Meta 都正常才干净；异常分开写谁，不合并结论
    local g_bad=0 m_bad=0
    if [ "$g_total" -eq 0 ] || [ "$expected" = "CN" ] || [ "$g_ok" -ne "$g_total" ]; then g_bad=1; fi
    if [ "$m_total" -eq 0 ] || [ "$m_region" = "CN" ] || { [ -n "$expected" ] && [ "$m_region" != "$expected" ]; }; then m_bad=1; fi
    if [ "$g_bad" -eq 0 ] && [ "$m_bad" -eq 0 ]; then
        printf '      结论     %s干净（Google 与 Meta 均正常 %s）%s\n' "$C_G" "$expected" "$C_N"
    else
        local parts=""
        if [ "$g_bad" -eq 1 ]; then parts="${parts}Google ${g_verdict}；"; else parts="${parts}Google 正常（${expected}）；"; fi
        if [ "$m_bad" -eq 1 ]; then parts="${parts}Meta ${m_verdict}"; else parts="${parts}Meta 正常（${m_region}）"; fi
        printf '      结论     %s提醒：%s%s\n' "$C_Y" "$parts" "$C_N"
    fi
    print_unlock_grid "$stack" "$expected" "$m_region"
}

echo "◆ 出口地区判定（Google · Meta · 流媒体 · AI）"

IP4=$(curl -4 -s --max-time 5 https://api4.ipify.org 2>/dev/null)
if [ -n "$IP4" ]; then
    check_stack 4 "IPv4" "$IP4"
else
    echo
    echo "    [IPv4]     无 IPv4 出口，跳过"
fi

IP6=$(curl -6 -s --max-time 5 https://api64.ipify.org 2>/dev/null)
if [ -n "$IP6" ]; then
    check_stack 6 "IPv6" "$IP6"
else
    echo
    echo "    [IPv6]     无 IPv6 出口，跳过"
fi
echo
