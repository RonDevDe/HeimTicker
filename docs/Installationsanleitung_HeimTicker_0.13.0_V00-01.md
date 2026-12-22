# Installationsanleitung HeimTicker 0.13.0 (V00-01)

Stand 20.12.2026. Gilt für Android, Linux (Fedora KDE, Linux Mint, Ubuntu) und Windows.
Entscheidungen: `docs/Entscheidungsprotokoll_HeimTicker_V00-27.md`. Testanleitung: `docs/Testanleitung_HeimTicker_0.13.0_V00-01.md`. Sicherheitsprüfung:
`docs/Sicherheitspruefung_HeimTicker_0.7.1_V00-01.md`. CSV-Aufbau: `docs/CSV-Formate.md`.
Datenquellen: `docs/Datenquellen_HeimTicker.md`. Lizenz: GPL-3.0-or-later (`LICENSE`, `THIRD_PARTY_LICENSES.md`).

## 1. Was ist neu in 0.13.0

| Bereich | Neu |
| --- | --- |
| Geschäftszahlen (B137) | sechs Abschnitte mit Frage: Wachstum, Vom Umsatz zum Gewinn, Cash, Je Aktie, Bilanz, Bewertung; einklappbar, „Abschnitte ordnen“ (auch in den Einstellungen) |
| Farben (B138) | Erlöse Eisblau, Ergebnisse Salbeigrün, Kosten Ocker, Rot nur für Verlust – hell und dunkel |
| Fluss/Wasserfall (B139) | Umsatz → Kosten → Gewinn als Fluss (Sankey) oder Treppe; Jahr/Quartal/TTM, Zeitraum wählbar, Vergleich Vorjahr |
| Weitere Auswertungen (B140–B142) | Umsatzwachstum, Margen, Kostenquoten, Cashflow-Wasserfall, Cash-Conversion, ROE/ROA, Verwässerung/Rückkauf, Ausschüttungsquote, Bilanzstruktur, Nettoverschuldung, Piotroski, Altman Z |
| Daten (U188) | zusätzliche Berichtsposten aus SEC/ESEF; bereits geladene Firmen bitte einmal neu laden („Laden“ auf der Firmenseite) |

Keine neue Bibliothek, keine neue Systemabhängigkeit.

**Wichtig:** Der Code ist in meiner Umgebung nicht kompiliert. Der erste Bau prüft mit `flutter analyze` und
`flutter test` (134 Tests). Bricht er ab, bitte `dist/build-0.13.0.log` schicken.

## 2. Projekt vorbereiten (alle Plattformen)

```bash
unzip heimticker-0.13.0-quellcode_V00-01.zip -d ~/projekte
cd ~/projekte/heimticker-0.13.0
tool/bootstrap.sh          # flutter create, Plattform-Ergänzungen, pub get
flutter analyze            # Fehler im Code (ab 0.9.0 auch automatisch in build_on_host.sh)
flutter test               # 134 Tests (u. a. Datenquellen, Händlerprofile, Schlüsselspeicher, Firmenbewertung, Metall-Übertragung, Portfolio-Werte, Kachel-Arten, Sicherung mit Kennwort, Download-Grenze)
```

Seit 0.7.2: file_picker 13 – braucht **Flutter 3.38 oder neuer**; `build_on_host.sh` lädt das aktuelle stable. Wer Flutter schon in `~/flutter` hat: `flutter upgrade`. Immer einen neuen Ordner verwenden. Die Rechenregeln sind zusätzlich in Python gespiegelt:
`cd reference && python3 -m pytest -q` (93 Tests).

## 3. Linux – Fedora KDE, Linux Mint, Ubuntu

### 3.1 Welches Paket?

