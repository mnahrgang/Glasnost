# Wird von build.sh und installer.sh eingebunden. Als root gestartet, bauen wir
# als angemeldeter Benutzer weiter, damit App und Dateien die richtigen Rechte haben.
DIR="$(pwd)"  # das aufrufende Skript steht bereits im richtigen Ordner
if [ "$(id -u)" -eq 0 ]; then
  U="${SUDO_USER:-}"
  if [ -z "$U" ] || [ "$U" = "root" ]; then U="$(stat -f %Su /dev/console)"; fi
  if [ "$U" != "root" ]; then
    echo "Als root gestartet: baue mit den Rechten von \"$U\" weiter."
    H="$(dscl . -read "/Users/$U" NFSHomeDirectory | awk '{print $2}')"
    # Reste früherer Root-Läufe bereinigen
    killall Glasnost WeltNetz 2>/dev/null || true
    chown -R "$U" "$DIR"
    for d in "$H/Library/Logs/Glasnost" "$H/Library/Application Support/Glasnost" "$H/Library/Preferences/local.weltnetz.plist"; do
      if [ -e "$d" ]; then chown -R "$U" "$d"; fi
    done
    if ! sudo -u "$U" test -r "$DIR/build.sh"; then
      echo "Fehler: \"$U\" darf diesen Ordner nicht lesen. Bitte z. B. nach $H/Downloads verschieben."; exit 1
    fi
    exec launchctl asuser "$(id -u "$U")" sudo -u "$U" -H env NO_OPEN="${NO_OPEN:-}" bash "$DIR/$(basename "$0")"
  fi
fi
if [ ! -w "$DIR" ] || [ -n "$(find "$DIR" ! -user "$(id -un)" -print -quit)" ]; then
  echo "Fehler: Im Ordner liegen Dateien eines anderen Benutzers. Einmal mit 'sudo bash $(basename "$0")' starten."; exit 1
fi
if ! xcrun swiftc --version >/dev/null 2>&1; then
  echo "Fehler: Swift fehlt oder die Lizenz ist offen. Bitte 'xcode-select --install' ausführen"
  echo "(bei installiertem Xcode: 'sudo xcodebuild -license accept')."; exit 1
fi
