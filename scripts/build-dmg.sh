#!/bin/bash
# Builds build/MXPulse.dmg: the app and a shortcut to Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R build/MXPulse.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f build/MXPulse.dmg
hdiutil create -volname "MX Pulse" -srcfolder "$STAGE" -ov -format UDZO build/MXPulse.dmg > /dev/null
hdiutil verify build/MXPulse.dmg > /dev/null 2>&1
echo "Built build/MXPulse.dmg"
