#!/bin/bash
# 文库馆视觉冒烟：书架文库馆 / 书详情 / 长文打字卡 / 结算 四机位
# （diag-shots.sh 的 shoot 变体；需先 swift build -c debug）
set -uo pipefail
cd "$(dirname "$0")/.."

OUT="build/library-smoke"
mkdir -p "$OUT"
BIN="Packages/TypeStarMac/.build/out/Products/Debug"
APP_COPY="/tmp/TypeStarDiag"
pkill -9 -f "$APP_COPY" 2>/dev/null || true
sleep 0.5
cp -f "$BIN/TypeStar" "$APP_COPY"
cp -Rf "$BIN"/TypeStarMac_TypeStar*.bundle /tmp/
STORE=$(mktemp -d)/store
mkdir -p "$STORE"

shoot() { # shoot <名字> <env...>
  local name="$1"; shift
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  sleep 0.8
  rm -f /tmp/typestar_self*.png
  env "$@" TYPESTAR_DIAG=1 TYPESTAR_DIAG_WINDOW=1360x900 TYPESTAR_STORE="$STORE" \
    "$APP_COPY" >/tmp/typestar-diag.log 2>&1 &
  APP_PID=$!
  for i in $(seq 1 75); do
    [ -f /tmp/typestar_self2.png ] && break
    sleep 0.2
  done
  sleep 0.6
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  if [ -f /tmp/typestar_self.png ]; then
    mv /tmp/typestar_self.png "$OUT/$name.png"
    [ -f /tmp/typestar_self2.png ] && mv /tmp/typestar_self2.png "$OUT/$name-b.png"
    echo "OK $name"
  else
    echo "MISS $name"; tail -3 /tmp/typestar-diag.log
  fi
}

shoot shelf       TYPESTAR_DIAG_SEED=1 TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_SCROLL=文库馆
shoot book20      TYPESTAR_DIAG_SEED=1 TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_PUSH=book TYPESTAR_DIAG_BOOK_ID=20
shoot prose-card  TYPESTAR_DIAG_SEED=1 TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_PUSH=vocab TYPESTAR_DIAG_BOOK_ID=20 TYPESTAR_DIAG_DRILL=seeWord
shoot prose-result TYPESTAR_DIAG_SEED=1 TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_PUSH=vocab TYPESTAR_DIAG_BOOK_ID=20 TYPESTAR_DIAG_DRILL=seeWord TYPESTAR_DIAG_AUTOPLAY=fast
pkill -9 -f "$APP_COPY" 2>/dev/null || true
echo "done -> $OUT/"
ls "$OUT"
