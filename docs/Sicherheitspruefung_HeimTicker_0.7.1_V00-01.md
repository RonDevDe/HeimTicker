# Sicherheitsprüfung HeimTicker 0.7.1 (V00-01)

Stand 02.12.2026. Geprüft: Quellcode 0.7.0 (V00-04), rund 15.300 Zeilen Dart sowie Kotlin (Android-Widget),
QML (KDE-Widget) und die Bau- und Paketskripte. Ergebnis: 13 Befunde, davon 11 in 0.7.1 behoben, 1 teilweise, 1 offen.
Keiner erlaubt einen Angriff aus dem Netz auf den Rechner ohne Zutun des Nutzers; die wichtigsten betreffen Inhalte aus
fremden Quellen (Nachrichten-Feeds, Händlerseiten, CSV-Dateien) und die Lesbarkeit der Daten für andere Benutzer.

## Vorgehen und Grenzen

- Manuelle Durchsicht aller Stellen, an denen fremde Daten hereinkommen oder etwas nach außen geht: Netzabrufe, Links,
  eingebettete Webansicht, Datei-Import und -Export, Speichern von Schlüsseln, Widgets, Shell-Aufrufe, Downloads beim Bau.
- Paketstände aus den Quell-Repositories (pubspec.yaml und CHANGELOG), Schwachstellen aus der GitHub Advisory Database
  (alle 14 Einträge für das Dart-Ökosystem „Pub“, Stand 02.12.2026).
- Nicht möglich in dieser Umgebung: Dart kompilieren und `flutter test` ausführen (pub.dev und der Flutter-Download sind
  gesperrt). Die neuen Prüffunktionen sind in Python gespiegelt und dort getestet (72 von 72 Tests grün); die
  Dart-Tests (`test/security_test.dart`) laufen beim Bau auf Fedora mit `flutter test`. Paketbau mit
  Platzhalter-Programm geprüft.

## Befunde

| Nr. | Schwere | Befund | Wirkung | Status 0.7.1 |
| --- | --- | --- | --- | --- |
| S1 | mittel | Links aus Nachrichten-Feeds wurden mit jedem Schema an das System gegeben (`file:`, `smb:`, `intent:` …) | Ein manipulierter Feed-Eintrag hätte beim Antippen lokale Dateien, Netzfreigaben oder Android-Intents öffnen können | behoben: nur `http`/`https` (`safeWebUri`) |
| S2 | mittel | Eingebetteter Online-Chart: Börsenkürzel ungefiltert in einem `<script>`-Block | Ein Kürzel mit `</script>` (z. B. aus einer CSV-Datei) hätte eigenen Code in der Webansicht ausgeführt | behoben: Kürzel gefiltert (`safeSymbol`), JSON maskiert (`jsonForScript`) |
| S3 | mittel | CSV-Exporte ohne Schutz vor Formeln (Notizen, Artikelnamen, Schlagzeilen) | Zellen wie `=HYPERLINK(…)` werden in Excel/LibreOffice als Formel ausgeführt | behoben: vorangestelltes `'` bei `= + - @ Tab CR`, beim Einlesen wieder entfernt |
| S4 | mittel | Linux: Datenordner, `widgets.json` und `secrets.json` mit Standardrechten (für alle Benutzer lesbar) | Andere Konten auf dem Rechner konnten Portfolio, Buchungen und API-Schlüssel lesen | behoben: Ordner 700, `secrets.json` 600 |
| S5 | niedrig | KDE-Widget: eigener Dateipfad in doppelten Anführungszeichen an die Shell | `$(…)` oder Backticks im Pfad wären ausgeführt worden | behoben: einfache Anführungszeichen (`shellQuote`) |
| S6 | niedrig | KDE-Widget zeigte Texte im Automatikmodus (HTML wird erkannt) | Schlagzeilen mit HTML hätten Layout verändert oder Bilder aus dem Netz nachgeladen | behoben: `textFormat: Text.PlainText` |
| S7 | niedrig | HTML-Entitäten mit zu großen Zahlen (`&#99999999999;`) | Abbruch beim Einlesen eines Feeds oder einer Händlerseite | behoben: Ersatzzeichen (`charFromCode`), dazu `&#x…;` auf Händlerseiten |
| S8 | niedrig | Fehlermeldungen des HTTP-Pakets enthalten die Adresse samt `token=`/`apikey=` | API-Schlüssel (Finnhub, Alpha Vantage) konnten in Meldungen und `startup.log` landen | behoben: Schlüssel werden durch `***` ersetzt |
| S9 | niedrig | Antwortgröße von Seiten und Feeds unbegrenzt | sehr große Seiten belegen viel Speicher | teilweise: über 8 MB wird abgewiesen; die Antwort wird aber noch ganz geladen (Streaming-Abruf als spätere Verbesserung) |
| S10 | niedrig | Kürzel ungeprüft im Pfad der Yahoo-Abfrage | `/` oder `?` im Kürzel hätten die Abfrage verändert (nur Yahoo-Server, keine Wirkung lokal) | behoben: `safeSymbol` |
| S11 | niedrig | `install_flutter.sh` prüfte das heruntergeladene Flutter-Archiv nicht | Ein manipuliertes Archiv wäre unbemerkt geblieben | behoben: SHA-256 aus der offiziellen Versionsliste |
| S12 | niedrig | `appimagetool` wird als „continuous“-Version ohne Prüfsumme geladen (Container und `build_appimage.sh`) | Lieferkette: jede neue Fassung wird ungeprüft verwendet | offen: feste Version mit Prüfsumme festlegen (Prüfsumme hier nicht abrufbar) |
| S13 | info | Dateiendung eines gewählten Hintergrundbildes ungeprüft | ohne Wirkung (Endung kann keine Pfadzeichen enthalten), vorsorglich | behoben: `safeImageExt` |

