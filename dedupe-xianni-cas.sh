#!/bin/sh
# 仙逆 CAS 去重：每集留高码版（按 CAS 内 size 最大），其余挪备份；统一命名 仙逆.S01E01.2023.cas
DIR="/mnt/usb1_2-3/photos/仙逆 (2023)/Season 1"
BAK="$DIR/备份-重复CAS"
cd "$DIR" || { echo "目录不存在: $DIR"; exit 1; }

LIST=/tmp/xn-list.txt
: > "$LIST"
for f in *.cas; do
  [ -f "$f" ] || continue
  ep=$(echo "$f" | grep -oiE 'S01E[0-9]+' | grep -oE '[0-9]+$' | head -1)
  [ -z "$ep" ] && { echo "SKIP(无集数): $f"; continue; }
  epn=$(echo "$ep" | sed 's/^0*//'); [ -z "$epn" ] && epn=0
  size=$(base64 -d "$f" 2>/dev/null | grep -oE '"size" *: *[0-9]+' | grep -oE '[0-9]+' | head -1)
  [ -z "$size" ] && size=0
  echo "$epn|$size|$f" >> "$LIST"
done

WIN=/tmp/xn-win.txt; LOSE=/tmp/xn-lose.txt
: > "$WIN"; : > "$LOSE"
sort -t'|' -k1,1n -k2,2nr "$LIST" | awk -F'|' '
  { if ($1 != prev) { print > win; prev = $1 } else { print > lose } }
' win="$WIN" lose="$LOSE"

echo "=== 每集保留（高码版）==="
while IFS='|' read -r epn size f; do
  ep=$(printf "%02d" "$epn")
  echo "E$ep  size=$size  $f"
done < "$WIN"
echo "=== 挪到备份的重复文件 ==="
while IFS='|' read -r epn size f; do
  ep=$(printf "%02d" "$epn")
  echo "E$ep  size=$size  $f"
done < "$LOSE"
echo "=== 缺集检查（应有 169 集）==="
missing=""
i=1
while [ $i -le 169 ]; do
  grep -q "^$i|" "$WIN" || missing="$missing $i"
  i=$((i+1))
done
if [ -z "$missing" ]; then echo "169 集齐全，无缺集"; else echo "缺集:$missing"; fi
echo "保留 $(wc -l < "$WIN") 个，挪走 $(wc -l < "$LOSE") 个"
printf "确认执行？输入 y 继续: "
read ans
[ "$ans" = "y" ] || { echo "已取消，未改动任何文件"; exit 0; }

mkdir -p "$BAK"
while IFS='|' read -r epn size f; do
  mv "$f" "$BAK/" && echo "MOVED: $f"
done < "$LOSE"
while IFS='|' read -r epn size f; do
  ep=$(printf "%02d" "$epn")
  new="仙逆.S01E${ep}.2023.cas"
  if [ "$f" != "$new" ]; then
    mv "$f" "$new" && echo "RENAMED: $new"
  fi
done < "$WIN"
echo "=== 完成 ==="
ls *.cas | wc -l
ls *.cas | head -5
