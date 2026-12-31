#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Builds the GPLv3 BlackHole-derived arm64 virtual output driver bundled with the app.
# Signing is done by scripts/build.sh after compilation and before app bundling.
set -euo pipefail
cd "$(dirname "$0")/.."

DRIVER="dist/TNTGoDriverAudio.driver"
rm -rf "$DRIVER"
mkdir -p "$DRIVER/Contents/MacOS" "$DRIVER/Contents/Resources"

xcrun clang \
    -bundle -fPIC -O2 -Wall -Wno-format-extra-args \
    -mmacosx-version-min=13.0 \
    -arch arm64 \
    -DDEBUG=0 -include Vendor/BlackHole/Config.h \
    -ISources/TNTGoAudio/include \
    Vendor/BlackHole/BlackHole.c \
    Sources/TNTGoAudio/TNTGoAudioRing.c \
    -framework CoreAudio -framework CoreFoundation -framework Accelerate \
    -o "$DRIVER/Contents/MacOS/TNTGoDriverAudio"

cp Vendor/BlackHole/Info.plist "$DRIVER/Contents/Info.plist"
cp LICENSES/BlackHole-GPLv3.txt "$DRIVER/Contents/Resources/LICENSE"
plutil -lint "$DRIVER/Contents/Info.plist" >/dev/null
echo "Built: $PWD/$DRIVER"
