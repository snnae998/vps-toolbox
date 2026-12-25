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
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'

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
# 方法为公开的页面特征探活（各服务自己页面返回的地区/封锁标记），代码自写。
# 每项返回：状态码|地区|方式  状态码 yes/limited/no/blocked/cn/bad/noipv6/readonly/pending/org
# 文案对齐 xykt：v6 无路由/无 AAAA/连接失败=无IPv6(橙)，明确 403 屏蔽机房=屏蔽(红)，真超时/未知=失败(灰)

dns_type() {
    # 本地解析到私网/fake-ip，或随机子域本地有、DoH 无 = DNS 改写；否则原生
    local stack="$1" host="$2" lip rnd
    lip=$(resolve_local "$stack" "$host")
    if [ -n "$lip" ] && is_private_ip "$lip"; then echo "DNS改写"; return; fi
    rnd="sz$RANDOM$RANDOM.$host"
    if [ -n "$(resolve_local "$stack" "$rnd")" ] && [ -z "$(doh_ips "$stack" "$rnd")" ]; then
        echo "DNS改写"; return
    fi
    echo "原生"
}

http_get() { # stack url [extra curl args...] 输出 body 末行状态码
    local stack="$1" url="$2"; shift 2
    curl -"$stack" -sL --max-time 10 -A "$UA" -H 'accept-language: en-US,en;q=0.9' \
        "$@" -w '\n%{http_code}' "$url" 2>/dev/null
}
body_of() { printf '%s' "$1" | sed '$d'; }
code_of() { printf '%s' "$1" | tail -n 1 | tr -d '\r'; }
trace_loc() { # stack host -> Cloudflare trace 的 loc
    curl -"$1" -s --max-time 8 -A "$UA" "https://$2/cdn-cgi/trace" 2>/dev/null \
        | sed -n 's/^loc=//p' | head -1 | tr -d '\r'
}
blocked_cc() { case "$1" in HK|MO|RU|BY|IR|KP|SY|CU) return 0;; *) return 1;; esac; }
# 连接类失败的状态：v6 栈一律先判无IPv6（无 AAAA/无路由/连不上），v4 才是失败
fail_st() { if [ "$1" = "6" ]; then echo noipv6; else echo bad; fi; }

