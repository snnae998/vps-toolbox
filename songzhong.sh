#!/bin/bash
# 一键检测送中：双信号查 Google 对本机出口 IP 的地区判定
#   信号一 YouTube（与 xykt IPQuality 同一口径）：premium 页是否跳 google.cn
#   信号二 Google Play 商店首页显示的判定国家（申诉表 9308722 修的就是它）
#   信号三 Meta（Instagram 首页 SSR 的 PolarisSiteData.country_code，
#          借鉴 meta-locate.sh；Meta 与 Google 是两套地理库，判定常不一致）
# 双通道对照（借鉴 google-locate.sh 的 DoH 直连思路）：
#   本地路走系统 DNS；直连路用 DoH 拿 Google 官方解析、钉 IP 直连。
#   两路地区不一致 = 本地 DNS 被改写（DNS 解锁 / fake-ip / 商家劫持），
#   本地路测到的是假地区，真判定以直连路为准。
# 用法：bash songzhong.sh        或        bash <(curl -sL <脚本地址>)

COOKIE='YSC=BiCUU3-5Gdk; CONSENT=YES+cb.20220301-11-p0.en+FX+700; GPS=1; VISITOR_INFO1_LIVE=4VwPMkB7W5A; PREF=tz=Asia.Shanghai; _gcl_au=1.1.1809531354.1646633279'
URL='https://www.youtube.com/premium'
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'

play_country() {
    local stack="$1"
    curl -"$stack" -sL --max-time 15 'https://play.google.com/' \
        -H 'accept-language: en-US;q=0.9' -H "user-agent: $UA" 2>/dev/null \
        | grep -o 'class="yVZQTb">[^<(]*' | head -1 | sed 's/.*>//' | sed 's/[[:space:]]*$//'
}

