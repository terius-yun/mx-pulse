#!/bin/bash
# Builds build/MXPulse.app from the Swift package (no Xcode project).
set -euo pipefail
cd "$(dirname "$0")/.."

# Universal, so the same app runs on Apple silicon and Intel Macs.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"
APP=build/MXPulse.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MXPulse" "$APP/Contents/MacOS/MXPulse"
# The icon is drawn by scripts/make-icon.swift and kept in the repository.
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>app.mxpulse.MXPulse</string>
    <key>CFBundleName</key><string>MX Pulse</string>
    <key>CFBundleDisplayName</key><string>MX Pulse</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleExecutable</key><string>MXPulse</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# There is no signing certificate, so the app is ad-hoc signed. An ad-hoc signature is normally
# identified by the hash of the binary, which changes with every build, and macOS would then treat
# each build as a new app and ask for Input Monitoring again. Naming the app by its identifier
# instead keeps the permission across builds.
codesign --force --sign - -r='designated => identifier "app.mxpulse.MXPulse"' "$APP"
echo "Built $APP"
