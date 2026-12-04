#!/bin/sh
# 仙逆 CAS 统一命名：仙逆.S01E01.2023.cas（先预览，确认后改名）
DIR="/mnt/usb1_2-3/photos/仙逆 (2023)/Season 1"
cd "$DIR" || { echo "目录不存在: $DIR"; exit 1; }

plan() {
  for f in .*.cas *.cas; do
    [ -f "$f" ] || continue
    base="${f#.}"
    ep=$(echo "$base" | grep -oiE 'S[0-9]+E[0-9]+' | grep -oiE 'E[0-9]+' | grep -oE '[0-9]+' | head -1)
    [ -z "$ep" ] && ep=$(echo "$base" | grep -oiE 'EP?[0-9]+' | grep -oE '[0-9]+' | head -1)
    [ -z "$ep" ] && ep=$(echo "$base" | grep -oE '第[0-9]+集' | grep -oE '[0-9]+' | head -1)
    if [ -z "$ep" ]; then echo "SKIP(无集数): $f"; continue; fi
    ep=$(printf "%02d" "$ep")
    new="仙逆.S01E${ep}.2023.cas"
    if [ "$f" = "$new" ]; then echo "OK(已是目标名): $f"; continue; fi
    if [ -e "$new" ]; then echo "SKIP(目标已存在): $f -> $new"; continue; fi
    echo "RENAME: $f -> $new"
  done
}

echo "=== 改名预览 ==="
plan
echo "=================="
printf "确认执行改名？输入 y 继续: "
read ans
[ "$ans" = "y" ] || { echo "已取消，未改动任何文件"; exit 0; }

plan | while IFS= read -r line; do
  case "$line" in
    RENAME:*)
      src=$(echo "$line" | sed 's/^RENAME: //; s/ -> .*//')
      dst=$(echo "$line" | sed 's/.* -> //')
      mv "$src" "$dst" && echo "DONE: $dst"
      ;;
  esac
done
echo "=== 完成，当前目录 CAS 文件 ==="
ls -a *.cas 2>/dev/null
