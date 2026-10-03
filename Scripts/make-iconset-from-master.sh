#!/bin/bash
# 从 1024 母图（已含 squircle 遮罩、四角透明）生成全套图标资产：
#   1. AppIcon.iconset（16→1024 全尺寸，Apple 命名规范）
#   2. AppIcon.icns（iconutil）
#   3. --install 时同步写入 Support/Assets.xcassets/AppIcon.appiconset/
# 用法：bash Scripts/make-iconset-from-master.sh <母图1024.png> [输出目录] [--install]
set -euo pipefail

MASTER="${1:?用法: make-iconset-from-master.sh <母图1024.png> [输出目录] [--install]}"
OUTDIR="${2:-$(dirname "$MASTER")/AppIcon.iconset}"
INSTALL=0
[[ "${3:-}" == "--install" ]] && INSTALL=1

command -v sips >/dev/null || { echo "需要 sips"; exit 1; }
command -v iconutil >/dev/null || { echo "需要 iconutil"; exit 1; }
[[ -f "$MASTER" ]] || { echo "母图不存在: $MASTER"; exit 1; }

mkdir -p "$OUTDIR"

# 尺寸规格：文件名 -> 边长（@2x 即物理像素）
gen() { # gen <边长> <文件名>
    sips -s format png -z "$1" "$1" "$MASTER" --out "$OUTDIR/$2" >/dev/null
}
gen  16  icon_16x16.png
gen  32  icon_16x16@2x.png
gen  32  icon_32x32.png
gen  64  icon_32x32@2x.png
gen 128  icon_128x128.png
gen 256  icon_128x128@2x.png
gen 256  icon_256x256.png
gen 512  icon_256x256@2x.png
gen 512  icon_512x512.png
gen 1024 icon_512x512@2x.png

ICNS="$(dirname "$OUTDIR")/AppIcon.icns"
iconutil -c icns "$OUTDIR" -o "$ICNS"
echo "iconset + icns 完成: $ICNS"

if [[ $INSTALL -eq 1 ]]; then
    ASSETDIR="$(cd "$(dirname "$0")/.." && pwd)/Support/Assets.xcassets/AppIcon.appiconset"
    [[ -d "$ASSETDIR" ]] || { echo "找不到 $ASSETDIR"; exit 1; }
    cp "$OUTDIR"/icon_*.png "$ASSETDIR/"
    echo "已安装到 $ASSETDIR"
fi
