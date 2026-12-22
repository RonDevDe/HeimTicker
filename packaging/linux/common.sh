# Gemeinsame Werte für die Linux-Paketskripte (wird mit "source" eingebunden).
# Ab 0.5.1: DEB (Ubuntu/Linux Mint/Debian), RPM (Fedora/openSUSE), AppImage (alle) und Plasmoid-Datei.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
ARCH=$(uname -m)
case "$ARCH" in
  x86_64) FARCH=x64; DEBARCH=amd64 ;;
  aarch64) FARCH=arm64; DEBARCH=arm64 ;;
  *) echo "Architektur $ARCH wird nicht unterstützt"; exit 1 ;;
esac
BUNDLE="build/linux/$FARCH/release/bundle"
mkdir -p dist

# Flutter-Build, außer mit --no-build (dann muss das Bundle schon da sein).
ensure_bundle() {
  if [[ " $* " != *" --no-build "* ]]; then
    command -v flutter >/dev/null || { echo "Flutter fehlt – siehe Installationsanleitung oder build_in_container.sh nutzen"; exit 1; }
    [ -d linux ] || { echo "linux/ fehlt – zuerst tool/bootstrap.sh ausführen"; exit 1; }
    flutter build linux --release
  fi
  [ -x "$BUNDLE/tvlight" ] || { echo "Bundle fehlt: $BUNDLE/tvlight"; exit 1; }
  # ab 0.11.0: keine voreingerichteten Händler, keine Beispieldateien im Paket
  bash tool/check_package.sh "$BUNDLE" || exit 4
}

# Gemeinsame Dateistruktur unter einem Wurzelordner (/opt/heimticker, /usr/…).
install_tree() {
  local dest="$1"
  install -d "$dest/opt/heimticker" "$dest/usr/bin" "$dest/usr/share/applications" "$dest/usr/share/metainfo"
  cp -a "$BUNDLE/." "$dest/opt/heimticker/"
  mv "$dest/opt/heimticker/tvlight" "$dest/opt/heimticker/heimticker"
  ln -sf /opt/heimticker/heimticker "$dest/usr/bin/heimticker"
  install -m644 packaging/linux/de.tvlight.tvlight.desktop "$dest/usr/share/applications/de.tvlight.tvlight.desktop"
  install -m644 packaging/linux/de.tvlight.tvlight.metainfo.xml "$dest/usr/share/metainfo/de.tvlight.tvlight.metainfo.xml"
  for s in 48 64 128 256 512; do
    install -Dm644 "branding/linux/hometicker_$s.png" "$dest/usr/share/icons/hicolor/${s}x${s}/apps/heimticker.png"
  done
  install -d "$dest/usr/share/plasma/plasmoids/de.tvlight.widget"
  cp -a platform_overlay/plasmoid/de.tvlight.widget/. "$dest/usr/share/plasma/plasmoids/de.tvlight.widget/"
  install_licenses "$dest/usr/share/doc/heimticker"
}

# ab 0.7.0 (02.12.2026): Lizenz GPL-3.0-or-later und Hinweise der Fremdkomponenten mitliefern
install_licenses() {
  local doc="$1"
  install -d "$doc"
  install -m644 LICENSE "$doc/LICENSE"
  install -m644 THIRD_PARTY_LICENSES.md "$doc/THIRD_PARTY_LICENSES.md"
  install -m644 assets/fonts/LICENSE-OFL.txt "$doc/LICENSE-OFL.txt"
}
