#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Requires the app to be installed and already granted Input Monitoring +
# Accessibility. Runs the app's hidden --self-test mode and prints its report.
set -euo pipefail

APP="/Applications/TNT Go Bridge.app"
if [[ ! -d "$APP" ]]; then
    APP="$HOME/Applications/TNT Go Bridge.app"
fi
if [[ ! -d "$APP" ]]; then
    echo "Install the app first: ./scripts/install.sh" >&2
    exit 1
fi

OUT="$(mktemp -t tntgo-selftest)"
open -n -W --stdout "$OUT" --stderr /dev/null "$APP" --args --self-test || true
cat "$OUT"
if ! grep -q 'RESULT pass=.* fail=0' "$OUT"; then
    echo "SELF-TEST FAILED" >&2
    rm -f "$OUT"
    exit 1
fi
rm -f "$OUT"
