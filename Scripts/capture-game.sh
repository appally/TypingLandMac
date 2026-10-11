#!/bin/bash
# 游戏场景无头截图诊断：启动练习场（自动打字）→ 定时抓窗口图 → 退出。
# 用法：bash Scripts/capture-game.sh <gameId> <输出前缀> [拍照时刻列表（一个参数）]
#   gameId: appleCatch | whackMoles | sword | balloons | plain（其余 GameKind 同理）
# 说明：
#   - 用改名副本启动，避免与正在运行的正式 App（LaunchServices 同名注册）抢窗口
#   - v5 起练习页不再改窗口标题（原生标题栏已隐藏），旧的标题轮询永远等不到
#     推入信号——改为「窗口出现 + 固定 settle」：PUSH 钩子 ~1.5s 内推入，
#     4s 足够场景渲染；推入是否成功看产物帧或 /tmp/typestar-diag.log
set -euo pipefail
cd "$(dirname "$0")/.."

GAME="${1:?用法: capture-game.sh <gameId> <输出前缀> [时刻列表]}"
PREFIX="${2:?缺少输出前缀}"
TIMES="${*:3}"
TIMES="${TIMES:-1 4 8}"

DIR=build/diag
mkdir -p "$DIR/shots"

# 诊断辅助工具（窗口定位/全屏裁剪截图），源码在 Scripts/diag/，产物随 build/ 忽略
for tool in wintitle shoot; do
  if [ ! -x "$DIR/$tool" ] || [ "Scripts/diag/$tool.swift" -nt "$DIR/$tool" ]; then
    swiftc "Scripts/diag/$tool.swift" -o "$DIR/$tool"
  fi
done

launch_diag() {
  # 注意：不能放进 $( ) 取 PID——后台进程会继承替换体的 stdout 管道，
  # 命令替换要等 App 退出才返回（等于永远卡住）。直接在主 shell 启动，用 $! 取 PID。
  cp "Packages/TypeStarMac/.build/debug/TypeStar" "/tmp/TypeStarDiag"
  cp -R "Packages/TypeStarMac/.build/debug/TypeStarMac_TypeStarCore.bundle" /tmp/
  # 应用 target 自身资源包（2026-10 起随 swift build 产出，缺它启动即 fatalError）
  cp -R "Packages/TypeStarMac/.build/debug/TypeStarMac_TypeStar.bundle" /tmp/
  TYPESTAR_DIAG_PUSH=practice \
TYPESTAR_DIAG_GAME="$GAME" \
TYPESTAR_DIAG_AUTOPLAY=fast \
TYPESTAR_DIAG_WINDOW=1280x860 \
TYPESTAR_DIAG_TAB=map \
  /tmp/TypeStarDiag >/tmp/typestar-diag.log 2>&1 &
}

# 上一轮诊断实例必须死透，否则新进程会被合并进旧实例（环境变量全被忽略）
pkill -9 -f "/tmp/TypeStarDiag" 2>/dev/null || true
sleep 0.5

# 显示器睡着时截图全是黑图：先 -u 唤醒，再 -d 全程压住睡眠（退出时释放）
caffeinate -u -t 3
caffeinate -d &
CAFF_PID=$!
launch_diag
APP_PID=$!
trap 'kill -9 $CAFF_PID $APP_PID 2>/dev/null || true' EXIT

# 等窗口出现（最长 ~6s），再固定 settle 等推入与场景渲染落定
WINDOW_TITLE=""
for _ in $(seq 1 30); do
  WINDOW_TITLE=$(build/diag/wintitle "$APP_PID" | head -1)
  [ -n "$WINDOW_TITLE" ] && break
  sleep 0.2
done
if [ -z "$WINDOW_TITLE" ]; then
  echo "!! 应用窗口未出现，日志见 /tmp/typestar-diag.log" >&2
  exit 1
fi
sleep 4

LAST=0
for t in $TIMES; do
  WAIT=$(awk -v a="$t" -v b="$LAST" 'BEGIN{print (a>b)?a-b:0}')
  sleep "$WAIT"
  # -l/-R 区域捕获在新 macOS 上被 TCC 拒绝；shoot 用全屏截图 + 窗口 bounds 裁剪
  build/diag/shoot "$APP_PID" "$DIR/shots/${PREFIX}-${t}s.png" >/dev/null
  LAST=$t
done
echo "==> ${WINDOW_TITLE}：$DIR/shots/${PREFIX}-*.png"
