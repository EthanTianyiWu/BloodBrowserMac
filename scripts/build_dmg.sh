#!/usr/bin/env bash
set -euo pipefail

APP_NAME="BloodBrowser"
BUNDLE_NAME="${APP_NAME}.app"
DMG_NAME="${APP_NAME}-v2.2-arm64.dmg"
BUILD_DIR=".build/release"
DIST_DIR="dist"

echo "==> 1. 正在编译 Apple Silicon (arm64) 原生可执行文件..."
swift build -c release --arch arm64

echo "==> 2. 正在组装 ${BUNDLE_NAME}..."
rm -rf "${DIST_DIR}"
mkdir -p "${DIST_DIR}/${BUNDLE_NAME}/Contents/MacOS"
mkdir -p "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/bin"

cp "${BUILD_DIR}/BloodBrowserGUI" "${DIST_DIR}/${BUNDLE_NAME}/Contents/MacOS/BloodBrowserGUI"
cp "Info.plist" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Info.plist"

# 生成 macOS 原生 .icns 图标
if [ -f "Resources/AppIcon-1024.png" ] && command -v iconutil >/dev/null 2>&1; then
    echo "==> 正在生成极简应用图标 AppIcon.icns..."
    ICONSET="${DIST_DIR}/AppIcon.iconset"
    mkdir -p "${ICONSET}"
    for size in 16 32 128 256 512; do
        sips -z "${size}" "${size}" "Resources/AppIcon-1024.png" --out "${ICONSET}/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "${double}" "${double}" "Resources/AppIcon-1024.png" --out "${ICONSET}/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "${ICONSET}" -o "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon.icns"
    rm -rf "${ICONSET}"
fi

# 可选：若本机已安装 blood-browser，则一并内置进 App Bundle
if command -v blood-browser >/dev/null 2>&1; then
    echo "==> 检测到本机 blood-browser，正在内置进 App Bundle..."
    cp "$(command -v blood-browser)" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/bin/blood-browser"
    chmod +x "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/bin/blood-browser"
fi

echo "==> 3. 进行本地 Ad-hoc 签名..."
codesign --force --deep --sign - "${DIST_DIR}/${BUNDLE_NAME}"

echo "==> 4. 正在打包 ${DMG_NAME}..."
DMG_STAGING="${DIST_DIR}/dmg_root"
mkdir -p "${DMG_STAGING}"
cp -R "${DIST_DIR}/${BUNDLE_NAME}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${DMG_STAGING}" \
    -ov -format UDZO \
    "${DIST_DIR}/${DMG_NAME}"

rm -rf "${DMG_STAGING}"
echo "✅ 打包完成！输出文件："
echo "   - App: ${DIST_DIR}/${BUNDLE_NAME}"
echo "   - DMG: ${DIST_DIR}/${DMG_NAME}"
