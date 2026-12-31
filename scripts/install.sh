#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Installs the already-built app into the user's Applications folder (or the
# system folder when writable), removes quarantine, and launches it.
set -euo pipefail
cd "$(dirname "$0")/.."

SOURCE="$PWD/dist/TNT Go Bridge.app"
if [[ ! -d "$SOURCE" ]]; then
    echo "Build the app first: ./scripts/build.sh" >&2
    exit 1
fi

if [[ -w /Applications ]]; then
    DEST_DIR="/Applications"
else
    DEST_DIR="$HOME/Applications"
    mkdir -p "$DEST_DIR"
fi
DEST="$DEST_DIR/TNT Go Bridge.app"

echo "Installing to: $DEST"
# Ask the running app to quit first so it can restore the physical audio output.
/usr/bin/osascript -e 'tell application id "com.tntgo.macdriver" to quit' >/dev/null 2>&1 || true
sleep 0.7
pkill -x TNTGoDriver >/dev/null 2>&1 || true
sleep 0.2
rm -rf "$DEST"
ditto "$SOURCE" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
# Clean up the previous product name after a successful install so Launch
# Services and Spotlight do not keep a duplicate app bundle.
rm -rf "/Applications/TNT Go Driver.app" "$HOME/Applications/TNT Go Driver.app"
open "$DEST"
echo "Launched. Grant Input Monitoring and Accessibility when prompted."
