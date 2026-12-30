#!/bin/bash
# Builds BigBrother.app, moves it to ~/Applications, and starts it on first install or if it was running.
# With --no-install it stays in build/ for a look; delete it afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/installed-app.sh
if [[ "${1:-}" != --no-install ]]; then check_app; fi
swift build -c release --product BigBrother
swift build -c release --product bigbrother-helper
BIN="$(swift build -c release --show-bin-path)"
APP=build/BigBrother.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/BigBrother" "$BIN/bigbrother-helper" "$APP/Contents/MacOS/"
cp scripts/install-helper.sh scripts/uninstall-helper.sh "$APP/Contents/Resources/"
rm -rf build/AppIcon.iconset
"$BIN/BigBrother" --render-app-icon build/AppIcon.iconset
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" build/AppIcon.iconset
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.pislop.bigbrother</string>
<key>CFBundleName</key><string>Big Brother</string>
<key>CFBundleExecutable</key><string>BigBrother</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP/Contents/MacOS/bigbrother-helper"
codesign --force --sign - "$APP"
if [[ "${1:-}" == --no-install ]]; then echo "Built $PWD/$APP"; exit 0; fi

stop_app
mkdir -p "$HOME/Applications"
# Moved, not copied: with a second copy in build/, macOS can open that one at login, next to the installed one.
rm -rf "$DEST"; mv "$APP" "$DEST"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$PWD/$APP" >/dev/null 2>&1 || true
"$LSREGISTER" -f "$DEST"
if [[ $START != no ]]; then open "$DEST"; fi
echo "Installed $DEST"
