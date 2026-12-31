#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Removes the driver app, its settings and its local logs. The local signing
# certificate is intentionally left in Keychain unless --remove-signing is used.
set -euo pipefail

/usr/bin/osascript -e 'tell application id "com.tntgo.macdriver" to quit' >/dev/null 2>&1 || true
sleep 0.7
pkill -x TNTGoDriver >/dev/null 2>&1 || true
sleep 0.2
rm -rf "/Applications/TNT Go Bridge.app" "$HOME/Applications/TNT Go Bridge.app"
rm -rf "/Applications/TNT Go Driver.app" "$HOME/Applications/TNT Go Driver.app"
rm -rf "$HOME/Library/Logs/TNTGoDriver"
defaults delete com.tntgo.macdriver >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Application Support/TNTGoDriver"

AUDIO_DRIVER="/Library/Audio/Plug-Ins/HAL/TNTGoDriverAudio.driver"
AUDIO_DRIVER_REMOVED=0
if [[ -d "$AUDIO_DRIVER" ]]; then
    echo "Removing the TNT Go software-volume audio driver (administrator authorization required)…"
    if /usr/bin/osascript -e "do shell script \"/bin/rm -rf '$AUDIO_DRIVER' && /usr/bin/killall coreaudiod\" with administrator privileges" >/dev/null 2>&1; then
        AUDIO_DRIVER_REMOVED=1
    fi
fi

if [[ "${1:-}" == "--remove-signing" ]]; then
    security delete-certificate -c "TNT Go Driver Local Signing" \
        "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1 || true
    echo "Removed app, logs, settings and local signing certificate."
else
    echo "Removed app, logs and settings. Local signing certificate kept."
fi
if [[ "$AUDIO_DRIVER_REMOVED" -eq 1 ]]; then
    echo "Removed the TNT Go virtual audio driver."
elif [[ -d "$AUDIO_DRIVER" ]]; then
    echo "Virtual audio driver still installed at: $AUDIO_DRIVER"
    echo "Remove it with administrator privileges if it is no longer needed."
fi
echo "If TNT Go Bridge still appears in Privacy & Security lists, select it and press minus."