probe_tiktok() {
    local r reg; r=$(http_get "$1" 'https://www.tiktok.com/')
    reg=$(body_of "$r" | grep -o '"region":"[A-Z][A-Z]"' | head -1 | cut -d'"' -f4)
    if [ -n "$reg" ]; then echo "yes|$reg|$(dns_type "$1" www.tiktok.com)";
    elif [ "$(code_of "$r")" = "403" ]; then echo "blocked|--|--";
    elif [ "$(code_of "$r")" = "000" ] || [ -z "$(code_of "$r")" ]; then echo "$(fail_st "$1")|--|--";
    else echo "no|--|--"; fi
}
probe_disney() {
    # 地区取响应头 physical-location（边缘按出口 IP 判定），meta locale 兜底
    local r code eff reg
    r=$(curl -"$1" -sL -i --max-time 10 -A "$UA" -H 'accept-language: en-US,en;q=0.9' \
        -w '\n%{http_code}|%{url_effective}' 'https://www.disneyplus.com/' 2>/dev/null)
    code=$(printf '%s' "$r" | tail -n 1 | cut -d'|' -f1)
    eff=$(printf '%s' "$r" | tail -n 1 | cut -d'|' -f2)
    reg=$(printf '%s' "$r" | grep -ioE '^physical-location: ?[A-Z][A-Z]' | head -1 | grep -oE '[A-Z][A-Z]$')
    [ -z "$reg" ] && reg=$(printf '%s' "$r" | grep -oE 'name="locale" content="[a-z]{2}-[a-z][a-z]"' | head -1 | grep -oE '[a-z][a-z]"$' | tr -d '"' | tr 'a-z' 'A-Z')
    case "$eff" in
        *unavailable*) echo "blocked|--|--"; return ;;
        *preview*) echo "pending|${reg:---}|$(dns_type "$1" www.disneyplus.com)"; return ;;
    esac
    if [ "$code" = "403" ]; then echo "blocked|--|--";
    elif [ "$code" = "200" ]; then echo "yes|${reg:---}|$(dns_type "$1" www.disneyplus.com)";
    elif [ "$code" = "000" ] || [ -z "$code" ]; then echo "$(fail_st "$1")|--|--";
    else echo "no|${reg:---}|--"; fi
}
probe_netflix() {
    local r1 r2 reg o1 o2
    r1=$(http_get "$1" 'https://www.netflix.com/title/81280792')
    r2=$(http_get "$1" 'https://www.netflix.com/title/70143836')
    reg=$(body_of "$r1" | sed -n 's/.*"id":"\([A-Z][A-Z]\)","countryName".*/\1/p' | head -1)
    [ -z "$reg" ] && reg=$(body_of "$r2" | sed -n 's/.*"id":"\([A-Z][A-Z]\)","countryName".*/\1/p' | head -1)
    o1=$(body_of "$r1" | grep -c 'Oh no!'); o2=$(body_of "$r2" | grep -c 'Oh no!')
    if [ -z "$(body_of "$r1")" ] && [ -z "$(body_of "$r2")" ]; then echo "$(fail_st "$1")|--|--";
    elif [ "$(code_of "$r1")" = "403" ] && [ "$(code_of "$r2")" = "403" ]; then echo "blocked|--|--";
    elif [ "$o1" -gt 0 ] && [ "$o2" -gt 0 ]; then echo "org|${reg:---}|$(dns_type "$1" www.netflix.com)";
    elif [ "$o1" -eq 0 ] || [ "$o2" -eq 0 ]; then echo "yes|${reg:---}|$(dns_type "$1" www.netflix.com)";
    else echo "no|${reg:---}|--"; fi
}
probe_amazon() {
    local r reg; r=$(http_get "$1" 'https://www.primevideo.com/')
    reg=$(body_of "$r" | grep -oE '"currentTerritory": ?"[A-Z][A-Z]"' | head -1 | grep -oE '[A-Z][A-Z]"$' | tr -d '"')
    [ -z "$reg" ] && reg=$(body_of "$r" | grep -oE 'lang="[a-z]{2}-[a-z][a-z]"' | head -1 | grep -oE '[a-z][a-z]"$' | tr -d '"' | tr 'a-z' 'A-Z')
    if [ -n "$reg" ]; then echo "yes|$reg|$(dns_type "$1" www.primevideo.com)";
    elif [ "$(code_of "$r")" = "403" ]; then echo "blocked|--|--";
    elif [ -z "$(body_of "$r")" ]; then echo "$(fail_st "$1")|--|--"; else echo "no|--|--"; fi
}
probe_hbo() {
    # 地区在响应头 Set-Cookie 的 countryCode= 里，必须带 -i 把头一起拿
    local r reg code
    r=$(curl -"$1" -sL -i --max-time 10 -A "$UA" -H 'accept-language: en-US,en;q=0.9' \
        -w '\n%{http_code}' 'https://www.max.com/' 2>/dev/null)
    code=$(code_of "$r")
    reg=$(printf '%s' "$r" | grep -oE 'countryCode=[A-Z][A-Z]' | head -1 | cut -d= -f2)
    [ -z "$reg" ] && reg=$(printf '%s' "$r" | grep -oE '"country":"[a-z][a-z]"' | head -1 | cut -d'"' -f4 | tr 'a-z' 'A-Z')
    case "$r" in *geo-availability*) echo "blocked|--|--"; return;; esac
    if [ "$code" = "200" ]; then echo "yes|${reg:---}|$(dns_type "$1" www.max.com)";
    elif [ "$code" = "403" ] || [ "$code" = "451" ]; then echo "blocked|--|--";
    elif [ "$code" = "000" ] || [ -z "$code" ]; then echo "$(fail_st "$1")|--|--";
    else echo "no|${reg:---}|--"; fi
}
probe_iqiyi() {
    local hdrs reg
    hdrs=$(curl -"$1" -sSL -D - -o /dev/null --max-time 10 -A "$UA" 'https://www.iq.com/' 2>/dev/null)
    reg=$(printf '%s' "$hdrs" | grep -oE 'mod=[a-z]+' | head -1 | cut -d= -f2 | tr 'a-z' 'A-Z')
    [ "$reg" = "NTW" ] && reg="TW"
    if [ -n "$reg" ]; then echo "yes|$reg|$(dns_type "$1" www.iq.com)"; else echo "$(fail_st "$1")|--|--"; fi
}
probe_chatgpt() {
    local a b cc web=0 app=0
    a=$(curl -"$1" -s --max-time 10 -A "$UA" 'https://api.openai.com/compliance/cookie_requirements' 2>/dev/null)
    b=$(curl -"$1" -s --max-time 10 -A "$UA" 'https://ios.chat.openai.com/' 2>/dev/null)
    cc=$(trace_loc "$1" chatgpt.com)
    case "$a" in *unsupported_country*) app=1;; esac
    case "$b" in *VPN*|*unsupported*) web=1;; esac
    if [ -z "$a" ] && [ -z "$b" ]; then echo "$(fail_st "$1")|${cc:---}|--";
    elif [ "$cc" = "CN" ]; then echo "cn|CN|--";
    elif [ "$app" -eq 1 ] && [ "$web" -eq 1 ]; then echo "no|${cc:---}|--";
    elif [ "$app" -eq 1 ] || [ "$web" -eq 1 ]; then echo "limited|${cc:---}|$(dns_type "$1" chatgpt.com)";
    else echo "yes|${cc:---}|$(dns_type "$1" chatgpt.com)"; fi
}
probe_claude() {
    local r code eff cc
    r=$(http_get "$1" 'https://api.anthropic.com/v1/messages')
    code=$(code_of "$r")
    eff=$(curl -"$1" -sL -o /dev/null --max-time 10 -A "$UA" -w '%{url_effective}' 'https://claude.ai/' 2>/dev/null)
    cc=$(trace_loc "$1" claude.ai)
    if [ "$cc" = "CN" ]; then echo "cn|CN|--";
    elif blocked_cc "$cc"; then echo "no|$cc|--";
    else case "$eff" in *app-unavailable-in-region*) echo "no|${cc:---}|--"; return;; esac
        case "$code" in
            200|400|401|405) echo "yes|${cc:---}|$(dns_type "$1" claude.ai)" ;;
            403) echo "blocked|${cc:---}|--" ;;
            429) echo "limited|${cc:---}|$(dns_type "$1" claude.ai)" ;;
            *) echo "$(fail_st "$1")|${cc:---}|--" ;;
        esac
    fi
}
probe_gemini() { # 地区 CN→中国；非 CN 但服务不可用→未解锁（不写屏蔽/中国）
    local eff code a3 reg=""
    eff=$(curl -"$1" -sL --max-time 10 -A "$UA" -H 'accept-language: en-US' \
        -b 'CONSENT=YES+cb.20220301-11-p0.en+FX+700' \
        -w '\n%{http_code}|%{url_effective}' 'https://gemini.google.com/app?hl=en' 2>/dev/null)
    code=$(printf '%s' "$eff" | tail -1 | cut -d'|' -f1)
    a3=$(printf '%s' "$eff" | grep -oE ',2,1,200,"[A-Z]{3}"' | head -1 | cut -d'"' -f2)
    case "$a3" in USA) reg=US;; HKG) reg=HK;; CHN) reg=CN;; JPN) reg=JP;; SGP) reg=SG;;
        GBR) reg=GB;; DEU) reg=DE;; TWN) reg=TW;; KOR) reg=KR;; CAN) reg=CA;; AUS) reg=AU;; esac
    case "$eff" in
        *google.cn*) echo "cn|CN|--"; return ;;
        *google.com/sorry*) echo "limited|${reg:---}|--"; return ;;
        *unavailable*|*/faq*|*support.google.com*) echo "no|${reg:---}|--"; return ;;
    esac
    if [ "$reg" = "CN" ]; then echo "cn|CN|--";
    elif blocked_cc "$reg"; then echo "no|$reg|--";
    elif [ "$code" = "200" ]; then echo "yes|${reg:---}|$(dns_type "$1" gemini.google.com)";
    elif [ "$code" = "403" ] || [ "$code" = "451" ]; then echo "no|${reg:---}|--";
    elif [ "$code" = "429" ]; then echo "limited|${reg:---}|--";
    else echo "$(fail_st "$1")|${reg:---}|--"; fi
}
probe_metaai() { # stack meta_region
    local r code allowed cc="$2"
    r=$(curl -"$1" -sL --max-time 10 -A 'Twitterbot/1.0' -H 'accept-language: en-US' \
        -w '\n%{http_code}' 'https://www.meta.ai/' 2>/dev/null)
    code=$(code_of "$r")
    allowed=$(body_of "$r" | grep -oE '"isAllowed":(true|false)' | head -1 | cut -d: -f2)
    if [ "$cc" = "CN" ]; then echo "cn|CN|--";
    elif blocked_cc "$cc"; then echo "no|$cc|--";
    elif [ "$allowed" = "false" ]; then echo "no|${cc:---}|--";
    else case "$(body_of "$r")" in *AbraGeoBlockedErrorRoot*|*"not yet available in your country"*)
            echo "no|${cc:---}|--"; return;; esac
        if [ "$allowed" = "true" ] || [ "$code" = "200" ]; then
            echo "yes|${cc:---}|$(dns_type "$1" www.meta.ai)"
        elif [ "$code" = "429" ]; then echo "limited|${cc:---}|--"
        elif [ "$code" = "403" ] || [ "$code" = "451" ]; then echo "blocked|${cc:---}|--"
        else echo "$(fail_st "$1")|${cc:---}|--"; fi
    fi
}
probe_grok() {
    local code cc
    code=$(curl -"$1" -s -o /dev/null --max-time 10 -A "$UA" -w '%{http_code}' 'https://api.x.ai/v1/models' 2>/dev/null)
    cc=$(trace_loc "$1" grok.com)
    if [ "$cc" = "CN" ]; then echo "cn|CN|--";
    elif blocked_cc "$cc"; then echo "no|$cc|--";
    else case "$code" in
        200|400|401) echo "yes|${cc:---}|$(dns_type "$1" grok.com)" ;;
        403) echo "blocked|${cc:---}|--" ;;
        429) echo "limited|${cc:---}|$(dns_type "$1" grok.com)" ;;
        *) echo "$(fail_st "$1")|${cc:---}|--" ;;
    esac; fi
}
probe_reddit() {
    # 403=屏蔽（机房 IP 被拦），429=受约束；v6 时 www 无 AAAA，钉 dualstack 的 AAAA 直连
    local r code reg extra=""
    if [ "$1" = "6" ]; then
        local dip; dip=$(doh_ips 6 dualstack.reddit.map.fastly.net | head -1)
        if [ -n "$dip" ]; then extra="--resolve www.reddit.com:443:[${dip}]";
        else echo "noipv6|--|--"; return; fi
    fi
    r=$(http_get "$1" 'https://www.reddit.com/svc/shreddit/reddit-chat' $extra)
    code=$(code_of "$r")
    reg=$(body_of "$r" | grep -oE 'country="[A-Z][A-Z]"' | head -1 | cut -d'"' -f2)
    case "$code" in
        200) echo "yes|${reg:---}|$(dns_type "$1" www.reddit.com)" ;;
        403) echo "blocked|--|--" ;;
        429) echo "limited|${reg:---}|--" ;;
        000|"") echo "$(fail_st "$1")|--|--" ;;
        *) echo "bad|--|--" ;;
    esac
}
probe_wikipedia() {
    # 地区取 Set-Cookie 的 GeoIP；编辑页被封（403/Banned）但首页能开=只读，首页也 403=屏蔽
    local r code reg home
    r=$(curl -"$1" -sL -i --max-time 10 -A "$UA" -H 'accept-language: zh-CN,zh;q=0.9' \
        -w '\n%{http_code}' 'https://zh.wikipedia.org/w/index.php?title=Wikipedia:%E6%B2%99%E7%9B%92&action=edit' 2>/dev/null)
    code=$(code_of "$r")
    reg=$(printf '%s' "$r" | grep -ioE 'GeoIP=[A-Za-z][A-Za-z]' | head -1 | cut -d= -f2 | tr 'a-z' 'A-Z')
    [ "$reg" = "XX" ] && reg=""
    if [ "$code" = "000" ] || [ -z "$code" ]; then echo "$(fail_st "$1")|${reg:---}|--"; return; fi
    if [ "$code" = "403" ] || { [ "$code" = "200" ] && printf '%s' "$r" | grep -qi 'Banned'; }; then
        home=$(curl -"$1" -sL -i --max-time 10 -A "$UA" -o /dev/null -D - -w '\n%{http_code}' 'https://zh.wikipedia.org/' 2>/dev/null)
        [ -z "$reg" ] && reg=$(printf '%s' "$home" | grep -ioE 'GeoIP=[A-Za-z][A-Za-z]' | head -1 | cut -d= -f2 | tr 'a-z' 'A-Z')
        [ "$reg" = "XX" ] && reg=""
        case "$(code_of "$home")" in
            200) echo "readonly|${reg:---}|$(dns_type "$1" zh.wikipedia.org)" ;;
            403) echo "blocked|${reg:---}|--" ;;
            *) echo "bad|${reg:---}|--" ;;
        esac
    elif [ "$code" = "200" ]; then echo "yes|${reg:---}|$(dns_type "$1" zh.wikipedia.org)";
    elif [ "$code" = "429" ]; then echo "limited|${reg:---}|--";
    else echo "bad|${reg:---}|--"; fi
}

