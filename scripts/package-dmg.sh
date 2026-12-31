#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Packages the built arm64 app into a self-signed, drag-to-Applications DMG.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="dist/TNT Go Bridge.app"
IDENTITY_NAME="TNT Go Driver Local Signing"

if [[ ! -d "$APP" ]]; then
    echo "Build the app first: ./scripts/build.sh" >&2
    exit 1
fi

ARCHS="$(lipo -archs "$APP/Contents/MacOS/TNTGoDriver")"
if [[ "$ARCHS" != "arm64" ]]; then
    echo "Refusing to package: expected an arm64-only app, got: $ARCHS" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
OUT="dist/TNT-Go-Bridge-${VERSION}-arm64.dmg"
CHECKSUM="dist/SHA256SUMS.txt"
WORK_DMG="$PWD/dist/.TNT-Go-Bridge-${VERSION}-arm64.tmp.dmg"
DRIVER="$APP/Contents/Resources/TNTGoDriverAudio.driver"

if LC_ALL=C grep -R -a -q -E '/(Users|home)/[^/[:space:]]+' "$APP/Contents"; then
    echo "Refusing to package: app contains a local absolute path." >&2
    exit 1
fi
if [[ "$(lipo -archs "$DRIVER/Contents/MacOS/TNTGoDriverAudio")" != "arm64" ]]; then
    echo "Refusing to package: bundled audio driver is not arm64-only." >&2
    exit 1
fi
if ! codesign --verify --strict "$DRIVER" >/dev/null 2>&1; then
    echo "Refusing to package: bundled audio driver is not validly signed." >&2
    exit 1
fi
if ! codesign --verify --deep --strict "$APP" >/dev/null 2>&1; then
    echo "Refusing to package: app signature is not valid." >&2
    exit 1
fi

SIGN_IDENTITY="${TNTGO_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(security find-identity "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null \
        | sed -n "s/^ *[0-9]*) \([A-F0-9]\{40\}\) \"$IDENTITY_NAME\".*/\1/p" | head -1 || true)"
fi
if [[ -z "$SIGN_IDENTITY" ]]; then
    echo "No local signing identity found. Run ./scripts/setup-local-signing.sh first." >&2
    exit 1
fi

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/tntgo-dmg.XXXXXX")"
MOUNT_POINT="$STAGING/mount"
MOUNTED=0
cleanup() {
    if [[ "$MOUNTED" -eq 1 ]]; then
        for _ in 1 2 3; do
            hdiutil detach "$MOUNT_POINT" >/dev/null 2>&1 && break
            sleep 1
        done
    fi
    rm -rf "$STAGING"
    rm -f "$WORK_DMG"
}
trap cleanup EXIT

mkdir -p "$STAGING/volume" "$MOUNT_POINT"
ditto "$APP" "$STAGING/volume/TNT Go Bridge.app"
ln -s /Applications "$STAGING/volume/Applications"

cat > "$STAGING/volume/安装说明.txt" <<TXT
TNT Go Bridge（TNT Go 伴侣）安装说明
====================================

适用平台：Apple Silicon（arm64）Mac，macOS 13 或更高。不支持 Intel Mac。

安装
----
1. 把 “TNT Go Bridge.app” 拖到右侧的 Applications（应用程序）文件夹。
2. 从“应用程序”启动 TNT Go Bridge。应用只出现在菜单栏，不占用程序坞。
3. 在“系统设置 → 隐私与安全性”中授予“输入监控”和“辅助功能”权限。
4. 如需软件音量：打开菜单栏图标 → 设置 → 音频 → 安装虚拟声卡…（需要输入管理员密码）；
   系统音频服务重启后点击“启用软件音量”。

首次打开提示“无法验证开发者 / 无法检查是否包含恶意软件”怎么办
--------------------------------------------------------------
本应用使用项目本地自签名证书签名，没有经过 Apple 公证，因此 Gatekeeper
会阻止首次直接双击打开。请按以下步骤放行：

1. 在“应用程序”中双击“TNT Go Bridge.app”，等待系统出现拦截提示后关闭提示。
2. 打开“系统设置 → 隐私与安全性”，滚动到“安全性”区域，找到关于
   TNT Go Bridge 的提示，点击“仍要打开”，并按系统要求输入管理员密码
   或使用 Touch ID 确认。
3. 再次打开“TNT Go Bridge.app”。

如果系统提示应用“已损坏 / 无法打开”，只有在核对 SHA256SUMS.txt 且确认
文件来自本项目 Releases 页面后，才建议在终端清除下载隔离属性作为兜底：
  xattr -dr com.apple.quarantine "/Applications/TNT Go Bridge.app"

