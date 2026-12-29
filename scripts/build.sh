#!/bin/bash
# Builds build/Croppet.app. Add --dmg to also make the file people download, such as build/Croppet-1.2.3-Installer.dmg.
# GIFs need a KLIPY key. It comes from KLIPY_KEY, or --ask-key asks for it and shows nothing as you paste.
# --keep-key: for development, reuses the key in the copy of Croppet that is already in /Applications.
# --keep-permission: for development, see below.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=1.2.0
ID=io.github.purdueja.croppet
APP=build/Croppet.app
DMG=build/Croppet-$VERSION-Installer.dmg

KEY=${KLIPY_KEY:-}
unset KLIPY_KEY  # No other program needs to see it.
if [[ " $* " == *" --ask-key "* ]]; then
  read -rsp "Paste the KLIPY key, then press Return: " KEY && echo
fi

swift build -c release --scratch-path .build/app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns Resources/PoweredByKlipy.svg LICENSE "$APP/Contents/Resources/"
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

# The key is mixed with random bytes, so that searching the app's files does not find it. GifClient puts it back together.
if [[ -n "$KEY" ]]; then
  printf %s "$KEY" | perl -e '
    binmode STDOUT; local $/; my $key = <STDIN>; $key =~ s/\A\s+|\s+\z//g;
    $key =~ /\A[A-Za-z0-9_-]+\z/ or die "That does not look like a KLIPY key.\n";
    open my $file, "<:raw", "/dev/urandom" or die; read $file, my $random, length $key; print $random, $random ^ $key;
  ' > "$APP/Contents/Resources/gifs.bin"
elif [[ " $* " == *" --keep-key "* ]]; then
  cp /Applications/Croppet.app/Contents/Resources/gifs.bin "$APP/Contents/Resources/"
else
  echo "No KLIPY key, so this copy has no GIFs." >&2
fi

strip -S "$APP/Contents/MacOS/Croppet"  # Debug info holds the builder's folder paths.

# The hardened runtime stops other programs loading code into Croppet to borrow its Screen Recording permission.
SIGN=(codesign --force --sign - --options runtime --identifier "$ID")
LOCAL="Croppet local testing"  # A self-signed certificate, if this Mac's keychain has one with this name.
if [[ " $* " == *" --keep-permission "* ]] && security find-identity -p codesigning | grep -q "\"$LOCAL\""; then
  SIGN=(codesign --force --sign "$LOCAL" --options runtime --identifier "$ID")
elif [[ " $* " == *" --keep-permission "* ]]; then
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