# 色块单元格：底色只包文字+两侧各一空格（照 xykt 近景），块外空格补齐到显示宽 8 对齐列宽
# 中文按双宽计：2 字块宽 6、块外各 1 空格；3 字块宽 8、无块外空格
color_block() { # bg fg txt pad_each_side
    if [ -n "$SZ_COLOR" ]; then
        printf '%s\033[%s;%sm%s\033[0m%s' "$4" "$1" "$2" "$3" "$4"
    else
        printf '%s%s%s' "$4" "$3" "$4"
    fi
}
# 状态色块：绿底白字解锁 / 橙底黑字受约束·仅自制·待支持·只读·无IPv6 / 红底白字未解锁·屏蔽·中国 / 灰底白字失败
status_cell() {
    case "$1" in
        yes)     color_block 42  37 ' 解锁 ' ' ' ;;
        limited) color_block 43  30 ' 受约束 ' '' ;;
        pending) color_block 43  30 ' 待支持 ' '' ;;
        readonly) color_block 43 30 ' 只读 ' ' ' ;;
        noipv6)  color_block 43  30 '无IPv6' '' ;;
        blocked) color_block 41  37 ' 屏蔽 ' ' ' ;;
        org)     color_block 43  30 ' 仅自制 ' '' ;;
        no)      color_block 41  37 ' 未解锁 ' '' ;;
        cn)      color_block 41  37 ' 中国 ' ' ' ;;
        *)       color_block 100 37 ' 失败 ' ' ' ;;
    esac
}
region_cell() { # 地区保持绿字无底色
    local r="$1"
    if [ "$r" = "--" ] || [ -z "$r" ]; then printf '   --   ';
    elif [ -n "$SZ_COLOR" ]; then printf '  \033[32m[%s]\033[0m  ' "$r";
    else printf '  [%s]  ' "$r"; fi
}
type_cell() { # 方式：原生绿底白字 / DNS改写橙底黑字 / -- 无底色
    case "$1" in
        原生) color_block 42 37 ' 原生 ' ' ' ;;
        DNS改写) # 显示宽 7，底色包满、右侧补 1 空格对齐
            if [ -n "$SZ_COLOR" ]; then printf '\033[43;30mDNS改写\033[0m ';
            else printf 'DNS改写 '; fi ;;
        *) printf '   --   ' ;;
    esac
}

