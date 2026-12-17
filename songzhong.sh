#!/bin/bash
# 一键检测送中：Google 与 Meta 对本机出口 IP 的地区判定，并列输出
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

check_stack() {
    local stack="$1" label="$2" ip="$3"
    local C_G="" C_Y="" C_R="" C_N=""
    if [ -t 1 ]; then C_G=$'[32m'; C_Y=$'[33m'; C_R=$'[31m'; C_N=$'[0m'; fi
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
        g_verdict="送中（CN）· ${g_ok}/${g_total} 一致"; g_color="$C_R"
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
}

echo "◆ 出口地区判定（Google · Meta）"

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