| System | Paket | Installieren / Update | Deinstallieren |
| --- | --- | --- | --- |
| Fedora 40/41/42 (KDE) | `heimticker-0.13.0-1.x86_64.rpm` | `sudo dnf install ./heimticker-0.13.0-1.x86_64.rpm` | `sudo dnf remove heimticker` |
| Linux Mint 21/22, Ubuntu 22.04/24.04, Debian 12 | `heimticker_0.13.0_amd64.deb` | `sudo apt install ./heimticker_0.13.0_amd64.deb` | `sudo apt remove heimticker` |
| jedes Linux ohne Installation | `HeimTicker-0.13.0-x86_64.AppImage` | `chmod +x HeimTicker-0.13.0-x86_64.AppImage && ./HeimTicker-0.13.0-x86_64.AppImage` | Datei löschen |
| KDE-Widget zum AppImage | `heimticker-widget-0.13.0.plasmoid` | `kpackagetool6 -t Plasma/Applet -u heimticker-widget-0.13.0.plasmoid` (erstmalig `-i`) | `kpackagetool6 -t Plasma/Applet -r de.tvlight.widget` |

**Update von HeimTicker 0.6.x oder HomeTicker 0.5.1:** Das neue Paket ersetzt das alte automatisch – unter Fedora über „Obsoletes“,
unter Mint/Ubuntu über „Replaces/Conflicts“ (apt fragt nach dem Entfernen von `hometicker`, mit „J“ bestätigen).
Kontrolle: `rpm -q hometicker heimticker` bzw. `dpkg -l | grep -E "hometicker|heimticker"` – nur `heimticker`
darf übrig sein. Der Befehl heißt jetzt `heimticker`, das Programm liegt in `/opt/heimticker`. Daten, Kacheln und
das KDE-Widget bleiben; danach einmal `systemctl --user restart plasma-plasmashell`. Wer den Autostart des
Mini-Fensters nutzt: Einstellungen › Linux › Autostart einmal aus- und wieder einschalten (neuer Eintrag
`heimticker-mini.desktop`, der alte wird entfernt).

### 3.2 Pakete bauen – auf Fedora direkt auf dem Rechner (empfohlen)

Ein Befehl richtet alles ein und baut die Pakete. Beim ersten Mal installiert er fehlende Bau-Pakete (fragt nach dem
sudo-Passwort) und lädt Flutter nach `~/flutter` (ca. 1 GB, 10–20 Minuten). Danach dauert ein Durchlauf wenige Minuten.

```bash
cd ~/projekte/heimticker-0.13.0          # dort, wo du das ZIP entpackt hast
packaging/linux/build_on_host.sh
```

Am Ende steht eine Liste mit ✔/✘ je Paket und der fertige Installationsbefehl mit vollem Pfad, z. B.

```text
  ✔ RPM (Fedora)  /home/ronny/projekte/heimticker-0.13.0/dist/heimticker-0.13.0-1.x86_64.rpm
Fedora installieren:  sudo dnf install "/home/ronny/projekte/heimticker-0.13.0/dist/heimticker-0.13.0-1.x86_64.rpm"
Protokoll:            /home/ronny/projekte/heimticker-0.13.0/dist/build-0.13.0.log
```

Diesen Befehl kopieren. Das RPM ist für deinen Fedora-Rechner gebaut. Für Linux Mint 21 besser im Container bauen
(3.2a), weil das DEB dort eine ältere Systembibliothek braucht.

**Wo liegt mein Projektordner?** `find ~ -maxdepth 3 -type d -name 'heimticker-0.13.0'` zeigt ihn. Alle Befehle in
diesem Ordner ausführen; `dist/` entsteht dort beim ersten Bau.

### 3.2a Alternative: im Container (für Mint/Ubuntu-Pakete)

```bash
packaging/linux/build_in_container.sh
```

Baut unter Ubuntu 22.04, damit DEB und AppImage auch auf Linux Mint 21 laufen. Das Protokoll – auch für das
Erstellen des Build-Images – steht in `dist/build-0.13.0.log`.

**Fehler „building at STEP RUN git clone … flutter“ (bis V00-02):** Der flache Git-Klon von Flutter bricht seit 2025
beim ersten Flutter-Start ab. Ab V00-03 lädt das Image Flutter aus dem offiziellen Release-Archiv. Das alte,
halbfertige Image vorher entfernen: `podman image prune -f`.

**Wenn ein Paket fehlt:** Die letzten Zeilen werden angezeigt; das ganze Protokoll `dist/build-0.13.0.log` bitte an
Claude schicken. Häufige Ursachen: kein Platz (`df -h ~`, ca. 8 GB nötig), keine Internetverbindung beim ersten Lauf.

### 3.3 Einzelschritte von Hand (wie build_on_host.sh)

