#!/bin/bash
# Builds build/CameraProbe.app, the tool used to check that blocking works.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product camera-probe
APP=build/CameraProbe.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/camera-probe" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.pislop.bigbrother.camera-probe</string>
<key>CFBundleName</key><string>CameraProbe</string>
<key>CFBundleExecutable</key><string>camera-probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSCameraUsageDescription</key><string>Counts camera frames to check that Big Brother's block works. Nothing is saved.</string>
</dict></plist>
P
codesign --force --sign - "$APP"
