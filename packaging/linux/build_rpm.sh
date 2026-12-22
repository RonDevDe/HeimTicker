#!/usr/bin/env bash
# Baut HeimTicker für Linux und verpackt es als RPM (Fedora). Aufruf aus dem Projektordner oder von überall.
set -euo pipefail
cd "$(dirname "$0")/../.."
VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
ARCH=$(uname -m); case "$ARCH" in x86_64) FARCH=x64;; aarch64) FARCH=arm64;; *) echo "Architektur $ARCH nicht unterstützt"; exit 1;; esac

command -v rpmbuild >/dev/null || { echo "rpmbuild fehlt:  sudo dnf install rpm-build"; exit 1; }
[ -d linux ] || [ -d "build/linux/$FARCH/release/bundle" ] || { echo "linux/ fehlt – zuerst tool/bootstrap.sh ausführen"; exit 1; }

if [[ " $* " != *" --no-build "* ]]; then flutter build linux --release; fi

WORK=$(mktemp -d)
STAGE="$WORK/heimticker-$VERSION"
mkdir -p "$STAGE"
cp -a "build/linux/$FARCH/release/bundle" "$STAGE/bundle"
cp packaging/linux/de.tvlight.tvlight.desktop packaging/linux/de.tvlight.tvlight.metainfo.xml "$STAGE/"
mkdir -p "$STAGE/icons" && cp branding/linux/hometicker_*.png "$STAGE/icons/"
mkdir -p "$STAGE/plasmoid"
cp -a platform_overlay/plasmoid/de.tvlight.widget "$STAGE/plasmoid/"
cp LICENSE THIRD_PARTY_LICENSES.md assets/fonts/LICENSE-OFL.txt "$STAGE/"

TOP="$WORK/rpmbuild"
mkdir -p "$TOP"/{SOURCES,SPECS,BUILD,RPMS,SRPMS}
tar -C "$WORK" -czf "$TOP/SOURCES/heimticker-$VERSION-bundle.tar.gz" "heimticker-$VERSION"
cp packaging/linux/heimticker.spec "$TOP/SPECS/"
# ab 0.7.0: "dist" leer setzen – sonst heißt die Datei auf Fedora z. B. heimticker-0.7.0-1.fc42.x86_64.rpm
# und die Befehle aus der Anleitung finden sie nicht. So ist der Name überall gleich.
rpmbuild --define "_topdir $TOP" --define "tvl_version $VERSION" --define "dist %{nil}" \
  -bb "$TOP/SPECS/heimticker.spec"

mkdir -p dist
RPM_FILE=$(ls "$TOP"/RPMS/*/heimticker-"$VERSION"-*.rpm 2>/dev/null | head -1)
[ -n "$RPM_FILE" ] || { echo "FEHLER: rpmbuild hat keine RPM-Datei erzeugt (siehe Ausgabe oben)"; exit 1; }
cp "$RPM_FILE" dist/
rm -rf "$WORK"
OUT="$PWD/dist/$(basename "$RPM_FILE")"
echo
echo "Fertig: $OUT"
echo "Installieren:   sudo dnf install \"$OUT\""
echo "Deinstallieren: sudo dnf remove heimticker"
