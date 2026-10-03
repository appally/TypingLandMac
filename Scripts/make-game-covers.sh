#!/bin/bash
# 星乐场瓦片封面生成：离屏渲染 14 个游戏场景的「封面定格照」（applyCoverPose
# 摆的姿势），按瓦片封面带比例 2.25:1 出 jpg，直接落进源码 Resources/GameCovers/
# ——星乐场瓦片经 GameBackdrop.cover(for:) 优先加载，水彩底图退为缺图回退。
# 用法：bash Scripts/make-game-covers.sh [输出目录]（默认源码 Resources/GameCovers）
# 离屏渲染不依赖屏幕/窗口状态，睡眠/锁屏下照常出图（同 DiagSnapshot 纪律）。
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-Packages/TypeStarMac/Sources/TypeStar/Resources/GameCovers}"

swift build --package-path Packages/TypeStarMac 2>&1 | tail -3
BIN="Packages/TypeStarMac/.build/debug/TypeStar"
[ -x "$BIN" ] || { echo "!! 未找到调试二进制 $BIN" >&2; exit 1; }

mkdir -p "$OUT"
TYPESTAR_COVERSNAP="$OUT" "$BIN"
echo "==> 封面已生成：$OUT/*.jpg"
