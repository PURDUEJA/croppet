#!/bin/bash
# Builds Marquee, puts it in /Applications and starts it.
# --keep-permission: for development, see below.
set -euo pipefail
cd "$(dirname "$0")/.."

ID=io.github.purdueja.marquee
APP=build/Marquee.app
DEST=/Applications/Marquee.app

if [[ -e "$DEST" && "$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "$ID" ]]; then
  echo "A different app is already at $DEST. Move or rename it, then run this again." >&2
  exit 1
fi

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

SIGN=(codesign --force --sign - --identifier "$ID")
if [[ "${1:-}" == --keep-permission ]]; then
  # shortcut: identified by name only, so rebuilding keeps the Screen Recording permission, but so could any
  # other app on this Mac that claims the same name. For development; use a Developer ID to distribute the app.
  SIGN+=(-r="designated => identifier \"$ID\"")
fi
"${SIGN[@]}" "$APP"

pkill -f "^$DEST/Contents/MacOS/Marquee" && sleep 1 || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
open "$DEST"
