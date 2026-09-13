#!/bin/bash
# 组装可分发的 Typing Land.app：
#   1. release 构建（SwiftPM）
#   2. 生成图标（若缺失）
#   3. 拼 .app bundle（可执行文件 + SPM 资源 + Info.plist + icns）
#   4. 签名（有 "Developer ID Application" 身份则用之，否则 adhoc）
# 用法：bash Scripts/build-app.sh [配置名，默认 release]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/TypingLand.app"

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG"

# 图标
if [ ! -f build/AppIcon.icns ]; then
    echo "==> 生成图标"
    mkdir -p build
    swift Scripts/make-icon.swift build/AppIcon-1024.png
    ICONSET=build/AppIcon.iconset
    rm -rf "$ICONSET"; mkdir -p "$ICONSET"
    for sz in 16 32 128 256 512; do
        sips -z $sz $sz build/AppIcon-1024.png --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
        double=$((sz * 2))
        sips -z $double $double build/AppIcon-1024.png --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi

# Bundle 组装
echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIG/TypingLand" "$APP/Contents/MacOS/TypingLand"

# SwiftPM 资源包（键盘布局 / 课程 JSON）——命名规则：<包名>_<模块名>.bundle
RESOURCE_BUNDLE="$(ls -d .build/$CONFIG/*_TypingLandCore.bundle 2>/dev/null | head -1 || true)"
if [ -n "$RESOURCE_BUNDLE" ]; then
    cp -R "$RESOURCE_BUNDLE" "$APP/Contents/Resources/"
else
    echo "!! 未找到 SPM 资源包，App 将在启动时崩溃" >&2
    exit 1
fi

cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Support/Info.plist "$APP/Contents/Info.plist"

# 隐私清单（App Store 提交必需：required-reason API 声明，UserDefaults → CA92.1）
if [ -f Support/PrivacyInfo.xcprivacy ]; then
    cp Support/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"
fi

# 签名
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Developer ID Application[^"]*\)".*/\1/p' | head -1)"
if [ -n "$IDENTITY" ]; then
    echo "==> codesign（Developer ID: $IDENTITY）"
    codesign --force --deep --options runtime --timestamp \
        --sign "$IDENTITY" "$APP"
else
    echo "==> codesign（adhoc，仅本机测试；分发见 README 分发章节）"
    codesign --force --sign - "$APP"
fi

codesign --verify --verbose=1 "$APP"
echo "==> 完成：$APP"
