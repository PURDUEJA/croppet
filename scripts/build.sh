#!/bin/bash
# Builds build/Croppet.app. Add --dmg to also make the file people download, such as build/Croppet-1.2.3-Installer.dmg.
# GIFs need a KLIPY key. It comes from KLIPY_KEY, or --ask-key asks for it and shows nothing as you paste.
# Releases are signed with the certificate in SIGNING_CERTIFICATE and SIGNING_PASSWORD. Without it, macOS treats each build as a new app.
# --keep-key: for development, reuses the key in the copy of Croppet that is already in /Applications.
# --keep-permission: for development, see below.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=1.4.0
ID=io.github.purdueja.croppet
APP=build/Croppet.app
DMG=build/Croppet-$VERSION-Installer.dmg

KEY=${KLIPY_KEY:-}
CERTIFICATE=${SIGNING_CERTIFICATE:-}
PASSWORD=${SIGNING_PASSWORD:-}
unset KLIPY_KEY SIGNING_CERTIFICATE SIGNING_PASSWORD  # No other program needs to see them.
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
if [[ -n "$CERTIFICATE" ]]; then
  # For GitHub's machines. The certificate goes into a keychain of its own, which is removed again.
  [[ -n "${GITHUB_ACTIONS:-}" ]] || { echo "Signing with the release certificate changes the keychain settings, so it only runs on GitHub." >&2; exit 1; }
  SAFE=$(mktemp -d)
  trap 'security list-keychains -d user -s login.keychain-db; security delete-keychain "$SAFE/croppet.keychain-db" 2>/dev/null || true; rm -rf "$SAFE"' EXIT
  base64 -d <<< "$CERTIFICATE" > "$SAFE/croppet.p12"
  security create-keychain -p "$PASSWORD" "$SAFE/croppet.keychain-db"
  security unlock-keychain -p "$PASSWORD" "$SAFE/croppet.keychain-db"
  security import "$SAFE/croppet.p12" -k "$SAFE/croppet.keychain-db" -P "$PASSWORD" -T /usr/bin/codesign > /dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$SAFE/croppet.keychain-db" > /dev/null
  security list-keychains -d user -s "$SAFE/croppet.keychain-db"  # codesign only looks in keychains on this list.
  # Picked by fingerprint, because a name also matches other certificates that contain it.
  FINGERPRINT=$(security find-identity -p codesigning "$SAFE/croppet.keychain-db" | grep -oE '[0-9A-F]{40}' | head -1)
  SIGN=(codesign --force --sign "$FINGERPRINT" --options runtime --identifier "$ID")
elif [[ " $* " == *" --keep-permission "* ]] && security find-identity -p codesigning | grep -q "\"$LOCAL\""; then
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