## Ohne Befund geprüft

- Alle Abrufe laufen über `https` (Yahoo, Frankfurter, SEC, Google News, Finnhub, Alpha Vantage); kein Klartext-Verkehr.
- Keine Schlüssel oder Passwörter im Quellcode; API-Schlüssel getrennt in `secrets.json`, nicht in Sicherungen.
- Sicherung: Format wird vor dem Einlesen geprüft; fehlerhafte JSON-Dateien werden abgefangen und als `.defekt-…` beiseitegelegt.
- Android: Widget-Empfänger nicht exportiert, Konfigurationsseite nur wie von Android verlangt; `PendingIntent` unveränderlich (`FLAG_IMMUTABLE`).
- Webansicht: Navigation nur zu TradingView, alles andere geht in den Browser (jetzt zusätzlich nur `http`/`https`).
- SEC: User-Agent mit Kontakt, Abruf nur auf Knopfdruck (Regel höchstens 10 Abrufe je Sekunde eingehalten).
- Händlerseiten: Abruf nur auf Knopfdruck, Ergebnis wird vor dem Speichern angezeigt.

## Aktualität der Pakete

| Paket | erlaubt in pubspec.yaml | aktuell veröffentlicht | Bewertung |
| --- | --- | --- | --- |
| Flutter (stable) | ab 3.22 | 3.50.1 | `build_on_host.sh` lädt immer das aktuelle stable |
| http | ^1.2.0 | 1.6.0 | aktuell (wird beim Bau gewählt) |
| path_provider | ^2.1.0 | 2.1.6 | aktuell |
| path_provider_android | fest < 2.3 (Override seit 0.3.2) | 2.3.1 | **bewusst veraltet** wegen Startfehler „ClassNotFoundException“ in 2.3.0; prüfen, ob 2.3.1 ihn behebt |
| url_launcher | ^6.3.0 | 6.3.3 | aktuell |
| webview_flutter | ^4.8.0 | 4.14.1 | aktuell |
| fl_chart | 0.68 bis < 2.0 | 1.3.2 | aktuell |
| file_picker | 8 bis < 11 | 13.4.1 | **zwei Hauptversionen zurück**; 13.x braucht Flutter ≥ 3.38 und hat Änderungen an der Schnittstelle |
| home_widget | 0.7 bis < 1.0 | 0.10.0 | aktuell |
| window_manager | 0.4 bis < 1.0 | 0.7.1 | aktuell (0.7 nutzt intern nativeapi statt screen_retriever) |
| pdf | ^3.11.0 | 3.13.1 | aktuell |
| flutter_lints (nur Entwicklung) | ^5.0.0 | 6.0.0 | eine Hauptversion zurück, ohne Einfluss auf die App |

Bekannte Schwachstellen: In der GitHub Advisory Database betrifft keiner der 14 Pub-Einträge die verwendeten Pakete
in den erlaubten Versionen (`http` vor 0.13.3 und `archive` vor 3.3.8 sind durch die Versionsgrenzen ausgeschlossen).
Schwachstellen in der Flutter-Engine und in der Android-Webansicht werden über Flutter-Updates bzw. die
System-Webansicht (Google Play) behoben – daher immer mit aktuellem Flutter bauen.

## Offene Punkte

