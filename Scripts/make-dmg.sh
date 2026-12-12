#!/bin/bash
# 从 build/TypeStar.app 打出可直接分发的 DMG（app + /Applications 软链布局）：
#   bash Scripts/make-dmg.sh                # 产出 build/KeyboardPlanet-<版本>.dmg
#   bash Scripts/make-dmg.sh --notary       # 提交 Apple 公证并装订票据（Gatekeeper 免右键放行）
#
# 公证凭据（--notary 时必须；对应 notarytool 的 --key/--key-id/--issuer）：
#   NOTARY_KEY=/path/AuthKey_XXXXXXXXXX.p8  NOTARY_KEY_ID=XXXXXXXXXX  NOTARY_ISSUER=<团队 issuer UUID>
# 或先 `xcrun notarytool store-credentials NAME ...` 存 keychain profile 后传 NOTARY_PROFILE=NAME。
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/TypeStar.app"
[ -d "$APP" ] || { echo "!! 未找到 ${APP}——先执行 bash Scripts/build-app.sh release devid" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
NAME="KeyboardPlanet-$VERSION"
STAGING="build/dmg-staging"
DMG="build/$NAME.dmg"

echo "==> 组装 DMG 布局（$APP → $NAME.dmg，含 /Applications 软链）"
rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/KeyboardPlanet.app"   # 对外展示用产品名；改 bundle 目录名不影响签名封套
ln -s /Applications "$STAGING/Applications"

hdiutil create -volname "键盘星球 KeyboardPlanet" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"
DMG_SIZE=$(du -h "$DMG" | cut -f1 | tr -d ' ')
echo "==> 产出 ${DMG}（${DMG_SIZE}）"

if [ "${1:-}" = "--notary" ]; then
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        AUTH=(--keychain-profile "$NOTARY_PROFILE")
    elif [ -n "${NOTARY_KEY:-}" ] && [ -n "${NOTARY_KEY_ID:-}" ] && [ -n "${NOTARY_ISSUER:-}" ]; then
        AUTH=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
    else
        echo "!! --notary 需要 NOTARY_PROFILE 或 NOTARY_KEY/NOTARY_KEY_ID/NOTARY_ISSUER" >&2
        exit 1
    fi
    echo "==> 提交 Apple 公证（notarytool --wait，通常 2-10 分钟）"
    xcrun notarytool submit "$DMG" "${AUTH[@]}" --wait
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG" && echo "==> 公证票据装订并验证通过"
fi
