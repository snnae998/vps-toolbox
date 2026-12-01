#!/bin/bash
# 一键检测送中：双信号查 Google 对本机出口 IP 的地区判定
#   信号一 YouTube（与 xykt IPQuality 同一口径）：premium 页是否跳 google.cn
#   信号二 Google Play 商店首页显示的判定国家（申诉表 9308722 修的就是它）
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

check_stack() {
    local stack="$1" label="$2" ip="$3"
    local body region play yt_cn=0
    body=$(curl -"$stack" -sSL --max-time 10 -H "Accept-Language: en" -b "$COOKIE" "$URL" 2>/dev/null)
    if [ -z "$body" ]; then
        echo "$label 出口 $ip ：无法打开 YouTube 页面（不通或超时），无法判定"
        return
    fi
    play=$(play_country "$stack")
    if printf '%s' "$body" | grep -q 'www.google.cn'; then
        yt_cn=1
        printf '%s 出口 %s ：🚨 送中（YouTube 判定为中国 CN）' "$label" "$ip"
    else
        region=$(printf '%s' "$body" | grep -o '"contentRegion":"[A-Z]*"' | head -1 | cut -d'"' -f4)
        printf '%s 出口 %s ：✅ 未送中（YouTube 判定地区：%s）' "$label" "$ip" "${region:-未知}"
    fi
    if [ -n "$play" ]; then
        printf '｜Play 判定：%s' "$play"
        # 两信号不一致：Google 内部判定还没同步，申诉/验收以 Play 为准
        if [ "$yt_cn" -eq 1 ] && [ "$play" != "China" ]; then
            printf ' ⚠️ 信号不一致（Play 已非中国）'
        elif [ "$yt_cn" -eq 0 ] && [ "$play" = "China" ]; then
            printf ' ⚠️ 信号不一致（Play 仍判中国）'
        fi
    else
        printf '｜Play 判定：取不到'
    fi
    echo
}

echo "正在检测 Google 对本机出口的地区判定（YouTube + Play 双信号）……"

IP4=$(curl -4 -s --max-time 5 https://api4.ipify.org 2>/dev/null)
if [ -n "$IP4" ]; then
    check_stack 4 "IPv4" "$IP4"
else
    echo "IPv4：无 IPv4 出口，跳过"
fi

IP6=$(curl -6 -s --max-time 5 https://api64.ipify.org 2>/dev/null)
if [ -n "$IP6" ]; then
    check_stack 6 "IPv6" "$IP6"
else
    echo "IPv6：无 IPv6 出口，跳过"
fi
