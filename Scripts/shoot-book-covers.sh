#!/bin/bash
# 书封走查截图：文学馆真实封面书架 + 书详情头卡（儿童书/带成人签成人书）
# + 诗词馆（程序化装帧回归对照）。
set -u
cd /Users/liuyong/Projects/TypingLand

OUT="build/shots-bookcovers"
mkdir -p "$OUT"
APP="/tmp/TypeStarDiag"
pkill -9 -f "$APP" 2>/dev/null || true
sleep 0.5
cp -f "Packages/TypeStarMac/.build/debug/TypeStar" "$APP"
cp -Rf "Packages/TypeStarMac/.build/debug/TypeStarMac_TypeStarCore.bundle" /tmp/
# 真实书封在 TypeStar 主 target 的 Resources（.copy 打包），/tmp 直跑必须带上
cp -Rf "Packages/TypeStarMac/.build/debug/TypeStarMac_TypeStar.bundle" /tmp/

shoot() { # shoot <名字> <env...>
  local name="$1"; shift
  pkill -9 -f "$APP" 2>/dev/null || true
  sleep 0.8
  rm -f /tmp/typestar_self*.png
  env "$@" TYPESTAR_DIAG=1 TYPESTAR_DIAG_WINDOW=1360x900 \
    "$APP" >/tmp/typestar-diag.log 2>&1 &
  APP_PID=$!
  # 书架首帧要解码 20+ 张封面 + 通长搁板排版，自截（启动后 4s 定时）
  # 在 debug 全量课程下会拖到 ~15s，等待窗放宽到 25s
  for i in $(seq 1 125); do [ -f /tmp/typestar_self.png ] && break; sleep 0.2; done
  sleep 0.4
  pkill -9 -f "$APP" 2>/dev/null || true
  if [ -f /tmp/typestar_self.png ]; then
    mv /tmp/typestar_self.png "$OUT/$name.png"
    echo "ok $name"
  else
    echo "miss ${name}（$(tail -1 /tmp/typestar-diag.log)）"
  fi
}

caffeinate -u -t 2
shoot 01-library-shelf TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_HALL=library
shoot 02-book-detail-38 TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_PUSH=book TYPESTAR_DIAG_BOOK_ID=38
shoot 03-book-detail-30 TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_PUSH=book TYPESTAR_DIAG_BOOK_ID=30
shoot 04-poem-hall TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_HALL=poem
pkill -9 -f "$APP" 2>/dev/null || true
ls -la "$OUT"