Direkt auf dem Rechner (Ergebnis läuft auf Systemen mit gleicher oder neuerer glibc):

```bash
# Fedora
sudo dnf install git curl unzip xz which clang cmake ninja-build pkgconf-pkg-config gtk3-devel xz-devel \
  libstdc++-devel libsecret-devel rpm-build dpkg python3 file
# Mint/Ubuntu
sudo apt install git curl unzip xz-utils clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev \
  libstdc++-12-dev libsecret-1-dev dpkg-dev rpm python3 file
packaging/linux/install_flutter.sh ~/flutter    # offizielles Release-Archiv, kein flacher git clone
echo 'export PATH="$HOME/flutter/bin:$PATH"' >> ~/.bashrc && source ~/.bashrc

packaging/linux/build_all.sh        # DEB, RPM (wenn rpmbuild da ist), AppImage, Plasmoid
# einzeln: build_deb.sh · build_rpm.sh · build_appimage.sh · build_plasmoid.sh  (Option --no-build: vorhandenen Build verpacken)
```

`build_appimage.sh` lädt `appimagetool` 1.9.1 beim ersten Mal von GitHub und prüft die SHA-256-Prüfsumme (oder `APPIMAGETOOL=/pfad/appimagetool`).


### 3.4 Widgets unter Linux

- **KDE Plasma (Fedora KDE, Kubuntu):** Rechtsklick auf den Desktop › Miniprogramme hinzufügen › „HeimTicker“.
- **Cinnamon, GNOME, XFCE:** Mini-Fenster über das Menü „HeimTicker Mini-Fenster“ oder `heimticker --mini --dashboard=Übersicht`;
  Autostart unter Einstellungen › Linux.

### 3.5 Datenordner

Unverändert: `~/.local/share/de.tvlight.tvlight/` (ab 0.7.1 nur für den eigenen Benutzer lesbar, Rechte 700) (Daten `hometicker-data.json`, `startup.log`, Caches) und
`~/.local/share/hometicker/widgets.json` (KDE-Widget). Entfernen nur bei Bedarf:
`rm -rf ~/.local/share/de.tvlight.tvlight ~/.local/share/hometicker ~/.config/autostart/heimticker-mini.desktop ~/.config/autostart/hometicker-mini.desktop`.

## 4. Android – APK bauen, signieren, installieren

Voraussetzung: Android-SDK (Android Studio oder Kommandozeilen-Tools), `flutter doctor` zeigt „Android toolchain“ grün.

```bash
# eigener Schlüssel (einmalig anlegen, sicher aufbewahren – ohne ihn keine Updates):
keytool -genkey -v -keystore ~/hometicker.jks -keyalg RSA -keysize 4096 -validity 10000 -alias tvlight
HEIMTICKER_KEYSTORE=~/hometicker.jks packaging/android/build_apk.sh
# ohne eigenen Schlüssel (Debug-Schlüssel dieses Rechners): packaging/android/build_apk.sh
```

Ergebnis: `dist/heimticker-0.13.0.apk`. Den bisherigen Schlüssel und Alias weiterverwenden (Standard-Alias `tvlight`),
sonst lehnt Android das Update ab.

| Aktion | Befehl |
| --- | --- |
| Signatur prüfen | `$(ls -1 ~/Android/Sdk/build-tools/*/apksigner \| sort -V \| tail -1) verify --print-certs dist/heimticker-0.13.0.apk` |
| Prüfsumme | `sha256sum dist/heimticker-0.13.0.apk > dist/heimticker-0.13.0.apk.sha256` |
| Installieren/Update per USB | `adb install -r dist/heimticker-0.13.0.apk` |
| Ohne Kabel | APK aufs Gerät kopieren und öffnen; „Unbekannte Apps installieren“ erlauben |
| Deinstallieren | `adb uninstall de.tvlight.tvlight` oder App-Info › Deinstallieren |

**Widgets:** Startbildschirm lange drücken › Widgets › HeimTicker › platzieren › Kachel wählen. Farben, Deckkraft,
Anordnung und Inhalt kommen aus dem Widget-Editor der App; die Größe zieht man auf dem Startbildschirm.


## 5. Windows – Installer (Windows-VM)

