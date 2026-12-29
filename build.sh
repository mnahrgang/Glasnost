#!/bin/bash
set -e
cd "$(dirname "$0")"
source ./rootcheck.sh
A=Glasnost.app/Contents
mkdir -p $A/MacOS $A/Resources
cp alarm.wav world.geojson cities.geojson $A/Resources/
# Offline-Ortung: DB-IP Lite (CC BY 4.0), aktueller Monat, sonst Vormonat
for n in city asn; do
  if [ ! -f $n.mmdb ]; then
    for m in $(date +%Y-%m) $(date -v1d -v-1m +%Y-%m); do
      curl -fL "https://download.db-ip.com/free/dbip-$n-lite-$m.mmdb.gz" -o $n.gz && break
    done
    [ -s $n.gz ] || { echo "Fehler: Download der IP-Datenbank fehlgeschlagen. Internetverbindung prüfen."; exit 1; }
    gunzip -c $n.gz > $n.tmp && mv $n.tmp $n.mmdb && rm $n.gz
  fi
  cp $n.mmdb $A/Resources/
done
source ./glasnost.conf
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Glasnost</string>
<key>CFBundleIdentifier</key><string>local.weltnetz</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundleShortVersionString</key><string>0.9l</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>GlasnostRepo</key><string>$GITHUB_REPO</string>
<key>GlasnostShop</key><string>$SHOP_URL</string>
<key>GlasnostPublicKey</key><string>$PUBLIC_KEY</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
xcrun swiftc -O -target $(uname -m)-apple-macos13.0 main.swift extra.swift settings.swift license.swift -o $A/MacOS/Glasnost
# App-Icon in allen Größen erzeugen
I=icon.iconset; mkdir -p $I
for s in 16 32 128 256 512; do
  sips -z $s $s icon.png --out $I/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) icon.png --out $I/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $I -o $A/Resources/AppIcon.icns && rm -r $I
codesign --force -s - Glasnost.app
if [ -z "$NO_OPEN" ]; then
killall WeltNetz 2>/dev/null || true
killall Glasnost 2>/dev/null && sleep 1 || true
touch Glasnost.app
open Glasnost.app
echo "Fertig: Glasnost läuft."
fi
