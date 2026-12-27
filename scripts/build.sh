#!/bin/bash
# Builds build/Marquee.app. Add --dmg to also make build/Marquee.dmg, the file people download.
# --keep-permission: for development, see below.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=0.2.0
ID=io.github.purdueja.marquee
APP=build/Marquee.app

swift build -c release --scratch-path .build/app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns LICENSE "$APP/Contents/Resources/"
cp "$(swift build -c release --scratch-path .build/app --show-bin-path)/Marquee" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>Marquee</string>
<key>CFBundleExecutable</key><string>Marquee</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST

strip -S "$APP/Contents/MacOS/Marquee"  # Debug info holds the builder's folder paths.

# The hardened runtime stops other programs loading code into Marquee to borrow its Screen Recording permission.
SIGN=(codesign --force --sign - --options runtime --identifier "$ID")
if [[ " $* " == *" --keep-permission "* ]]; then
  # shortcut: identified by name only, so rebuilding keeps the Screen Recording permission, but so could any
  # other app on this Mac that claims the same name. For development; use a Developer ID to distribute the app.
  SIGN+=(-r="designated => identifier \"$ID\"")
fi
"${SIGN[@]}" "$APP"

if [[ " $* " == *" --dmg "* ]]; then
  rm -rf build/dmg build/Marquee.dmg
  mkdir build/dmg
  cp -R "$APP" build/dmg/
  ln -s /Applications build/dmg/Applications
  hdiutil create -quiet -volname Marquee -srcfolder build/dmg -format UDZO build/Marquee.dmg
  rm -rf build/dmg
fi
