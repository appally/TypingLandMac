#!/bin/bash
# 组装可分发的 Typing Land.app：
#   1. release 构建（SwiftPM；devid/mas 模式构建 universal 双架构）
#   2. 生成图标（缺失或 make-icon.swift 更新时）
#   3. 拼 .app bundle（可执行文件 + SPM 资源 + Info.plist + icns + 隐私清单）
#   4. 按分发模式签名（先内后外两段签）
#
# 用法：bash Scripts/build-app.sh [配置名] [分发模式]
#   分发模式：
#     adhoc  默认。本机测试；单架构、无沙盒、无 entitlements
#     devid  Developer ID 直接分发。universal + Hardened Runtime + 公证票据装订；
#            不加沙盒（外部词汇包依赖 ~/Library/Application Support）
#     mas    Mac App Store。universal + App Sandbox entitlements + provisionprofile；
#            需先在开发者后台注册显式 App ID（pro.toai.typing）并生成 Mac Distribution 描述文件
#
# 可选环境变量：
#   VERSION=1.0.0            覆盖 CFBundleShortVersionString
#   BUILD=42                 覆盖 CFBundleVersion（MAS 每次上传必须递增）
#   PROVISION_PROFILE=path   mas 模式描述文件（默认自动找 Support/ 或 build/ 下唯一 .provisionprofile）
#   NOTARY_PROFILE=name      devid 模式公证用的 keychain profile（如 README 的 TYPINGLAND_NOTARY）
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
MODE="${2:-adhoc}"
APP="build/TypingLand.app"
ENTITLEMENTS="Support/TypingLand.entitlements"

case "$MODE" in
    adhoc|devid|mas) ;;
    *) echo "!! 未知分发模式：${MODE}（可选 adhoc / devid / mas）" >&2; exit 1 ;;
esac

# ---------- 构建（universal：devid / mas） ----------
BUILD_ARGS=(-c "$CONFIG")
if [ "$MODE" != "adhoc" ]; then
    echo "==> swift build ${BUILD_ARGS[*]}（universal：arm64 + x86_64）"
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
else
    echo "==> swift build ${BUILD_ARGS[*]}"
fi
swift build "${BUILD_ARGS[@]}"

# --arch 交叉编译时 SwiftPM 产物落在 .build/apple/Products/<CONFIG>/，单架构在 .build/<CONFIG>/
PRODUCT_DIR=".build/$CONFIG"
if [ "$MODE" != "adhoc" ] && [ -d ".build/apple/Products/$CONFIG" ]; then
    PRODUCT_DIR=".build/apple/Products/$CONFIG"
fi

# ---------- 图标（源脚本更新后强制重生成） ----------
if [ ! -f build/AppIcon.icns ] || [ Scripts/make-icon.swift -nt build/AppIcon.icns ]; then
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

# ---------- Bundle 组装 ----------
echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$PRODUCT_DIR/TypingLand" "$APP/Contents/MacOS/TypingLand"

# SwiftPM 资源包（键盘布局 / 课程 JSON）——命名规则：<包名>_<模块名>.bundle
RESOURCE_BUNDLE="$(ls -d "$PRODUCT_DIR"/*_TypingLandCore.bundle 2>/dev/null | head -1 || true)"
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

# ---------- 版本注入（MAS 每次上传 CFBundleVersion 必须递增） ----------
if [ -n "${VERSION:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
fi
if [ -n "${BUILD:-}" ]; then
    plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"
fi

# ---------- 签名（先内后外两段签；--deep 已弃用且不保证顺序） ----------
sign_nested_first=0
IDENTITY=""
PROFILE_PATH=""

if [ "$MODE" = "mas" ]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Apple Distribution[^"]*\|3rd Party Mac Developer Application[^"]*\)".*/\1/p' | head -1)"
    if [ -z "$IDENTITY" ]; then
        echo "!! mas 模式需要 'Apple Distribution'（或 3rd Party Mac Developer Application）证书" >&2
        exit 1
    fi
    # 描述文件：显式指定优先，否则自动发现
    PROFILE_PATH="${PROVISION_PROFILE:-}"
    if [ -z "$PROFILE_PATH" ]; then
        PROFILE_PATH="$(ls Support/*.provisionprofile build/*.provisionprofile 2>/dev/null | head -1 || true)"
    fi
    if [ -z "$PROFILE_PATH" ]; then
        echo "!! mas 模式需要 Mac Distribution 描述文件：放到 Support/ 或 build/，" \
             "或 PROVISION_PROFILE=path 指定（后台需注册显式 App ID pro.toai.typing）" >&2
        exit 1
    fi
    cp "$PROFILE_PATH" "$APP/Contents/embedded.provisionprofile"
    echo "==> codesign（MAS: ${IDENTITY}，entitlements: ${ENTITLEMENTS}）"
    codesign --force --sign "$IDENTITY" --timestamp \
        "$APP/Contents/Resources/"*_TypingLandCore.bundle
    codesign --force --sign "$IDENTITY" --timestamp \
        --options runtime --entitlements "$ENTITLEMENTS" "$APP"

elif [ "$MODE" = "devid" ]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Developer ID Application[^"]*\)".*/\1/p' | head -1)"
    if [ -z "$IDENTITY" ]; then
        echo "!! devid 模式需要 'Developer ID Application' 证书（本机测试请用 adhoc 模式）" >&2
        exit 1
    fi
    echo "==> codesign（Developer ID: ${IDENTITY}；不加沙盒，外部词汇包依赖真实 App Support）"
    codesign --force --sign "$IDENTITY" --timestamp \
        "$APP/Contents/Resources/"*_TypingLandCore.bundle
    codesign --force --sign "$IDENTITY" --timestamp \
        --options runtime "$APP"

else # adhoc
    echo "==> codesign（adhoc，仅本机测试；分发用 devid / mas 模式）"
    codesign --force --sign - "$APP"
fi

# ---------- 校验 ----------
codesign --verify --strict --verbose=2 "$APP"
echo "==> 实际生效的 entitlements："
codesign -d --entitlements - "$APP" 2>/dev/null | sed 's/^/    /' || true

# universal 校验（devid / mas 必须双架构）
if [ "$MODE" != "adhoc" ]; then
    echo "==> 架构：$(lipo -info "$APP/Contents/MacOS/TypingLand")"
fi

# ---------- 公证（devid 可选：NOTARY_PROFILE=name） ----------
if [ "$MODE" = "devid" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
    ZIP="build/TypingLand.app.zip"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "==> notarytool 提交公证（profile: ${NOTARY_PROFILE}）"
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    spctl --assess --type execute -vv "$APP"
fi

echo "==> 完成：${APP}（模式：${MODE}）"
