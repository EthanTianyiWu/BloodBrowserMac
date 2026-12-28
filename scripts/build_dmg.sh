#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Hydrogen"
BUNDLE_NAME="${APP_NAME}.app"
# 动态读取版本号：优先使用 GitHub Actions tag (如 v2.9.0)，否则读取 Info.plist
if [ -n "${GITHUB_REF_NAME:-}" ]; then
  APP_VERSION="${GITHUB_REF_NAME}"
else
  PLIST_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist 2>/dev/null || echo "2.9.0")
  APP_VERSION="v${PLIST_VER}"
fi
DMG_NAME="${APP_NAME}-${APP_VERSION}-arm64.dmg"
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

build_icns() {
    local src_png="$1"
    local out_icns="$2"
    if [ -f "${src_png}" ] && command -v iconutil >/dev/null 2>&1; then
        local iconset="${DIST_DIR}/tmp_iconset_$$.iconset"
        mkdir -p "${iconset}"
        for size in 16 32 128 256 512; do
            sips -z "${size}" "${size}" "${src_png}" --out "${iconset}/icon_${size}x${size}.png" >/dev/null
            local double=$((size * 2))
            sips -z "${double}" "${double}" "${src_png}" --out "${iconset}/icon_${size}x${size}@2x.png" >/dev/null
        done
        iconutil -c icns "${iconset}" -o "${out_icns}"
        rm -rf "${iconset}"
    fi
}

echo "==> 正在生成浅色 / 深色双版本应用图标..."
build_icns "Resources/AppIcon-Light-1024.png" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Light.icns"
build_icns "Resources/AppIcon-Dark-1024.png" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Dark.icns"

# 默认 Finder 图标使用浅色版，运行后由 AppearanceIconManager 随系统浅色/深色模式实时切换
if [ -f "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Light.icns" ]; then
    cp "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Light.icns" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon.icns"
elif [ -f "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Dark.icns" ]; then
    cp "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Dark.icns" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon.icns"
fi

# 同时拷贝原始 PNG 作为运行时回退
[ -f "Resources/AppIcon-Light-1024.png" ] && cp "Resources/AppIcon-Light-1024.png" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Light-1024.png"
[ -f "Resources/AppIcon-Dark-1024.png" ] && cp "Resources/AppIcon-Dark-1024.png" "${DIST_DIR}/${BUNDLE_NAME}/Contents/Resources/AppIcon-Dark-1024.png"

# 可选：若本机已安装 blood-browser 内核，则一并内置进 App Bundle
if command -v blood-browser >/dev/null 2>&1; then
    echo "==> 检测到本机 blood-browser 内核，正在内置进 App Bundle..."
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
