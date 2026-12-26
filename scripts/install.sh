#!/bin/bash
# Builds Marquee, puts it in /Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")/.."

ID=io.github.purdueja.marquee
APP=build/Marquee.app

swift build -c release --scratch-path .build/app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp "$(swift build -c release --scratch-path .build/app --show-bin-path)/Marquee" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>Marquee</string>
<key>CFBundleExecutable</key><string>Marquee</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST

# shortcut: identified by name only, so macOS keeps the Screen Recording permission across rebuilds;
# switch to a Developer ID certificate before giving the app to anyone else.
codesign --force --sign - --identifier "$ID" -r="designated => identifier \"$ID\"" "$APP"

pkill -x Marquee && sleep 1 || true
rm -rf /Applications/Marquee.app
cp -R "$APP" /Applications/
open /Applications/Marquee.app