print_grid_row() { # entries: Name|status|region|type ...
    local names="服务商：" stats="状态：  " regs="地区：  " types="方式：  " e name rest st reg ty
    for e in "$@"; do
        name=$(printf '%s' "$e" | cut -d'|' -f1)
        st=$(printf '%s' "$e" | cut -d'|' -f2)
        reg=$(printf '%s' "$e" | cut -d'|' -f3)
        ty=$(printf '%s' "$e" | cut -d'|' -f4)
        if [ -n "$SZ_COLOR" ]; then
            names="$names$(printf '  \033[36;3m%-10s\033[0m' "$name")"
        else
            names="$names$(printf '  %-10s' "$name")"
        fi
        stats="$stats  $(status_cell "$st")  "
        regs="$regs  $(region_cell "$reg")  "
        types="$types  $(type_cell "$ty")  "
    done
    printf '      %s\n      %s\n      %s\n      %s\n' "$names" "$stats" "$regs" "$types"
}

print_unlock_grid() { # stack google_region meta_region
    local stack="$1" greg="$2" mreg="$3" tmpd
    tmpd=$(mktemp -d) || return
    echo "      流媒体及 AI 服务解锁检测（并行探活，约 10 秒）…"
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
    wait
    local yt_st yt_ty
    if [ "$greg" = "CN" ]; then yt_st="cn"; yt_ty="--";
    elif [ -n "$greg" ]; then yt_st="yes"; yt_ty=$(dns_type "$stack" www.youtube.com);
    else yt_st=$(fail_st "$stack"); yt_ty="--"; fi
    print_grid_row \
        "TikTok|$(cat "$tmpd/tiktok")" \
        "Disney+|$(cat "$tmpd/disney")" \
        "Netflix|$(cat "$tmpd/netflix")" \
        "Youtube|$yt_st|${greg:---}|$yt_ty" \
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
