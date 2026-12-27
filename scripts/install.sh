#!/bin/bash
# Builds Croppet, puts it in /Applications and starts it. Options are passed to build.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

ID=io.github.purdueja.croppet
APP=build/Croppet.app
DEST=/Applications/Croppet.app

if [[ -e "$DEST" && "$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "$ID" ]]; then
  echo "A different app is already at $DEST. Move or rename it, then run this again." >&2
  exit 1
fi

scripts/build.sh "$@"

pkill -f "^$DEST/Contents/MacOS/Croppet" && sleep 1 || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
open "$DEST"