# Meta 判定：IG 首页 SSR 的 country_code（边缘节点按出口 IP 写入）。
# 输出地区码 / "429"（被 Meta 限流）/ 空（取不到）。
meta_country() {
    local stack="$1" out code body
    out=$(curl -"$stack" -sL --max-time 15 -w $'\n%{http_code}' \
        -H "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" \
        -H "Accept-Language: en-US,en;q=0.9" \
        -H 'sec-fetch-dest: document' -H 'sec-fetch-mode: navigate' \
        -H 'sec-fetch-site: none' -H 'upgrade-insecure-requests: 1' \
        -A 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36' \
        'https://www.instagram.com/' 2>/dev/null)
    code=$(printf '%s' "$out" | tail -1)
    if [ "$code" = "429" ]; then echo "429"; return; fi
    body=$(printf '%s' "$out" | sed '$d')
    printf '%s' "$body" | grep -o '"country_code":"[A-Za-z][A-Za-z]"' | tail -1 | cut -d'"' -f4
}

# classify <body> → 输出 "CN" 或地区码或空（与 agent 同口径：contentRegion 首个）
classify() {
    local body="$1"
    if printf '%s' "$body" | grep -q 'www.google.cn'; then
        echo "CN"
    else
        printf '%s' "$body" | grep -o '"contentRegion":"[A-Z]*"' | head -1 | cut -d'"' -f4
    fi
}

fetch_yt() { # fetch_yt <stack> [curl 额外参数...]
    local stack="$1"; shift
    curl -"$stack" -sSL --max-time 12 -H "Accept-Language: en" -b "$COOKIE" "$@" "$URL" 2>/dev/null
}

# DoH 取 www.youtube.com 官方解析（每行一个 IP）；1.1.1.1 优先，dns.google 兜底
doh_ips() {
    local stack="$1" typ ep out ips
    [ "$stack" = "6" ] && typ="AAAA" || typ="A"
    for ep in "https://1.1.1.1/dns-query" "https://dns.google/resolve"; do
        out=$(curl -"$stack" -s --max-time 8 -H 'accept: application/dns-json' \
            "${ep}?name=www.youtube.com&type=${typ}" 2>/dev/null)
        [ -z "$out" ] && continue
        ips=$(printf '%s' "$out" | grep -o '"data": *"[0-9a-fA-F.:]*"' \
            | sed 's/.*"\([0-9a-fA-F.:]*\)"$/\1/')
        if [ -n "$ips" ]; then printf '%s\n' "$ips"; return 0; fi
    done
    return 1
}

# 直连路：curl --doh-url 整链走 DoH；失败退回 DoH 解析 + --resolve 钉 IP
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
    local body region play meta yt_cn=0
    echo
    printf '    [%s]     %s\n' "$label" "$(mask_ip "$ip")"
    body=$(fetch_yt "$stack")
    if [ -z "$body" ]; then
        echo "      判定     无法打开 YouTube 页面（不通或超时），无法判定"
        return
    fi
    play=$(play_country "$stack")
    meta=$(meta_country "$stack")
    region=$(classify "$body")
    [ "$region" = "CN" ] && yt_cn=1

    # 判定行：三信号独立判定。送中 = 该信号判 CN/China；正常数按
    # 「未送中且与基准地区一致」计（基准取 YouTube 地区，Play 用
    # 国家名映射比对）。取不到/限流的信号不进分母、单独注明。
    local C_G="" C_Y="" C_R="" C_N=""
    if [ -t 1 ]; then C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_N=$'\033[0m'; fi
    # 基准地区取第一个非 CN 的判定（YouTube 优先）；全 CN 时基准即 CN
    local expected=""
    if [ -n "$region" ] && [ "$region" != "CN" ]; then expected="$region"
    elif [ -n "$meta" ] && [ "$meta" != "429" ] && [ "$meta" != "CN" ]; then expected="$meta"
    elif [ -n "$region" ]; then expected="$region"
    elif [ -n "$meta" ] && [ "$meta" != "429" ]; then expected="$meta"; fi
    local play_name=""
    case "$expected" in
        US) play_name="United States" ;; HK) play_name="Hong Kong" ;;
        CN) play_name="China" ;; SG) play_name="Singapore" ;;
        JP) play_name="Japan" ;; DE) play_name="Germany" ;;
        GB) play_name="United Kingdom" ;; TW) play_name="Taiwan" ;;
        KR) play_name="South Korea" ;; MY) play_name="Malaysia" ;;
        *) play_name="" ;;
    esac
    local ok=0 total=0 cn_list="" miss=""
    # YouTube
    if [ -n "$region" ]; then
        total=$((total+1))
        if [ "$region" = "CN" ]; then cn_list="${cn_list}YouTube、"; elif [ "$region" = "$expected" ]; then ok=$((ok+1)); fi
    else miss="${miss}YouTube 取不到、"; fi
    # Play
    if [ -n "$play" ]; then
        total=$((total+1))
        if [ "$play" = "China" ]; then cn_list="${cn_list}Play、";
        elif [ -z "$play_name" ] || [ "$play" = "$play_name" ]; then ok=$((ok+1)); fi
    else miss="${miss}Play 取不到、"; fi
    # Meta
    if [ "$meta" = "429" ]; then miss="${miss}Meta 限流、"
    elif [ -n "$meta" ]; then
        total=$((total+1))
        if [ "$meta" = "CN" ]; then cn_list="${cn_list}Meta、"; elif [ "$meta" = "$expected" ]; then ok=$((ok+1)); fi
    else miss="${miss}Meta 取不到、"; fi
    cn_list=$(printf '%s' "$cn_list" | sed 's/、$//')
    miss=$(printf '%s' "$miss" | sed 's/、$//')
    local cn_count=0
    [ -n "$cn_list" ] && cn_count=$(printf '%s' "$cn_list" | awk -F'、' '{print NF}')
    local verdict vcolor
    if [ "$total" -gt 0 ] && [ "$cn_count" -eq "$total" ]; then
        verdict="全部送中（CN）"; vcolor="$C_R"
    elif [ "$cn_count" -gt 0 ]; then
        verdict="部分送中 · ${ok}/${total} 正常（${expected:-未知}），${cn_list} 判 CN"; vcolor="$C_Y"
    elif [ "$total" -gt 0 ] && [ "$ok" -eq "$total" ]; then
        verdict="正常（${expected:-未知}）· ${ok}/${total} 一致"; vcolor="$C_G"
    elif [ "$total" -gt 0 ]; then
        verdict="未送中 · 地区不一致（${ok}/${total} 匹配 ${expected:-未知}）"; vcolor="$C_Y"
    else
        verdict="三信号均未取到，无法判定"; vcolor="$C_Y"
    fi
    [ -n "$miss" ] && verdict="${verdict}（${miss}）"
    printf '      判定     %s%s%s\n' "$vcolor" "$verdict" "$C_N"

    # 信号行：三信号原样并列，判 CN 的标 (送中)
    local yt_s play_s meta_s
    yt_s="${region:-未知}"; [ "$region" = "CN" ] && yt_s="CN ${C_R}(送中)${C_N}"
    play_s="${play:-取不到}"; [ "$play" = "China" ] && play_s="China ${C_R}(送中)${C_N}"
    if [ "$meta" = "429" ]; then meta_s="限流(429)"
    elif [ "$meta" = "CN" ]; then meta_s="CN ${C_R}(送中)${C_N}"
    else meta_s="${meta:-取不到}"; fi
    printf '      信号     YouTube: %s  /  Play: %s  /  Meta: %s\n' "$yt_s" "$play_s" "$meta_s"

    # ---- 直连对照（DoH 绕开本地 DNS）----
    local d_body d_region local_ip rewritten=0
    d_body=$(fetch_yt_direct "$stack")
    if [ -z "$d_body" ]; then
        echo "      对照     DoH 直连不通，无法对照（本地结果仅供参考）"
        return
    fi
    d_region=$(classify "$d_body")
    local_ip=$(resolve_local "$stack")
    # 改写判定只认硬证据：解析到私网/fake-ip 段、通配符应答。
    # 「本地 IP 不在 DoH 解析集」不单独算——Google anycast 各地返回不同
    # PoP IP，本地解析拿到集外公网 IP 是正常现象；真改写必然伴随两路
    # 地区不一致，由下面的地区对照兜住。
    if [ -n "$local_ip" ] && is_private_ip "$local_ip"; then
        rewritten=1
    fi
    if [ -n "$(resolve_local "$stack" "test$RANDOM$RANDOM.www.youtube.com")" ]; then
        rewritten=1
    fi

    if [ -n "$region" ] && [ -n "$d_region" ] && [ "$region" != "$d_region" ]; then
        echo "      对照     本地 ${region} ≠ 直连 ${d_region} · DNS 已改写，真判定以直连为准（$([ "$d_region" = "CN" ] && echo '送中' || echo "正常 ${d_region}")）"
    elif [ "$rewritten" -eq 1 ]; then
        echo "      对照     两路一致（${d_region:-未知}）· 本地解析疑似改写（fake-ip/通配符），未改变归属"
    else
        echo "      对照     两路一致（${d_region:-未知}） · DNS 未改写"
    fi
}

echo "◆ 出口地区判定（YouTube · Play · Meta · DoH 直连对照）"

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