初始化完成后，应用只在本机运行，不联网、不上传数据。输入监控、辅助功能
等隐私权限仍需由你在系统设置中确认；系统不会绕过这些授权。

签名、源码与许可
----------------
本版本为 1.0.0，仅构建 Apple Silicon（arm64）。应用和 DMG 使用本地自签名
证书，并非 Apple Developer ID，也未经过 Apple 公证。
项目采用 GNU GPL v3.0（仅此版本）；源码与完整许可文本见：
https://github.com/MIANBIZHEJIHUA/tntgo-bridge/tree/v${VERSION}
请从该仓库的 Releases 页面下载，并使用 SHA256SUMS.txt 核对文件。

English quick guide
-------------------
Requires an Apple Silicon Mac running macOS 13 or later (Intel is not supported).
Drag TNT Go Bridge.app to Applications, then launch it. This build is signed
with a local self-signed certificate and is not notarized. If macOS blocks the
first launch, dismiss the alert, open System Settings > Privacy & Security,
scroll to Security, click "Open Anyway" for TNT Go Bridge, authenticate if
asked, then open the app again. Grant Input Monitoring and Accessibility when
prompted. For software volume, open the
menu bar icon > Settings > Audio, install the virtual audio driver (administrator
password required), then enable software volume.
Only if the checksum matches SHA256SUMS.txt and the file came from this
project's Releases page, the Terminal fallback is:
  xattr -dr com.apple.quarantine "/Applications/TNT Go Bridge.app"
Source, license, and checksums:
https://github.com/MIANBIZHEJIHUA/tntgo-bridge/tree/v${VERSION}
TXT

find "$STAGING/volume" -name .DS_Store -delete 2>/dev/null || true
xattr -cr "$STAGING/volume" 2>/dev/null || true

rm -f "$WORK_DMG"
hdiutil create \
    -volname "TNT Go Bridge ${VERSION}" \
    -srcfolder "$STAGING/volume" \
    -fs HFS+ \
    -format UDZO \
    -ov "$WORK_DMG" >/dev/null

# Sign the disk image with the same local self-signed certificate as the app.
codesign --force --sign "$SIGN_IDENTITY" "$WORK_DMG" >/dev/null
codesign --verify --verbose=2 "$WORK_DMG" >/dev/null
hdiutil verify "$WORK_DMG" >/dev/null

hdiutil attach "$WORK_DMG" -nobrowse -readonly -mountpoint "$MOUNT_POINT" >/dev/null
MOUNTED=1

MOUNTED_APP="$MOUNT_POINT/TNT Go Bridge.app"
if [[ ! -d "$MOUNTED_APP" || ! -L "$MOUNT_POINT/Applications" || ! -f "$MOUNT_POINT/安装说明.txt" ]]; then
    echo "DMG verification failed: expected payload is missing." >&2
    exit 1
fi
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$MOUNTED_APP/Contents/Info.plist")" != "$VERSION" ]]; then
    echo "DMG verification failed: version mismatch inside image." >&2
    exit 1
fi
if [[ "$(lipo -archs "$MOUNTED_APP/Contents/MacOS/TNTGoDriver")" != "arm64" ]]; then
    echo "DMG verification failed: app is not arm64-only." >&2
    exit 1
fi
if [[ "$(lipo -archs "$MOUNTED_APP/Contents/Resources/TNTGoDriverAudio.driver/Contents/MacOS/TNTGoDriverAudio")" != "arm64" ]]; then
    echo "DMG verification failed: audio driver is not arm64-only." >&2
    exit 1
fi
if LC_ALL=C grep -R -a -q -E '/(Users|home)/[^/[:space:]]+' "$MOUNTED_APP/Contents"; then
    echo "DMG verification failed: app payload contains a local absolute path." >&2
    exit 1
fi
codesign --verify --deep --strict "$MOUNTED_APP"
codesign --verify --strict "$MOUNTED_APP/Contents/Resources/TNTGoDriverAudio.driver"

hdiutil detach "$MOUNT_POINT" >/dev/null
MOUNTED=0

mv -f "$WORK_DMG" "$OUT"
(
    cd dist
    shasum -a 256 "$(basename "$OUT")" > "$(basename "$CHECKSUM").tmp"
    mv -f "$(basename "$CHECKSUM").tmp" "$(basename "$CHECKSUM")"
)

echo "Built: $OUT"
echo "Checksum file: $CHECKSUM"
cat "$CHECKSUM"
