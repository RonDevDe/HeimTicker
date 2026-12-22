#!/usr/bin/env bash
# Lädt das offizielle Flutter-Archiv (stable) und entpackt es – ohne "git clone".
# Aufruf: install_flutter.sh <Zielordner>   (Standard: ~/flutter). Ab 0.7.0 V00-03.
# Hintergrund: Seit 2025 ermittelt Flutter seine Engine-Version aus der Git-Historie; ein flacher
# "git clone --depth 1" bricht deshalb beim ersten Start ab. Das Release-Archiv enthält alles Nötige.
set -euo pipefail
DEST=${1:-$HOME/flutter}
BASE=https://storage.googleapis.com/flutter_infra_release/releases
if [ -x "$DEST/bin/flutter" ]; then echo "Flutter ist schon da: $DEST"; exit 0; fi
for c in curl tar xz python3 git; do command -v "$c" >/dev/null || { echo "FEHLER: '$c' fehlt"; exit 1; }; done
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
echo "== Flutter-Versionsliste laden"
curl -fsSL "$BASE/releases_linux.json" -o "$TMP/releases.json"
ARCHIVE=$(python3 - "$TMP/releases.json" "${FLUTTER_VERSION:-}" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); want = sys.argv[2]
rel = [r for r in d["releases"] if r.get("channel") == "stable" and (r["version"] == want if want else r["hash"] == d["current_release"]["stable"])]
if not rel: sys.exit("Flutter-Version nicht gefunden: " + (want or "stable"))
print(rel[0]["archive"], rel[0].get("sha256", ""))
PY
)
read -r ARCHIVE SHA256 <<<"$ARCHIVE"
echo "== Lade $ARCHIVE (ca. 1 GB)"
curl -fL --retry 3 "$BASE/$ARCHIVE" -o "$TMP/flutter.tar.xz"
# ab 0.7.1: Prüfsumme aus der offiziellen Versionsliste vergleichen
if [ -n "$SHA256" ]; then
  echo "$SHA256  $TMP/flutter.tar.xz" | sha256sum -c - || { echo "FEHLER: Prüfsumme des Flutter-Archivs stimmt nicht"; exit 1; }
else
  echo "WARNUNG: keine Prüfsumme in der Versionsliste – Archiv ungeprüft"
fi
mkdir -p "$(dirname "$DEST")"
tar -C "$TMP" -xJf "$TMP/flutter.tar.xz"
mv "$TMP/flutter" "$DEST"
git config --global --add safe.directory "$DEST" 2>/dev/null || true
"$DEST/bin/flutter" config --no-analytics --enable-linux-desktop >/dev/null
"$DEST/bin/flutter" precache --linux
"$DEST/bin/flutter" --version
echo "Fertig: $DEST"
