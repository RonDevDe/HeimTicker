#!/usr/bin/env bash
# Erzeugt die Plattform-Ordner (android/, linux/) mit "flutter create" und spielt die HeimTicker-Ergänzungen ein.
# Einmal nach dem Entpacken ausführen; erneutes Ausführen ist unschädlich.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v flutter >/dev/null || { echo "Flutter fehlt – siehe Installationsanleitung, Abschnitt 1."; exit 1; }

# Interne Kennung bleibt de.tvlight.tvlight (Updates und Datenordner früherer Versionen); angezeigt wird „HeimTicker“.
flutter create --org de.tvlight --project-name tvlight --platforms=android,linux,windows .
# Von flutter create angelegter Beispieltest passt nicht zur App
rm -f test/widget_test.dart

# Android: Widget-Klassen, Layouts, App-Symbol und Manifest-Ergänzung (App-Name HeimTicker)
cp -r platform_overlay/android/app/src/main/. android/app/src/main/
python3 platform_overlay/android/patch_manifest.py android/app/src/main/AndroidManifest.xml
python3 platform_overlay/android/patch_gradle.py android/app

# Linux: Fenstertitel „HeimTicker“ statt des internen Projektnamens (Kopfleiste unter GNOME/Cinnamon)
if [ -f linux/runner/my_application.cc ]; then
  sed -i -e 's/"tvlight"/"HeimTicker"/g' -e 's/"HomeTicker"/"HeimTicker"/g' linux/runner/my_application.cc
fi

flutter pub get
echo
echo "Fertig. Nächste Schritte:"
echo "  flutter test                         # Rechenkern prüfen"
echo "  packaging/linux/build_on_host.sh       # Pakete direkt auf diesem Rechner (empfohlen für Fedora-RPM)"
echo "  packaging/linux/build_in_container.sh  # DEB, RPM, AppImage im Ubuntu-22.04-Container (Podman/Docker)"
echo "  packaging/linux/build_all.sh           # alle Linux-Pakete direkt auf diesem Rechner"
echo "  packaging/linux/build_rpm.sh           # nur RPM für Fedora"
echo "  packaging/android/build_apk.sh       # APK für Smartphone und Tablet"