1. S12: `appimagetool` auf eine feste Version mit Prüfsumme festlegen.
2. file_picker auf 13.x anheben (Entscheidung offen, Code-Anpassung und Test nötig).
3. path_provider_android: Override aufheben, wenn 2.3.1 auf dem Gerät ohne Startfehler läuft (Test auf Android nötig).
4. S9: Abrufe als Datenstrom mit Abbruch bei 8 MB.
5. Nach dem Bau `flutter test` (54 Tests) und `flutter pub outdated` ausführen und das Ergebnis ins Protokoll übernehmen.

## Nachtrag 0.9.0 (06.12.2026)

| Nr. | Stand 0.9.0 |
| --- | --- |
| S9 | behoben: `limitedGet` begrenzt jede Antwort schon beim Laden (Content-Length und laufende Zählung) auf 8 MB; Zeitgrenze für Verbindungsaufbau und jede Pause zwischen Datenblöcken. Tests: `test/download_limit_test.dart` |
| S12 | weitgehend behoben: appimagetool 1.9.1 mit SHA-256-Prüfsumme (x86_64, aarch64). Offen: appimagetool lädt die AppImage-Laufzeit (type2-runtime) weiter ohne feste Version von GitHub |
| neu | Datenschutz: Android-Sicherung der App-Daten abgeschaltet (`allowBackup=false`, Datenübertragungsregeln); Komplettsicherung optional mit Kennwort (PBKDF2-HMAC-SHA256 600 000 + AES-256-GCM, `pointycastle` 4) |

## Nachtrag 0.10.0 (09.12.2026)

| Nr. | Stand 0.10.0 |
| --- | --- |
| S9 | Ausnahme: Geschäftszahlen großer Firmen sind größer als 8 MB. Die Grenze von 40 MB gilt nur für `data.sec.gov` und `filings.xbrl.org` (`largeDataHosts`) sowie für das Speichern eines Berichts als PDF (nur https, Inhalt muss mit `%PDF-` beginnen). Alle anderen Abrufe bleiben bei 8 MB |
| neu | Gespeicherte Berichte: Dateiname bereinigt (`safeFileName`, keine Pfadtrenner, kein führender Punkt), Ablage nur im Ordner `berichte/<Position>` des Datenordners; nicht in der Sicherung. Links aus SEC/ESEF/eigenen Einträgen öffnen nur als http(s) (`safeWebUri`) |
| neu | Neue Gegenstellen (nur auf Knopfdruck): SEC (`data.sec.gov`), GLEIF (`api.gleif.org`), filings.xbrl.org, Wikipedia. Gesendet werden Kürzel, ISIN, LEI bzw. Firmenname; Hinweis in Diagnose und Einstellungen ergänzt |
| neu | Keine neue Bibliothek |

## Nachtrag 0.11.0 – Datenquellen (13.12.2026)

| Punkt | Umsetzung |
| --- | --- |
| Schlüssel im Klartext (`secrets.json`) | ab 0.11.0 im Schlüsselspeicher (flutter_secure_storage: libsecret / Windows Credential Manager / Android verschlüsselt); Datei wird nach erfolgreicher Übernahme gelöscht (U167, U169) |
| Schlüssel in Meldungen | `registerSecret` – jeder geladene Schlüssel wird in `redactSecrets` auch ohne Parameternamen ersetzt (Kopfzeilen, Pfade); Anbieterfehler laufen durch `redactSecrets` bevor sie gespeichert oder angezeigt werden |
| Schlüssel in Sicherung/Export | nicht enthalten (B123); `provider-state.json` enthält keine Schlüssel |
| Kein geteilter Zugang | kein Schlüssel im Code, kein Zwischenserver; Abrufe nur vom Gerät, nur https (`rawGet` lehnt andere Schemata ab) |
| Händlerprofil-Import | JSON ≤ 256 KB, nur https-Adressen, Name ≤ 80 Zeichen, ≤ 50 Seiten, ≤ 200 Produkte, Metall aus fester Liste; importierte Profile sind aus und brauchen Bestätigung |
| Pakete | `tool/check_package.sh` stellt beim Bau sicher, dass keine Beispielprofile und keine Adressen früher voreingerichteter Händler im Paket sind |
| Abrufbremse | Mindestabstand, Tageslimit, Pause nach HTTP 429 – schützt vor Sperren durch Anbieter |
| Restrisiko | Yahoo-Nutzungsbedingungen untersagen automatisierte Abrufe; HeimTicker macht dies sichtbar, löst es aber nicht (Verantwortung beim Nutzer, siehe NUTZUNGSHINWEISE.md) |
