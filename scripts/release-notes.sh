#!/bin/bash
# Prints the notes for a release: scripts/release-notes.sh v1.2.3
# Lists the features and fixes committed since the version before. Leaves out the website and other work on the project.
set -euo pipefail
cd "$(dirname "$0")/.."

TAG=$1
NAME=Croppet-${TAG#v}-Installer
REPO=https://github.com/PURDUEJA/croppet
PREVIOUS=$(git describe --tags --abbrev=0 --match 'v*' "$TAG^" 2>/dev/null || true)

# Turns "feat(text): wrap long lines" into "- **Text:** wrap long lines", under a heading.
list() {
  git log --reverse --no-merges --format=%s "${PREVIOUS:+$PREVIOUS..}$TAG" | awk -v types="$1" -v heading="$2" '
    match($0, "^(" types ")(\\([^)]*\\))?!?: ") {
      kind = substr($0, 1, RLENGTH); text = substr($0, RLENGTH + 1); scope = ""
      if (match(kind, /\([^)]*\)/)) scope = substr(kind, RSTART + 1, RLENGTH - 2)
      if (scope ~ /^(website|readme|download|release|test|tests|ci)$/) next
      if (!found++) print "## " heading "\n"
      if (scope == "") print "- " toupper(substr(text, 1, 1)) substr(text, 2)
      else print "- **" toupper(substr(scope, 1, 1)) substr(scope, 2) ":** " text
    }
    END { if (found) print "" }'
}

list feat New
list 'fix|perf' Fixed
echo "Download \`$NAME.msi\` for Windows or \`$NAME.dmg\` for Mac. [How to install](https://purdueja.github.io/croppet/#install)"
if [[ -n "$PREVIOUS" ]]; then
  echo
  echo "**Full changelog**: $REPO/compare/$PREVIOUS...$TAG"
fi
