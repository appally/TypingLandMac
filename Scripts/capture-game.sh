#!/bin/bash
# 游戏场景无头截图诊断：启动练习场（自动打字）→ 定时抓窗口图 → 退出。
# 用法：bash Scripts/capture-game.sh <gameId> <输出前缀> [拍照时刻列表（一个参数）]
#   gameId: appleCatch | whackMoles | sword | balloons | plain
# 说明：
#   - 用改名副本启动，避免与正在运行的正式 App（LaunchServices 同名注册）抢窗口
#   - 轮询窗口标题确认已推入练习页（主界面标题是 "键盘星球"，练习页是课时名），
#     偶发推入失败（上一实例未死透时新进程被合并）自动重试一次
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

# 等窗口出现并推入练习页（最长 ~6s；标题仍为主界面名则重试一次）
TITLE=""
for attempt in 1 2; do
  for _ in $(seq 1 30); do
    READOUT=$(build/diag/wintitle "$APP_PID" | head -1)
    WINID=${READOUT%% *}
    TITLE=${READOUT#* }
    if [ -n "$TITLE" ] && [ "$TITLE" != "键盘星球" ]; then break 2; fi
    sleep 0.2
  done
  echo "   … 推入失败（标题: ${TITLE:-无}），重试第 $attempt 次" >&2
  kill -9 "$APP_PID" 2>/dev/null || true
  sleep 1
  launch_diag
  APP_PID=$!
done
if [ -z "${TITLE:-}" ] || [ "$TITLE" = "键盘星球" ]; then
  echo "!! 两次都未能推入练习场" >&2
  exit 1
fi

LAST=0
for t in $TIMES; do
  WAIT=$(awk -v a="$t" -v b="$LAST" 'BEGIN{print (a>b)?a-b:0}')
  sleep "$WAIT"
  # -l/-R 区域捕获在新 macOS 上被 TCC 拒绝；shoot 用全屏截图 + 窗口 bounds 裁剪
  build/diag/shoot "$APP_PID" "$DIR/shots/${PREFIX}-${t}s.png" >/dev/null
  LAST=$t
done
echo "==> ${TITLE}：$DIR/shots/${PREFIX}-*.png"
