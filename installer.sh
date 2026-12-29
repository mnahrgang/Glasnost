#!/bin/bash
# Erzeugt Glasnost-<Version>.pkg (Installationsassistent) und .dmg (Ziehen nach "Programme")
set -e
cd "$(dirname "$0")"
source ./rootcheck.sh
NO_OPEN=1 bash build.sh
V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Glasnost.app/Contents/Info.plist)
rm -rf stage && mkdir -p stage/root
cp -R Glasnost.app stage/root/
# Immer nach /Programme installieren, nicht über eine andere Kopie auf der Platte
pkgbuild --analyze --root stage/root stage/component.plist >/dev/null
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" stage/component.plist
pkgbuild --root stage/root --component-plist stage/component.plist --identifier local.weltnetz.pkg \
  --version "$V" --install-location /Applications "Glasnost_$V.pkg"
mkdir stage/dmg && cp -R Glasnost.app stage/dmg/ && ln -s /Applications stage/dmg/Programme
hdiutil create -volname "Glasnost $V" -srcfolder stage/dmg -ov -format UDZO "Glasnost_$V.dmg"
rm -rf stage Glasnost.app
open -R "Glasnost_$V.pkg"
echo "Fertig: Glasnost_$V.pkg und Glasnost_$V.dmg"
