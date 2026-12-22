#!/usr/bin/env bash
# AppImage – eine Datei, läuft ohne Installation auf Ubuntu, Mint, Fedora, openSUSE … (ab 0.5.1).
# Unter Ubuntu 22.04 bauen (glibc 2.35), dann läuft es auch auf allen neueren Systemen.
# Aufruf: packaging/linux/build_appimage.sh [--no-build]
source "$(dirname "$0")/common.sh"
ensure_bundle "$@"

# ab 0.9.0 (S12): feste appimagetool-Version mit Prüfsumme statt „continuous“
APPIMAGETOOL_VERSION=1.9.1
APPIMAGETOOL_SHA256_x86_64=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
APPIMAGETOOL_SHA256_aarch64=f0837e7448a0c1e4e650a93bb3e85802546e60654ef287576f46c71c126a9158
TOOL=${APPIMAGETOOL:-$(command -v appimagetool || true)}
if [ -z "$TOOL" ]; then
  TOOL="$ROOT/build/appimagetool-$APPIMAGETOOL_VERSION-$ARCH.AppImage"
  if [ ! -x "$TOOL" ]; then
    echo "Lade appimagetool $APPIMAGETOOL_VERSION …"
    curl -fsSL -o "$TOOL.part" \
      "https://github.com/AppImage/appimagetool/releases/download/$APPIMAGETOOL_VERSION/appimagetool-$ARCH.AppImage"
    WANT_VAR="APPIMAGETOOL_SHA256_$ARCH"
    WANT=${!WANT_VAR:-}
    if [ -z "$WANT" ]; then
      echo "FEHLER: keine Prüfsumme für $ARCH hinterlegt – appimagetool bitte selbst installieren (APPIMAGETOOL=…)."
      rm -f "$TOOL.part"; exit 1
    fi
    echo "$WANT  $TOOL.part" | sha256sum -c - || { echo "FEHLER: Prüfsumme von appimagetool stimmt nicht"; rm -f "$TOOL.part"; exit 1; }
    mv "$TOOL.part" "$TOOL"
    chmod +x "$TOOL"
  fi
fi

WORK=$(mktemp -d)
APPDIR="$WORK/HeimTicker.AppDir"
install -d "$APPDIR/usr/lib/heimticker" "$APPDIR/usr/share/metainfo"
cp -a "$BUNDLE/." "$APPDIR/usr/lib/heimticker/"
mv "$APPDIR/usr/lib/heimticker/tvlight" "$APPDIR/usr/lib/heimticker/heimticker"
for s in 48 64 128 256 512; do
  install -Dm644 "branding/linux/hometicker_$s.png" "$APPDIR/usr/share/icons/hicolor/${s}x${s}/apps/heimticker.png"
done
cp branding/linux/hometicker_256.png "$APPDIR/heimticker.png"
ln -s heimticker.png "$APPDIR/.DirIcon"
# Desktop-Datei: im AppImage startet „heimticker“ über AppRun
sed -e 's|^Exec=heimticker --mini|Exec=AppRun --mini|' -e 's|^Exec=heimticker %U|Exec=AppRun %U|' \
  packaging/linux/de.tvlight.tvlight.desktop > "$APPDIR/de.tvlight.tvlight.desktop"
install -m644 packaging/linux/de.tvlight.tvlight.metainfo.xml "$APPDIR/usr/share/metainfo/de.tvlight.tvlight.appdata.xml"
# Plasmoid liegt bei, Installation per: ./HeimTicker.AppImage --install-plasmoid
install -d "$APPDIR/usr/share/heimticker"
cp -a platform_overlay/plasmoid/de.tvlight.widget "$APPDIR/usr/share/heimticker/"
install_licenses "$APPDIR/usr/share/doc/heimticker"
cat > "$APPDIR/AppRun" <<'RUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
if [ "$1" = "--install-plasmoid" ]; then
  if command -v kpackagetool6 >/dev/null; then
    kpackagetool6 -t Plasma/Applet -i "$HERE/usr/share/heimticker/de.tvlight.widget" 2>/dev/null ||
      kpackagetool6 -t Plasma/Applet -u "$HERE/usr/share/heimticker/de.tvlight.widget"
    echo "KDE-Widget „HeimTicker“ installiert – Arbeitsfläche › Widgets hinzufügen."
  else
    echo "kpackagetool6 fehlt – das KDE-Widget gibt es nur unter KDE Plasma 6."
  fi
  exit 0
fi
exec "$HERE/usr/lib/heimticker/heimticker" "$@"
RUN
chmod 755 "$APPDIR/AppRun"
OUT="dist/HeimTicker-$VERSION-$ARCH.AppImage"
ARCH=$ARCH APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" --no-appstream "$APPDIR" "$OUT"
rm -rf "$WORK"
echo
echo "Fertig: $OUT"
echo "Starten: chmod +x $OUT && ./$OUT"
