#!/usr/bin/env bash
# Baut DEB, RPM, AppImage und Plasmoid in einem Ubuntu-22.04-Container – auf jedem Linux mit Podman
# oder Docker (Fedora: Podman ist vorinstalliert; Mint/Ubuntu: sudo apt install podman). Ab 0.5.1.
# Der Projektordner bleibt unverändert; nur dist/ bekommt die fertigen Pakete.
set -euo pipefail
cd "$(dirname "$0")/../.."
ENGINE=${CONTAINER_ENGINE:-$(command -v podman || command -v docker || true)}
[ -n "$ENGINE" ] || { echo "Podman oder Docker fehlt:  Fedora: sudo dnf install podman · Mint/Ubuntu: sudo apt install podman"; exit 1; }
IMAGE=heimticker-build:22.04-v2   # v2: Flutter aus Release-Archiv

VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
mkdir -p dist
LOG="$PWD/dist/build-$VERSION.log"
: > "$LOG"
echo "Protokoll: $LOG"

echo "== Build-Image ($ENGINE) – beim ersten Mal 10–20 Minuten" | tee -a "$LOG"
set +e
"$ENGINE" build -t "$IMAGE" -f packaging/linux/Containerfile packaging/linux 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[0]}
set -e
if [ "$RC" -ne 0 ]; then
  echo
  echo "FEHLER beim Erstellen des Build-Images. Letzte Zeilen:"
  tail -n 30 "$LOG"
  echo
  echo "Vollständiges Protokoll: $LOG"
  echo "Alternative ohne Container (nur Fedora-RPM): packaging/linux/build_on_host.sh"
  exit 1
fi

USEROPT=()
if [[ "$(basename "$ENGINE")" == podman* ]]; then USEROPT=(--userns=keep-id); else USEROPT=(--user "$(id -u):$(id -g)"); fi
mkdir -p dist
# ab 0.7.0: alte Pakete derselben Version entfernen, damit nichts Veraltetes gefunden wird
rm -f "dist/heimticker-$VERSION-"*.rpm "dist/heimticker_${VERSION}_"*.deb "dist/HeimTicker-$VERSION-"*.AppImage \
      "dist/heimticker-widget-$VERSION.plasmoid"

echo "== Bauen (Protokoll: $LOG)"
set +e
"$ENGINE" run --rm "${USEROPT[@]}" -e HOME=/tmp/home -v "$PWD":/src:Z "$IMAGE" bash -euo pipefail -c '
  mkdir -p /tmp/home /tmp/w
  # Kopie ohne Build-Reste des Hosts (CMake-Cache und Paketpfade wären sonst falsch)
  tar -C /src --exclude=./build --exclude=./.dart_tool --exclude=./dist --exclude=./android/.gradle -cf - . | tar -C /tmp/w -xf -
  cd /tmp/w
  tool/bootstrap.sh >/dev/null
  rc=0
  packaging/linux/build_all.sh || rc=$?
  cp -a dist/. /src/dist/ 2>/dev/null || cp -r dist/. /src/dist/
  exit $rc
' 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[0]}
set -e
echo
RPM=$(ls "$PWD"/dist/heimticker-"$VERSION"-*.rpm 2>/dev/null | head -1 || true)
DEB=$(ls "$PWD"/dist/heimticker_"$VERSION"_*.deb 2>/dev/null | head -1 || true)
APP=$(ls "$PWD"/dist/HeimTicker-"$VERSION"-*.AppImage 2>/dev/null | head -1 || true)
PLA=$(ls "$PWD"/dist/heimticker-widget-"$VERSION".plasmoid 2>/dev/null | head -1 || true)
echo "Ergebnis in $PWD/dist:"
for f in "RPM (Fedora):$RPM" "DEB (Mint/Ubuntu):$DEB" "AppImage:$APP" "KDE-Widget:$PLA"; do
  name=${f%%:*}; file=${f#*:}
  if [ -n "$file" ]; then echo "  ✔ $name  $file"; else echo "  ✘ $name  fehlt"; fi
done
echo
[ -n "$RPM" ] && echo "Fedora installieren:  sudo dnf install \"$RPM\""
[ -n "$DEB" ] && echo "Mint/Ubuntu:          sudo apt install \"$DEB\""
if [ "$RC" -ne 0 ] || [ -z "$RPM" ]; then
  echo
  echo "Es ist ein Fehler aufgetreten. Die letzten Zeilen des Protokolls:"
  tail -n 25 "$LOG"
  echo
  echo "Vollständiges Protokoll: $LOG  – bitte bei Rückfragen mitschicken."
  exit 1
fi