```powershell
cd $env:USERPROFILE\projekte\heimticker-0.13.0
tool\bootstrap.ps1
packaging\windows\build_windows.ps1
```

| Aktion | Befehl |
| --- | --- |
| Installieren/Update | `dist\heimticker-0.13.0-setup.exe` (still: `/SILENT`) – ersetzt HomeTicker (gleiche Installer-ID), `HomeTicker.exe` und alte Verknüpfungen werden entfernt |
| Deinstallieren | Einstellungen › Apps › HeimTicker oder `& "$env:ProgramFiles\HomeTicker\unins000.exe" /SILENT` (bei Neuinstallation: `…\HeimTicker\unins000.exe`) |

Bei einem Update bleibt der bisherige Programmordner (`…\HomeTicker`) erhalten; das ist gewollt.
Mini-Fenster: `HeimTicker.exe --mini --dashboard=Übersicht`.

## 6. Prüfung nach dem Update (Fedora KDE)

Kurzfassung; die ausführliche Prüfliste mit Handy- und Tablet-Ansichten steht in `docs/Testanleitung_HeimTicker_0.13.0_V00-01.md`.

1. **Bau:** `build_on_host.sh` zeigt „✔ Analyse und Tests in Ordnung.“ vor dem Verpacken.
2. **Version:** Einstellungen (unten) zeigt „HeimTicker 0.13.0“; `rpm -q heimticker` zeigt `heimticker-0.13.0-1`.
3. **Bestand:** oben Investiert, Verkaufswert, Wiederbeschaffungswert; Schalter „Oben zeigen“ blendet Bereiche ein/aus.
4. **Entwicklung:** Kauf-/Verkaufsbalken in der Linie; Chips „Wiederbeschaffungswert“ und „Investiert“.
5. **Widget-Editor:** Reiter „1 · Inhalt“, „2 · Darstellung“, „3 · Format“; bestehende Kacheln öffnen sich richtig.
6. **Sicherung mit Kennwort:** Einstellungen › Export › Komplettsicherung › Kennwort → Datei `…_verschluesselt.json`;
   Import derselben Datei fragt nach dem Kennwort.
7. **Diagnose:** Einstellungen › Über › „Diagnose: Datenquellen“ nach „Kurse aktualisieren“ – Gold mit Quelle und Datum.
8. **Geschäftszahlen (neu):** Analysen › Firmen › Wert › „Laden“, dann Reiter Geschäftszahlen: sechs Abschnitte;
   unter „2 Vom Umsatz zum Gewinn“ der Fluss mit Werten an den Knoten; „Wasserfall“ schaltet um.
9. **Abschnitte ordnen:** Knopf „Abschnitte ordnen“ oder Einstellungen › „Geschäftszahlen: Abschnitte ordnen“.
10. **Paketprüfung:** Der Bau meldet „✔ Paketprüfung: keine voreingerichteten Händler, keine Beispieldateien“.

## 7. Ohne eigenen Rechner bauen (GitHub Actions)

Der Workflow `.github/workflows/build.yml` baut Linux-Pakete, APK und Windows-Installer auf GitHub-Runnern.

1. Quellcode in ein (privates) GitHub-Repository hochladen.
2. Für Updates der Android-App mit deinem bisherigen Schlüssel unter Settings › Secrets and variables › Actions anlegen:
   `HEIMTICKER_KEYSTORE_B64` (Inhalt von `base64 -w0 ~/hometicker.jks`), `HEIMTICKER_KS_PASS` (Kennwort),
   `HEIMTICKER_KEY_ALIAS` (z. B. `tvlight`). Ohne diese Secrets ist die APK mit einem Debug-Schlüssel signiert und lässt
   sich **nicht** über eine bestehende Installation aktualisieren.
3. Start: Reiter „Actions“ › „build“ › „Run workflow“ oder `git tag v0.13.0 && git push --tags`.
4. Ergebnis: unter dem Lauf die Artefakte `heimticker-linux`, `heimticker-android` (APK) und `heimticker-windows`
   (`heimticker-0.13.0-setup.exe`) herunterladen.

Der Windows-Installer ist nicht code-signiert; Windows SmartScreen fragt beim ersten Start nach („Weitere Informationen
› Trotzdem ausführen“).
