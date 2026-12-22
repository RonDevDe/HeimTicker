#!/usr/bin/env bash
# ab 0.11.0 (Abnahme): Prüft ein gebautes Paket/Bundle, dass keine Händler vorkonfiguriert sind und
# keine Beispieldateien (examples/haendler) mitgeliefert werden.
# Aufruf: tool/check_package.sh <Bundle-Ordner | .apk | .deb | .rpm | .AppImage>
set -euo pipefail
T=$(realpath -e -- "${1:?Pfad zum Paket oder Bundle angeben}")
WORK=""
cleanup() { if [ -n "$WORK" ]; then rm -rf "$WORK"; fi; }
trap cleanup EXIT
if [ -d "$T" ]; then DIR="$T"
else
  WORK=$(mktemp -d); DIR="$WORK"
  case "$T" in
    *.apk|*.zip) unzip -q "$T" -d "$WORK" ;;
    *.deb) dpkg-deb -x "$T" "$WORK" ;;
    *.rpm) (cd "$WORK" && rpm2cpio "$T" | cpio -idm --quiet) ;;
    *) cp "$T" "$WORK/" ;;
  esac
fi
FAIL=0
if find "$DIR" -path '*examples/haendler*' | grep -q .; then echo "✘ Beispiel-Händlerprofile im Paket"; FAIL=1; fi
# Hosts der bis 0.10.x voreingerichteten Händlerseiten dürfen nicht im Programm stehen
for h in proaurum.de ophirum.de gold.de/ example.com/haendler; do
  if grep -r -a -i -l -F "$h" "$DIR" >/dev/null 2>&1; then echo "✘ Händleradresse im Paket gefunden: $h"; FAIL=1; fi
done
if [ "$FAIL" = 0 ]; then echo "✔ Paketprüfung: keine voreingerichteten Händler, keine Beispieldateien"; fi
exit $FAIL
