#!/usr/bin/env bash
# KDE-Widget als .plasmoid-Datei (ZIP) – für AppImage-Nutzer oder zum Nachinstallieren (ab 0.5.1).
# Installation: kpackagetool6 -t Plasma/Applet -i heimticker-widget-<Version>.plasmoid
source "$(dirname "$0")/common.sh"
OUT="$ROOT/dist/heimticker-widget-$VERSION.plasmoid"
rm -f "$OUT"
(cd platform_overlay/plasmoid/de.tvlight.widget && python3 - "$OUT" <<'PY'
import os, sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk("."):
        for f in files:
            p = os.path.join(base, f)
            z.write(p, os.path.relpath(p, "."))
PY
)
echo "Fertig: dist/heimticker-widget-$VERSION.plasmoid"
