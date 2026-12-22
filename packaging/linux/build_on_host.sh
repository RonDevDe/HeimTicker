#!/usr/bin/env bash
# Baut die Linux-Pakete direkt auf diesem Rechner, ohne Container (ab 0.7.0 V00-03).
# Empfohlen für das Fedora-RPM auf dem eigenen Rechner. Richtet bei Bedarf ein:
#   - Bau-Pakete (dnf bzw. apt, fragt nach dem sudo-Passwort),
#   - Flutter in ~/flutter aus dem offiziellen Release-Archiv.
# Alles wird in dist/build-<Version>.log mitgeschrieben.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
mkdir -p dist
LOG="$ROOT/dist/build-$VERSION.log"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1
echo "Protokoll: $LOG"
echo "Projekt:   $ROOT"

echo "== 1/5 Bau-Pakete prüfen"
if command -v dnf >/dev/null; then
  PKGS=(git curl unzip xz which clang cmake ninja-build pkgconf-pkg-config gtk3-devel xz-devel libstdc++-devel libsecret-devel
        rpm-build dpkg python3 file desktop-file-utils)
  MISSING=(); for p in "${PKGS[@]}"; do rpm -q "$p" >/dev/null 2>&1 || MISSING+=("$p"); done
  if ((${#MISSING[@]})); then echo "Installiere: ${MISSING[*]}"; sudo dnf install -y "${MISSING[@]}"; fi
elif command -v apt-get >/dev/null; then
  PKGS=(git curl unzip xz-utils clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev libsecret-1-dev
        dpkg-dev rpm python3 file desktop-file-utils)
  MISSING=(); for p in "${PKGS[@]}"; do dpkg -s "$p" >/dev/null 2>&1 || MISSING+=("$p"); done
  if ((${#MISSING[@]})); then echo "Installiere: ${MISSING[*]}"; sudo apt-get install -y "${MISSING[@]}"; fi
else
  echo "Weder dnf noch apt gefunden – Bau-Pakete bitte selbst installieren."
fi

echo "== 2/5 Flutter"
if ! command -v flutter >/dev/null; then
  if [ ! -x "$HOME/flutter/bin/flutter" ]; then packaging/linux/install_flutter.sh "$HOME/flutter"; fi
  export PATH="$HOME/flutter/bin:$PATH"
  grep -q 'flutter/bin' "$HOME/.bashrc" 2>/dev/null || echo 'export PATH="$HOME/flutter/bin:$PATH"' >> "$HOME/.bashrc"
fi
flutter --version

echo "== 3/5 Projekt vorbereiten"
tool/bootstrap.sh

# ab 0.9.0 (Z5): erst prüfen, dann bauen – Fehler aus Versionen, die nicht kompiliert wurden, fallen sofort auf.
# Überspringen nur bewusst mit SKIP_CHECKS=1.
echo "== 4/5 Prüfen (flutter analyze, flutter test)"
if [ "${SKIP_CHECKS:-0}" = "1" ]; then
  echo "Übersprungen (SKIP_CHECKS=1)."
else
  if ! flutter analyze --no-fatal-infos --no-fatal-warnings; then
    echo "✘ flutter analyze meldet Fehler – Bau abgebrochen. Ausgabe oben bzw. im Protokoll $LOG."
    exit 2
  fi
  if ! flutter test; then
    echo "✘ flutter test schlägt fehl – Bau abgebrochen. Ausgabe oben bzw. im Protokoll $LOG."
    exit 3
  fi
  echo "✔ Analyse und Tests in Ordnung."
fi
# Paketstände festhalten: pubspec.lock nach dem ersten erfolgreichen Bau ins Projekt übernehmen (Stabilität)
[ -f pubspec.lock ] && cp pubspec.lock "dist/pubspec-$VERSION.lock"

echo "== 5/5 Bauen und verpacken"
rm -f "dist/heimticker-$VERSION-"*.rpm "dist/heimticker_${VERSION}_"*.deb "dist/HeimTicker-$VERSION-"*.AppImage \
      "dist/heimticker-widget-$VERSION.plasmoid"
set +e
packaging/linux/build_all.sh
RC=$?
set -e

echo
RPM=$(ls "$ROOT"/dist/heimticker-"$VERSION"-*.rpm 2>/dev/null | head -1 || true)
DEB=$(ls "$ROOT"/dist/heimticker_"$VERSION"_*.deb 2>/dev/null | head -1 || true)
APP=$(ls "$ROOT"/dist/HeimTicker-"$VERSION"-*.AppImage 2>/dev/null | head -1 || true)
PLA=$(ls "$ROOT"/dist/heimticker-widget-"$VERSION".plasmoid 2>/dev/null | head -1 || true)
echo "Ergebnis in $ROOT/dist:"
for f in "RPM (Fedora):$RPM" "DEB (Mint/Ubuntu):$DEB" "AppImage:$APP" "KDE-Widget:$PLA"; do
  name=${f%%:*}; file=${f#*:}
  if [ -n "$file" ]; then echo "  ✔ $name  $file"; else echo "  ✘ $name  fehlt"; fi
done
echo
[ -n "$RPM" ] && echo "Fedora installieren:  sudo dnf install \"$RPM\""
[ -n "$DEB" ] && echo "Mint/Ubuntu:          sudo apt install \"$DEB\""
echo "Protokoll:            $LOG"
exit "$RC"
