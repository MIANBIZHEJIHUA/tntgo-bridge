#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Builds, tests, bundles and locally signs "TNT Go Bridge.app".
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.0.0"
BUILD_NUMBER="1"
BUNDLE_ID="com.tntgo.macdriver"
APP_NAME="TNT Go Bridge"
APP="dist/$APP_NAME.app"
IDENTITY_NAME="TNT Go Driver Local Signing"

SKIP_TESTS=0
for arg in "$@"; do
    case "$arg" in
        --skip-tests) SKIP_TESTS=1 ;;
        --setup-signing) "$PWD/scripts/setup-local-signing.sh" ;;
        *) echo "Unknown argument: $arg" >&2; exit 2 ;;
    esac
done

if [[ "$SKIP_TESTS" -eq 0 ]]; then
    echo "== Running unit tests =="
    swift test
fi

echo "== Building release binary =="
# -gnone avoids dsymutil, which can stall indefinitely with Command Line Tools
# only installations (no full Xcode).
swift build -c release --product TNTGoDriver -Xswiftc -gnone
BIN_DIR="$(swift build -c release --show-bin-path -Xswiftc -gnone)"
./scripts/build-audio-driver.sh

SIGN_IDENTITY="${TNTGO_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(security find-identity "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null \
        | sed -n "s/^ *[0-9]*) \([A-F0-9]\{40\}\) \"$IDENTITY_NAME\".*/\1/p" | head -1 || true)"
fi
if [[ -n "$SIGN_IDENTITY" ]]; then
    codesign --force --sign "$SIGN_IDENTITY" "$PWD/dist/TNTGoDriverAudio.driver" >/dev/null
    echo "Signed audio driver with local identity: $IDENTITY_NAME"
else
    echo "⚠ No local signing identity found; using ad-hoc signatures."
    echo "  Run scripts/setup-local-signing.sh once, then rebuild, so macOS keeps permissions across rebuilds."
    codesign --force --sign - "$PWD/dist/TNTGoDriverAudio.driver" >/dev/null
fi
codesign --verify --strict "$PWD/dist/TNTGoDriverAudio.driver"

rm -rf "$APP"
rm -rf "dist/TNT Go Driver.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/TNTGoDriver" "$APP/Contents/MacOS/TNTGoDriver"
# Swift's job/server debug maps embed absolute source and object paths, even
# with -gnone. Strip debug symbols before signing so shared builds cannot reveal
# a local user name or workspace layout.
/usr/bin/strip -S "$APP/Contents/MacOS/TNTGoDriver"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
cp Resources/TNTGoMenuBarTemplate.png "$APP/Contents/Resources/TNTGoMenuBarTemplate.png"
cp Resources/TNTGoMenuBarTemplate@2x.png "$APP/Contents/Resources/TNTGoMenuBarTemplate@2x.png"
ditto "$PWD/dist/TNTGoDriverAudio.driver" "$APP/Contents/Resources/TNTGoDriverAudio.driver"
mkdir -p "$APP/Contents/Resources/Licenses"
cp LICENSES/* "$APP/Contents/Resources/Licenses/"
cp LICENSE "$APP/Contents/Resources/Licenses/GPL-3.0.txt"
cp NOTICE "$APP/Contents/Resources/Licenses/NOTICE.txt"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md"
for locale in en zh-Hans; do
    if [[ -d "Resources/$locale.lproj" ]]; then
        cp -R "Resources/$locale.lproj" "$APP/Contents/Resources/"
    fi
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>TNT Go Bridge</string>
    <key>CFBundleName</key><string>TNT Go Bridge</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleExecutable</key><string>TNTGoDriver</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSInputMonitoringUsageDescription</key><string>Read raw reports from the TNT Go keyboard, touchpad and touchscreen interfaces for voice-key mapping, the trackpad, screen touch and the floating keyboard.</string>
    <key>NSAccessibilityUsageDescription</key><string>Send voice-key, pointer, trackpad, screen touch, floating keyboard and volume-control input events.</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 TNT Go Bridge contributors. GPL-3.0-only.</string>
</dict>
</plist>
PLIST

if [[ -f Resources/AppIcon.icns ]]; then
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null
fi
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Fail closed if a build somehow still embeds a local home-directory path.
if LC_ALL=C grep -R -a -q -E '/(Users|home)/[^/[:space:]]+' "$APP/Contents"; then
    echo "Error: built app contains a local absolute path; refusing to package." >&2
    exit 1
fi

if [[ -z "$SIGN_IDENTITY" ]]; then
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP" >/dev/null
else
    codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP" >/dev/null
    echo "Signed with local identity: $IDENTITY_NAME"
fi
codesign --verify --deep --strict "$APP"
codesign --verify --strict "$APP/Contents/Resources/TNTGoDriverAudio.driver"

echo "Built: $PWD/$APP"
codesign -dvv "$APP" 2>&1 | grep -E 'Identifier=|Authority=|CDHash=|Signature=' | head -6 || true
