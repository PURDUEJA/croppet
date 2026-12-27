#!/bin/bash
# Builds build/Croppet.app. Add --dmg to also make the file people download, such as build/Croppet-1.2.3-Installer.dmg.
# --keep-permission: for development, see below.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=0.8.0
ID=io.github.purdueja.croppet
APP=build/Croppet.app
DMG=build/Croppet-$VERSION-Installer.dmg

swift build -c release --scratch-path .build/app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns LICENSE "$APP/Contents/Resources/"
cp "$(swift build -c release --scratch-path .build/app --show-bin-path)/Croppet" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>Croppet</string>
<key>CFBundleExecutable</key><string>Croppet</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST

strip -S "$APP/Contents/MacOS/Croppet"  # Debug info holds the builder's folder paths.

# The hardened runtime stops other programs loading code into Croppet to borrow its Screen Recording permission.
SIGN=(codesign --force --sign - --options runtime --identifier "$ID")
if [[ " $* " == *" --keep-permission "* ]]; then
  # shortcut: identified by name only, so rebuilding keeps the Screen Recording permission, but so could any
  # other app on this Mac that claims the same name. For development; use a Developer ID to distribute the app.
  SIGN+=(-r="designated => identifier \"$ID\"")
fi
"${SIGN[@]}" "$APP"

if [[ " $* " == *" --dmg "* ]]; then
  rm -rf build/dmg build/Croppet*.dmg
  mkdir build/dmg
  cp -R "$APP" build/dmg/
  ln -s /Applications build/dmg/Applications
  hdiutil create -quiet -volname Croppet -srcfolder build/dmg -format UDZO "$DMG"
  rm -rf build/dmg
fi
