#!/bin/bash
# Baut, verpackt und signiert eine Version für GitHub
set -e
cd "$(dirname "$0")"
source ./rootcheck.sh
NO_OPEN=1 bash build.sh
source ./glasnost.conf
V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Glasnost.app/Contents/Info.plist)
[ -n "$PUBLIC_KEY" ] || { echo "Zuerst: xcrun swift tools/keytool.swift init"; exit 1; }
ditto -c -k --keepParent Glasnost.app "Glasnost_$V.zip"
xcrun swift tools/keytool.swift sign "Glasnost_$V.zip"
if command -v gh >/dev/null && [ -n "$GITHUB_REPO" ]; then
  gh release create "v$V" "Glasnost_$V.zip" "Glasnost_$V.zip.sig" --repo "$GITHUB_REPO" --title "Glasnost $V" --notes ""
else
  echo "Auf GitHub ein Release mit Tag v$V anlegen und Glasnost_$V.zip samt .sig hochladen."
fi
