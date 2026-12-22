#!/usr/bin/env bash
# DEB-Paket für Ubuntu, Linux Mint, Debian, Pop!_OS (ab 0.5.1).
# Für breite Verträglichkeit unter Ubuntu 22.04 bauen (glibc 2.35) – am einfachsten mit build_in_container.sh.
# Aufruf: packaging/linux/build_deb.sh [--no-build]
source "$(dirname "$0")/common.sh"
ensure_bundle "$@"
command -v dpkg-deb >/dev/null || { echo "dpkg-deb fehlt (Paket dpkg)"; exit 1; }

WORK=$(mktemp -d)
PKG="$WORK/heimticker_${VERSION}_${DEBARCH}"
install_tree "$PKG"
# Debian-Konvention: Lizenzhinweis in /usr/share/doc/<Paket>/copyright
cat > "$PKG/usr/share/doc/heimticker/copyright" <<COPY
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: HeimTicker

Files: *
Copyright: 2026 HeimTicker-Autoren
License: GPL-3.0-or-later
 Der vollständige Text steht in /usr/share/common-licenses/GPL-3 und in
 /usr/share/doc/heimticker/LICENSE. Fremdkomponenten und ihre Lizenzen:
 /usr/share/doc/heimticker/THIRD_PARTY_LICENSES.md
COPY
install -d "$PKG/DEBIAN"
SIZE=$(du -sk "$PKG" | cut -f1)
cat > "$PKG/DEBIAN/control" <<CTRL
Package: heimticker
Version: $VERSION
Architecture: $DEBARCH
Maintainer: HeimTicker <heimticker@localhost>
Installed-Size: $SIZE
Depends: libgtk-3-0, libglib2.0-0, libsecret-1-0, libgles2, libegl1, libstdc++6, libc6 (>= 2.35)
Recommends: xdg-desktop-portal
Replaces: hometicker (<< 0.6.0)
Breaks: hometicker (<< 0.6.0)
Conflicts: hometicker
Section: misc
Priority: optional
Homepage: https://example.invalid/heimticker
Description: HeimTicker – Kurse, Listen, Portfolio-Verlauf und Berichte (lokal)
 Lokale App für Kurse, Listen, Portfolio-Verlauf seit Erstkauf, Nachrichten,
 Analysen, Berichte (PDF) und die Bewertung von Gold- und Silberprodukten.
 Enthält das KDE-Plasma-Widget „HeimTicker“; auf anderen Desktops gibt es
 das Mini-Fenster (optional mit Autostart).
CTRL
cat > "$PKG/DEBIAN/postinst" <<'POST'
#!/bin/sh
set -e
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t /usr/share/icons/hicolor || true
command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || true
exit 0
POST
cp "$PKG/DEBIAN/postinst" "$PKG/DEBIAN/postrm"
chmod 755 "$PKG/DEBIAN/postinst" "$PKG/DEBIAN/postrm"
find "$PKG" -type d -exec chmod 755 {} +
dpkg-deb --root-owner-group --build "$PKG" "dist/heimticker_${VERSION}_${DEBARCH}.deb"
rm -rf "$WORK"
echo
echo "Fertig: dist/heimticker_${VERSION}_${DEBARCH}.deb"
echo "Installieren:   sudo apt install ./dist/heimticker_${VERSION}_${DEBARCH}.deb"
echo "Deinstallieren: sudo apt remove heimticker"
