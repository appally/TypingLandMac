#!/bin/bash
# 书房页重设计截图：落 books Tab,等自截,再滚到诗词馆补一张。
set -u
cd "$(dirname "$0")/.."

OUT="build/shots-after2"
mkdir -p "$OUT"

APP="/tmp/TypeStarDiag"
pkill -9 -f "$APP" 2>/dev/null || true
sleep 0.5

shoot() { # shoot <名字> <env...>
  local name="$1"; shift
  pkill -9 -f "$APP" 2>/dev/null || true
  sleep 0.8
  rm -f /tmp/typestar_self.png
  env "$@" TYPESTAR_DIAG=1 TYPESTAR_DIAG_WINDOW=1360x900 \
    "$APP" >/tmp/typestar-diag.log 2>&1 &
  APP_PID=$!
  for i in $(seq 1 150); do
    [ -f /tmp/typestar_self.png ] && break
    sleep 0.2
  done
  sleep 1.0
  pkill -9 -f "$APP" 2>/dev/null || true
  if [ -f /tmp/typestar_self.png ]; then
    mv /tmp/typestar_self.png "$OUT/$name.png"
    echo "✓ $name"
  else
    echo "✗ $name（日志：$(tail -1 /tmp/typestar-diag.log)）"
  fi
}

shoot 04-books TYPESTAR_DIAG_TAB=books
sleep 1
shoot 04b-books-poem TYPESTAR_DIAG_TAB=books TYPESTAR_DIAG_SCROLL=诗词馆
ls -la "$OUT"
