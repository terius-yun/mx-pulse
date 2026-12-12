#!/bin/bash
# Draws the README's pictures into assets/: the icon and the settings window's tabs, in English
# and Korean. The app shows made-up settings for this and does not touch the mouse.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh
mkdir -p assets
swift scripts/make-icon.swift assets/icon.png
MXPULSE_SNAPSHOT="$PWD/assets" build/MXPulse.app/Contents/MacOS/MXPulse
echo "Wrote assets/"
