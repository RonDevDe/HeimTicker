#!/usr/bin/env bash
# Baut die Android-APK (Smartphone und Tablet).
# Ohne Angaben signiert Flutter mit dem Debug-Schlüssel dieses Rechners (für private Installation ausreichend;
# Updates müssen dann immer vom selben Rechner kommen). Für einen eigenen Schlüssel:
#   keytool -genkey -v -keystore ~/heimticker.jks -keyalg RSA -keysize 4096 -validity 10000 -alias heimticker
#   HEIMTICKER_KEYSTORE=~/heimticker.jks HEIMTICKER_KEY_ALIAS=heimticker packaging/android/build_apk.sh
# Ältere Variablen HOMETICKER_KEYSTORE / HOMETICKER_KEY_ALIAS (bis 0.5.1) werden weiter gelesen.
# Wer schon einen Schlüssel aus der Zeit als „tvlight“ hat: ihn weiter verwenden (gleicher Schlüssel = Update
# ohne Neuinstallation). Die alten Variablen TVLIGHT_KEYSTORE / TVLIGHT_KEY_ALIAS werden weiter gelesen.
set -euo pipefail
cd "$(dirname "$0")/../.."
VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
[ -d android ] || { echo "android/ fehlt – zuerst tool/bootstrap.sh ausführen"; exit 1; }

# ab 0.9.0 (Z5): erst prüfen, dann bauen (überspringen nur mit SKIP_CHECKS=1)
if [ "${SKIP_CHECKS:-0}" != "1" ]; then
  flutter analyze --no-fatal-infos --no-fatal-warnings || { echo "✘ flutter analyze meldet Fehler – Bau abgebrochen."; exit 2; }
  flutter test || { echo "✘ flutter test schlägt fehl – Bau abgebrochen."; exit 3; }
fi

flutter build apk --release
mkdir -p dist
OUT="dist/heimticker-$VERSION.apk"
KEYSTORE="${HEIMTICKER_KEYSTORE:-${HOMETICKER_KEYSTORE:-${TVLIGHT_KEYSTORE:-}}}"
KEY_ALIAS="${HEIMTICKER_KEY_ALIAS:-${HOMETICKER_KEY_ALIAS:-${TVLIGHT_KEY_ALIAS:-tvlight}}}"
cp build/app/outputs/flutter-apk/app-release.apk "$OUT"
# ab 0.11.0: keine voreingerichteten Händler, keine Beispieldateien im Paket
bash tool/check_package.sh "$OUT" || exit 4

if [ -n "$KEYSTORE" ]; then
  APKSIGNER=$(ls -1 "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1)
  [ -n "$APKSIGNER" ] || { echo "apksigner nicht gefunden (Android build-tools installieren)"; exit 1; }
  PASS_ARGS=()
  # ab 0.12.0: ohne Rückfrage signieren, wenn das Kennwort in HEIMTICKER_KS_PASS steht (z. B. GitHub Actions)
  if [ -n "${HEIMTICKER_KS_PASS:-}" ]; then PASS_ARGS=(--ks-pass env:HEIMTICKER_KS_PASS --key-pass env:HEIMTICKER_KS_PASS); fi
  "$APKSIGNER" sign --ks "$KEYSTORE" --ks-key-alias "$KEY_ALIAS" "${PASS_ARGS[@]}" "$OUT"
  echo "Mit eigenem Schlüssel signiert."
fi
echo
echo "APK: $OUT"
echo "Installieren:   adb install -r $OUT   (oder APK auf das Gerät kopieren und öffnen)"
echo "Deinstallieren: adb uninstall de.tvlight.tvlight   (interne App-ID, bleibt für Updates gleich)"
