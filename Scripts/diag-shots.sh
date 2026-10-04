#!/bin/bash
# 逐屏截图诊断：用 TYPESTAR_DIAG 钩子落到各界面，2 秒后自截窗口到 PNG。
# 前置：在 Packages/TypeStarMac 下 swift build（debug 产物 TypeStar + TypeStarMac_TypeStarCore.bundle）
set -uo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-build/shots}"
mkdir -p "$OUT"

APP_COPY="/tmp/TypeStarDiag"
pkill -9 -f "$APP_COPY" 2>/dev/null || true
sleep 0.5
cp -f "Packages/TypeStarMac/.build/debug/TypeStar" "$APP_COPY"
cp -Rf "Packages/TypeStarMac/.build/debug/TypeStarMac_TypeStarCore.bundle" /tmp/

caffeinate -u -t 2
caffeinate -d &
CAFF_PID=$!
trap 'kill -9 $CAFF_PID $APP_PID 2>/dev/null || true; pkill -9 -f "$APP_COPY" 2>/dev/null || true' EXIT

shoot() { # shoot <名字> <env...>
  local name="$1"; shift
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  sleep 0.8
  rm -f /tmp/typestar_self*.png
  env "$@" TYPESTAR_DIAG=1 TYPESTAR_DIAG_WINDOW=1360x900 \
    "$APP_COPY" >/tmp/typestar-diag.log 2>&1 &
  APP_PID=$!
  # 等自截出现（最多 12 秒）
  for i in $(seq 1 100); do
    [ -f /tmp/typestar_self.png ] && break
    sleep 0.2
  done
  sleep 0.4
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  if [ -f /tmp/typestar_self.png ]; then
    mv /tmp/typestar_self.png "$OUT/$name.png"
    echo "✓ $name"
  else
    echo "✗ $name（未截到，日志见 /tmp/typestar-diag.log）"
  fi
}

# 区域截屏机位（含 Metal 内容）：App 内置自截走 CGWindowListCreateImage，
# 抓不到 SpriteKit 的 Metal 图层（游戏卡会成空白）。游戏机位必须走系统
# screencapture 按窗口区域合成截屏
shootwin() { # shootwin <名字> <等待秒> <env...>
  local name="$1"; local wait_s="$2"; shift 2
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  sleep 0.8
  env "$@" TYPESTAR_DIAG=1 TYPESTAR_DIAG_WINDOW=1360x900 \
    "$APP_COPY" >/tmp/typestar-diag.log 2>&1 &
  APP_PID=$!
  sleep "$wait_s"
  local bounds x y w h
  bounds=$(osascript -e 'tell application "System Events" to tell (first process whose name is "TypeStarDiag") to get {position, size} of front window' 2>/dev/null)
  x=$(echo "$bounds" | awk -F', ' '{print $1}'); y=$(echo "$bounds" | awk -F', ' '{print $2}')
  w=$(echo "$bounds" | awk -F', ' '{print $3}'); h=$(echo "$bounds" | awk -F', ' '{print $4}')
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  if [ -n "$x" ]; then
    screencapture -x -R"$x,$y,$w,$h" "$OUT/$name.png"
    echo "✓ $name"
  else
    echo "✗ $name（取不到窗口位置，日志见 /tmp/typestar-diag.log）"
  fi
}

# 离屏快照机位（TYPESTAR_SNAP_*：自截固定路径后自动退出，见 DiagSnapshot/各夹具）
snapmode() { # snapmode <名字> <ENVVAR> <期望文件>
  local name="$1" envvar="$2" want="$3"
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  sleep 0.8
  rm -f "$want"
  env "$envvar=1" "$APP_COPY" >/tmp/typestar-diag.log 2>&1 &
  APP_PID=$!
  for i in $(seq 1 100); do
    [ -f "$want" ] && break
    sleep 0.2
  done
  sleep 0.4
  pkill -9 -f "$APP_COPY" 2>/dev/null || true
  if [ -f "$want" ]; then
    cp "$want" "$OUT/$name.png"
    echo "✓ $name"
  else
    echo "✗ $name（未截到，日志见 /tmp/typestar-diag.log）"
  fi
}

shoot 01-profile-select TYPESTAR_DIAG_PROFILE=1
shoot 02-map            TYPESTAR_DIAG_TAB=map
shoot 02b-map-top       TYPESTAR_DIAG_TAB=map TYPESTAR_DIAG_MAP=top
shoot 03-training       TYPESTAR_DIAG_TAB=training
shoot 03b-arcade        TYPESTAR_DIAG_TAB=arcade
shoot 04-books          TYPESTAR_DIAG_TAB=books
shoot 05-stats          TYPESTAR_DIAG_TAB=stats
shoot 07-practice-plain TYPESTAR_DIAG_PUSH=practice TYPESTAR_DIAG_GAME=plain
shootwin 08-practice-game 6 TYPESTAR_DIAG_PUSH=practice TYPESTAR_DIAG_GAME=appleCatch
shoot 09-growth-data    TYPESTAR_DIAG_TAB=stats TYPESTAR_DIAG_SCROLL=bottom
shoot 10-vocab-practice TYPESTAR_DIAG_PUSH=vocab TYPESTAR_DIAG_BOOK_ID=14
# v2「星海漫游」新增机位（docs/ui-ux-redesign-plan.md §4/§7）
snapmode 11-result      TYPESTAR_SNAP_RESULT /tmp/typestar_result.png
snapmode 12-cosmos-kit  TYPESTAR_SNAP_COSMOS /tmp/typestar_cosmos.png
snapmode 13-share-card  TYPESTAR_SNAP_SHARE  /tmp/typestar_share.png
echo "完成 → $OUT/"
ls -la "$OUT"
