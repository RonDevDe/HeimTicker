<p align="center"><img src="branding/hometicker_icon_1024.png" width="94" alt="HeimTicker – Haus mit Kurspfeil"></p>
<h1 align="center">HeimTicker</h1>
<p align="center"><strong>Aktien, ETFs und Edelmetalle im eigenen Depot verfolgen.</strong><br>Für Windows 11, Linux und Android · Open Source · Kein HeimTicker-Konto</p>

<p align="center"><a href="https://github.com/RonDevDe/HeimTicker/releases/tag/v0.14.4"><strong>Beta 0.14.4 herunterladen</strong></a> · <a href="#einstieg">Erste Schritte</a> · <a href="https://github.com/RonDevDe/HeimTicker/issues/new">Feedback geben</a></p>

![Testdepot im Design Abendglut: Depotwert, Einstand und Verlauf im Vergleich zu einem ETF](docs/bilder/dashboard.png)

Wie hat sich dein Depot seit dem ersten Kauf entwickelt? Wähle einen ETF als Vergleich und sieh dir beide Verläufe für denselben Zeitraum an. Die Bilder zeigen ein **Testdepot**, keine Anlageempfehlungen.

**In Entwicklung seit November 2026.** Der erste erhaltene Quellstand stammt vom 15. November. Am 22. Dezember 2026 erschien die [erste öffentliche Beta](https://github.com/RonDevDe/HeimTicker/releases/tag/v0.14.1).

## Downloads · Beta 0.14.4

Wähle die Datei für dein Gerät. Für die Installation brauchst du weder Git noch Flutter.

| System | Direktdownload | Installation |
| :--- | :--- | :--- |
| Windows 11 · x64 | [**Setup.exe**](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/heimticker-0.14.4-setup.exe) | Doppelklick. Ohne Authenticode-Signatur kann Windows warnen. |
| Android · ARM64 + x86_64 | [**APK**](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/heimticker-0.14.4-arm64-x86_64.apk) | Auf Smartphone oder Tablet öffnen. Update-Hinweis unten beachten. |
| Ubuntu / Linux Mint · x64 | [**DEB**](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/heimticker_0.14.4_amd64.deb) | Mit der Paketverwaltung öffnen. |
| Fedora · x64 | [**RPM**](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/heimticker-0.14.4-1.x86_64.rpm) | Mit der Paketverwaltung öffnen. |
| Linux · x64 | [**AppImage**](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/HeimTicker-0.14.4-x86_64.AppImage) | Als ausführbar markieren und starten. |
| KDE Plasma 6 | [**Plasmoid**](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/heimticker-widget-0.14.4.plasmoid) | Optionales Widget, kein Ersatz für die App. |

[SHA-256-Prüfsummen](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/SHA256SUMS.txt) · [Quellcode der Beta](https://github.com/RonDevDe/HeimTicker/releases/download/v0.14.4/HeimTicker-0.14.4-Quellcode.zip) · [Alle Versionen](https://github.com/RonDevDe/HeimTicker/releases)

Vor dem Versionswechsel empfiehlt sich eine Vollsicherung außerhalb der App. Bei älteren Android-Testsignaturen bitte vor einer Deinstallation die [Wechselanleitung](docs/Android-Wechsel-0.14.1.md) beachten.

## Einstieg

1. **Bestand erfassen.** Trage einen ersten Kauf mit Datum, Stückzahl und Preis ein oder [importiere deine Buchungen per CSV](docs/CSV-Formate.md).
2. **Entwicklung vergleichen.** Wähle Zeitraum und Vergleichswert, etwa einen ETF auf den MSCI World oder FTSE All-World. Die Kursvergleiche rechnen Ausschüttungen nicht als wiederangelegt ein. Unter „Mein Portfolio“ siehst du, was dieselben Kaufbeträge heute im gewählten Vergleichswert wert wären. Teilverkäufe reduzieren den Vergleich anteilig.
3. **Übersicht gestalten.** Lege fest, welche Positionen, Listen oder Analysen du sehen möchtest. Android-Widgets kannst du unabhängig vom Dashboard einrichten.

![Widget-Editor: links die Vorschau, rechts Zeitraum, Analyse und Benchmark](docs/bilder/widget.png)

### Vom Depot zur einzelnen Firma

Wie viel Geld bleibt nach Investitionen übrig? Das Firmenprofil zeigt den freien Cashflow über mehrere Jahre. In der Simulation kannst du alternative Käufe und Verkäufe durchspielen, ohne deinen tatsächlichen Bestand zu ändern.

![NVIDIA im Geschäftsjahr 2026: operativer und freier Cashflow, Dividenden und Aktienrückkäufe](docs/bilder/cashflow.png)

### Daten und Datenschutz

HeimTicker speichert dein Depot lokal auf deinem Gerät. Du brauchst keinen eigenen Server. Für Kurse, Nachrichten und Firmendaten kontaktiert die App externe Anbieter. Dabei können diese deine IP-Adresse und angefragte Wertpapiersymbole sehen. Prüfe vor dem Abruf die [Datenquellen](docs/Datenquellen_HeimTicker.md) und [Nutzungsbedingungen](NUTZUNGSHINWEISE.md). Komplettsicherungen kannst du mit einem Kennwort verschlüsseln.

### Die Beta testen

Bei manchen Firmenprofilen kann ein Zertifikatsfehler auftreten. Auf kleinen Kacheln können sich Datumsangaben überlappen. Weitere Hinweise zum Teststand stehen in den [Release-Notizen](https://github.com/RonDevDe/HeimTicker/releases/tag/v0.14.4).

[**Fehler melden oder Verbesserung vorschlagen**](https://github.com/RonDevDe/HeimTicker/issues/new) · Nenne bitte System, App-Version, Schritte und das erwartete Ergebnis. GitHub-Issues sind öffentlich. Bitte keine echten Depotdaten, Sicherungen oder Zugangsdaten hochladen.

[GPL-3.0-or-later](LICENSE) · [Drittanbieter-Lizenzen](THIRD_PARTY_LICENSES.md) · [Änderungsprotokoll](CHANGELOG.md)

<details>
<summary><strong>Versionsgeschichte seit November 2026 und ausführliche Funktionsübersicht</strong></summary>

Die Daten vor 0.14.1 bezeichnen interne Entwicklungsstände, keine GitHub-Veröffentlichungen. Sie sind anhand der Quellarchive und Projektdokumentation rekonstruiert. Für 0.4.1 ist der Zeitraum anhand der benachbarten Versionen geschätzt.


## 0.14.4 – 24.12.2026 – Bestandsvergleich und Versionsanzeige

- Die Einstellungen zeigen Version und Buildnummer an. Android liest beide direkt aus dem installierten Paket.
- „Mein Portfolio“ vergleicht den heutigen Bestand mit denselben Kaufbeträgen im eingestellten Benchmark. Teilverkäufe zählen anteilig. Fehlen passende Kurse, erscheint ein Hinweis statt eines Schätzwerts.

## 0.14.1 · 22.12.2026 – Widgets konfigurieren

1. **Inhalt:** fachlichen Bereich auswählen, etwa Portfolio, Entwicklung, Analysen oder Firmenbewertung.
2. **Umfang:** Position, Gruppe oder Unternehmen festlegen.
3. **Darstellung:** Sicht und passenden Zeitraum einstellen. Für Vergleiche den globalen Maßstab übernehmen oder einen eigenen wählen.
4. **Format:** Titel, Größe und Erscheinungsbild prüfen. Zu kleine Rastergrößen sind deaktiviert. Android-Launcher können von der App-Vorschau abweichen.

Unter Einstellungen → Analysen lässt sich der globale Vergleichsmaßstab ändern. Für neue Installationen dient der Vanguard FTSE All-World (VWCE.DE) als Vergleichs-ETF. Anschließend die Kurse aktualisieren. Ein ETF ist nicht der Index selbst. Der Vergleich von Schlusskursen ist keine Gesamtrendite mit wiederangelegten Ausschüttungen.

## 0.14.0 · 22.12.2026 – Bestände und Kursverläufe

- Stichtage und Gebühren in der Bestandsrechnung korrigiert, fehlende Tageskurse nachladbar gemacht und die Android-Widgets vom Dashboard getrennt. [Weitere Änderungen](CHANGELOG.md)

## Neu in 0.13.0 · 20.12.2026 – Geschäftszahlen neu

- **Sechs Abschnitte mit Frage** (Analysen › Firmen › Wert › Geschäftszahlen): Wachstum · Vom Umsatz zum Gewinn · Cash ·
  Je Aktie · Bilanz · Bewertung – einklappbar, Reihenfolge über „Abschnitte ordnen“ (auch in den Einstellungen).
- **Eigene Farben nach Bedeutung:** Erlöse Eisblau, Ergebnisse Salbeigrün, Kosten Ocker-Abstufungen, Rot nur für Verlust.
- **Fluss vom Umsatz zum Gewinn** (Sankey) und **Wasserfall** umschaltbar; Jahr, Quartal oder letzte 4 Quartale;
  Vergleich mit dem Vorjahr; Knoten und Bänder antippen zeigt Betrag und Anteil am Umsatz. Fehlende Posten als
  „Sonstiges“ (Rest) gekennzeichnet; Gesamtkostenverfahren (Material/Personal/Abschreibungen) wird erkannt.
- **Weitere Auswertungen:** Umsatzwachstum, Margen, Kostenquoten, Cashflow-Wasserfall, Cash-Conversion, ROE/ROA,
  Verwässerung/Rückkauf, Ausschüttungsquote, Bilanzstruktur, Nettoverschuldung/EBITDA, Liquidität,
  Piotroski F-Score und Altman Z-Score (je Prüfpunkt antippbar).
- Neue Berichtsposten (Herstellkosten, F&E, Vertrieb/Verwaltung, Steuern, Abschreibungen, Dividenden, Rückkäufe,
  Umlaufvermögen u. a.) aus SEC und ESEF; als eigene Werte eintragbar und im CSV-Export. Wiki-Artikel zu allen neuen Kennzahlen.

## Neu in 0.12.0 · 15.12.2026 – Firmen-Chart: Zukunft, Bestand, Simulation

- **Zukunftsbereich im Chart** (Analysen › Firmen › Chart): „Zukunft“ aus, 3M, 6M, 1J, 2J oder „bis letzte Marke“.
  Zonen, Linien, Waagerechte und Beschriftungen lassen sich über „heute“ hinaus zeichnen; die Zeitachse läuft mit.
- **Skala** automatisch (Kurse, Marken, Ø Einstand, Gewinnschwelle) oder fest mit eigener Unter-/Obergrenze je Firma.
- **Marken direkt im Chart bearbeiten:** „Einfügen ▾“ (Linie, Waagerechte, Zone, Beschriftung), dann im Modus
  „Bearbeiten“ Endpunkte bzw. Ecken über Preis und Zeitraum ziehen; die Mitte verschiebt die ganze Marke.
- **Reiter Bestand:** Stück, Ø Einstand inkl. Kaufgebühren (Durchschnittsmethode), Wert und Ergebnis nach
  Verkaufsgebühr, Gewinnschwelle je Stück, Buchungen der Aktie.
- **Reiter Simulation:** Nachkauf in Zone 1 (Unterkante/Mitte/Oberkante, Teilkäufe, Stück oder Betrag), kompletter
  Verkauf in Zone 2; Kaufgebühr aus Ø der Käufe, letztem Kauf oder eigenem Wert; Ergebnis ohne/mit Nachkauf,
  Gewinnschwelle im Chart, Szenarien je Firma speichern. Keine Anlageberatung, ohne Steuern.

## Neu in 0.11.0 · 13.12.2026 – Datenquellen austauschbar

- **Einstellungen › Datenquellen:** Quelle je Datenart wählbar – Kurse und Historie, Wertsuche, Wechselkurse,
  Edelmetall-Bezugskurse. Wechseln lädt nur neue Kurse; Positionen, Buchungen und Historie bleiben.
- **Yahoo Finance** ist voreingestellt, aber eine **persönliche Konfiguration**: beim ersten Start (bzw. einmal nach
  dem Update) mit Hinweis auf die Nutzungsbedingungen und die automatisierte Abfrage. Bestehende Installationen
  laufen mit Yahoo weiter wie bisher. Ein Feld für einen API-Schlüssel ist vorbereitet, falls Yahoo künftig einen
  verlangt.
- **Weitere Anbieter mit eigenem, persönlichem Schlüssel:** EODHD, Alpha Vantage, Twelve Data – je mit Link zu den
  Bedingungen, „Schlüssel beantragen“ und „Verbindung testen“. Wechselkurse weiter EZB über frankfurter.dev.
- **Schlüssel im Schlüsselspeicher** des Systems (Linux: libsecret), nie in Sicherung, Export, Protokoll oder
  Fehlermeldung. Die bisherige secrets.json wird übernommen und gelöscht.
- **Keine voreingerichteten Händler mehr.** Händlerprofile (JSON) zum Importieren; Format und fiktives Beispiel unter
  `examples/haendler/` (nicht im Paket). Bisher eingetragene Händlerseiten werden als Profil „Bisherige
  Händlerseiten“ übernommen und funktionieren wie bisher. Erfasste Händlerpreise bleiben unverändert.
- **Abrufbremse:** Abstand und Tageskontingent je Anbieter, nach HTTP 429 wachsende Pause; Quelle und Stand je Kurs
  auf der Wertseite, Anbieterzustand in der Diagnose. Kein automatischer Wechsel der Quelle.
- Je Wert lässt sich das Symbol für andere Anbieter festlegen (automatisch: SAP.DE → SAP.XETRA usw.).
- Nutzungshinweise: `NUTZUNGSHINWEISE.md` (auch in der App).

## Neu in 0.10.0 · 08.–09.12.2026

- **Firmenbewertung** (Analysen › Firmen): unter „Listen“ je Aktie das Firmen-Symbol einschalten, für eine ganze
  Liste „Firmenbewertung für alle Aktien“ oder für alle Favoriten. Geladen wird nur auf Knopfdruck.
- **Firmenseite** mit sechs Reitern: Übersicht (Marktkapitalisierung, KGV, KUV/KBV, FCF-Rendite, Dividende, ROE,
  Margen, Wachstum, EV/EBIT – je mit Quelle; Profil aus Wikipedia), Chart, Kennzahlen, Berichte, Nachrichten, Bewertung.
- **Kennzahlen-Verläufe** je Geschäftsjahr oder Quartal (Achse nach Geschäftsjahr, umschaltbar), KGV-Verlauf 5 Jahre,
  eigene Werte und KGV-Schätzungen, CSV.
- **Quellen:** US-Firmen SEC (Zahlen und Berichtsliste mit 10-K/10-Q/8-K), EU-Firmen ESEF-Jahresberichte über
  GLEIF und filings.xbrl.org. Standard 10 Jahre (einstellbar).
- **Chart:** 200-/50-Tage-Linie, RSI, Fibonacci automatisch, Allzeithoch, eigene Linien, Zonen und Beschriftungen
  (z. B. Elliott-Wellen), 4-Stunden-Kerzen.
- **Ampel** aus Wachstum, Profitabilität, Bewertung, Bilanz, Dividende und Trend (Regeln im Wiki).

## Neu in 0.9.1 · 08.12.2026

- **Edelmetall – Händlerlinien bleiben aktuell:** Gibt es nach dem letzten Stichtag einer Größe neuere Händlerpreise
  **anderer Größen im Bestand**, überträgt HeimTicker deren Veränderung auf die eigene Größe (gepunktete Linie).
  Der eigene Aufschlag bleibt erhalten – ein Barren wird nicht mit dem Münzaufschlag bewertet.
- **Händlerpreise abrufen:** Die Tabelle enthält automatisch alle Größen deines Bestands, dazu Gold 1 oz, 50 g, 100 g
  und Silber 500 g.
- **Hinweis unter der Grafik:** letzter Stichtag der Gewichtsklasse, ab wann fortgeschrieben bzw. übertragen wird und
  wie viele Händlerpreise nur für die Spanne zählen. Legende: Händlerpreis = ▲.

## Neu in 0.9.0 · 06.12.2026

- **Portfolio-Werte:** Ganz oben stehen jetzt **Investiert** (Einstand der gehaltenen Stücke nach Durchschnittskosten),
  **Verkaufswert** (Edelmetall: Händler kauft; Aktien/ETF: Kurs, optional abzüglich Verkaufsgebühr) und
  **Wiederbeschaffungswert** (Edelmetall: Händler verkauft) – je mit Gewinn/Verlust in € und %.
- **Bestand:** Oben frei zuschaltbar Zusammenfassung, Entwicklung und Aufteilung; darunter der Einzelbestand (zuklappbar).
  Am Handy bekommt der Name die ganze Breite, rechts stehen Wert, G/V € und G/V %.
- **Bewertung Edelmetall am Handy:** Bezeichnung oben, Wert darunter, Zusatz als dritte Zeile – nichts wird mehr gequetscht.
  Tabellen erscheinen am Handy als Karten (Schalter „Als Tabelle“).
- **Entwicklung:** Käufe (blau) und Verkäufe (grün/rot) als Balken in der Linie, die den Sprung der Linie überbrücken;
  Wiederbeschaffungswert und Investiert als zuschaltbare Linien; realisierte Gewinne je Jahr.
- **Widget-Editor in drei Schritten:** 1. Inhalt (Portfolio gesamt oder je Assetklasse, Favoriten, Liste, Einzelwert,
  Nachrichten, Online-Abfrage, Edelmetall, Berichte, Wissen), 2. Darstellung (Übersicht, Detailliert mit wählbaren
  Kennzahlen, Chart, Chart gegen Benchmark, Analyse-Chart, Ampel, Fundamentaldaten), 3. Format. Bestehende Kacheln
  werden automatisch erkannt.
- **Diagnose** (Einstellungen › Über): jede Datenquelle mit letztem Abruf, letztem Wert, Quelle und Fehler.
- **Datenschutz:** Komplettsicherung optional mit Kennwort (AES-256-GCM); Android-Sicherung für HeimTicker abgeschaltet;
  Hinweis, was Datenquellen sehen. **Sicherheit:** Downloads werden schon beim Laden auf 8 MB begrenzt;
  appimagetool mit fester Version und Prüfsumme.
- **Vergleich:** Ein jüngerer Wert in einer Liste verkürzt den gewählten Zeitraum nicht mehr; er beginnt später und ist
  mit „vollständige Daten nicht verfügbar“ gekennzeichnet (nicht in Gruppe und Rendite-Kennzahlen).
- **Bau:** `build_on_host.sh` und `build_apk.sh` prüfen vorher mit `flutter analyze` und `flutter test` und brechen bei Fehlern ab.

## Neu in 0.8.1 · 04.12.2026

- **Händlerimport:** Der höhere Preis eines Artikels ist immer „Händler verkauft“, der niedrigere „Händler kauft“ –
  egal wie die Seite sie beschriftet. Nennt die Seite beide Preise, werden beide übernommen (auch wenn die
  strukturierten Daten nur einen enthalten); Verkaufs- und Ankaufseite desselben Artikels werden zusammengeführt.
- **Metallkurse:** Bleibt der Terminkurs (GC=F usw.) stehen oder fällt aus, hängt HeimTicker den Spotkurs
  (XAUUSD=X usw.) an. Die Positionsseite zeigt Stand und Quelle; älter als 4 Tage → Hinweis.
- **Automatisch aktualisieren:** Kurse und Metallpreise alle 30 Minuten, solange die App offen ist.

## Neu in 0.8.0 · 03.12.2026

- **Zwölf Größen** für Kacheln und Widgets: 2 × 1 bis 4 × 4 (Spalten × Zeilen). Jeder Kachel-Typ hat eine
  Mindestgröße; kleinere Größen sind im Editor ausgegraut. Ältere zu kleine Kacheln werden beim Start angehoben.
- **Titel und Schrift:** Titel ein/aus, Titelgröße klein/normal/groß, Schrift des Inhalts klein/normal/groß/automatisch
  (wächst mit der Kachel), kompakte Kopfzeile. Gilt in der App, im Android-Widget und im KDE-Widget.
- **Dashboard als Raster** (4 Spalten auf dem Handy, mehr am Desktop) mit **Bearbeiten-Modus** (✎ oben oder lange drücken):
  Kacheln am Griff ziehen oder mit ‹ › verschieben, Größe direkt wählen, aus dem Dashboard nehmen.
- Kacheln kürzen ihren Inhalt passend zur Höhe (erst Zeilen, dann Chart) – Android nach der echten Größe im Launcher.

## Neu in 0.7.3 · 02.12.2026

- **Alle Bestandsänderungen im Chart:** Positionsseite (Kursverlauf und Edelmetall-Grafik) und Analysen › Einzelwert
  zeigen jeden Kauf im sichtbaren Zeitraum (blaue Linie und Punkt) – 0.7.2 zeigte bei Edelmetall nur Käufe der
  Hauptgröße. Neu: Verkäufe mit Gewinn grün, mit Verlust rot (Ergebnis nach Durchschnittskosten inkl. Gebühren,
  wie im Verkaufsbericht). Erklärung unter dem Chart.

## Neu in 0.7.2 · 02.12.2026

- **Käufe im Chart:** Positionsseite (Kursverlauf und Edelmetall-Grafik) und Analysen › Einzelwert zeigen jeden Kauf als
  dünne senkrechte blaue Linie mit blauem Punkt beim Kaufpreis.
- **Designs aus Heimora:** Abendglut (dunkles Orange, Hintergrund Golden Gate bei Sonnenuntergang), Schiefer (grau),
  Gletscher (hellblau), Lavendel (violett); Hintergrund „Golden Gate“ auch für andere Designs wählbar.
- **file_picker 13** (vorher 8–10): Datei öffnen/speichern unter Linux über das Desktop-Portal (KDE/GNOME-Dialog),
  Dateien über 40 MB werden nicht eingelesen. Bauen braucht Flutter 3.38 oder neuer.

## Neu in 0.7.1 · 02.12.2026 – Sicherheitsprüfung

- Links aus Nachrichten und Händlerseiten öffnen nur noch http/https-Adressen.
- CSV-Exporte schützen vor Formeln beim Öffnen in Excel/LibreOffice (vorangestelltes ' bei = + - @).
- Linux: Datenordner und `secrets.json` nur für den eigenen Benutzer lesbar.
- Fremde Seiten und Feeds mit kaputten HTML-Entitäten führen nicht mehr zum Abbruch; Antworten über 8 MB werden abgewiesen.
- Online-Chart und Kursabruf nehmen nur gültige Börsenkürzel; KDE-Widget zeigt Texte nur als reinen Text.
- Fehlermeldungen enthalten keine API-Schlüssel mehr; Flutter-Download wird per Prüfsumme geprüft.
- Lizenz GPL-3.0-or-later (`LICENSE`, `THIRD_PARTY_LICENSES.md`).

## Neu in 0.7.0 · 20.11.2026

- **Fehlerbehebung Edelmetall:** Jeder Kauf zählt mit seinem eigenen Gewicht – Positionen mit verschiedenen Größen
  werden bei allen Metallen nicht mehr zu hoch (oder zu niedrig) bewertet.
- Positionsseite: Fenster **Buchungen** (Tabelle mit Summen), **Händlerpreise**, **Bewertung je Kauf**;
  Bestand › **Bewertungsdetails Edelmetall**.
- Händlerpreise mit Verkaufs- und Ankaufseite, Seiten im Dialog ergänzen, Übernahme als Stichtagspreise.
- **Wissen:** Mini-Wiki mit 24 Artikeln zu Analysen, Bewertungen und Kennzahlen, „?“ an den Kennzahlen,
  eigene Artikel und Notizen.

## Neu in 0.6.2 · 20.11.2026

- **Händler kauft** wird geschätzt, wenn eine Händlerseite nur Verkaufspreise zeigt (Verkauf bei Gold 16 %, bei Silber
  27 % über Ankauf, änderbar); Händlerseiten können als Ankaufseite markiert werden.
- Händlerpreis-Dialog mit **CSV importieren** und **Fehlende Preise schätzen**.
- **Gewicht** in der Summenzeile der Bestandsliste und je Kauf im Beschaffungsbericht.

## Neu in 0.6.1 · 20.11.2026

- **Gold wie Silber:** Edelmetall-Positionen nach Börsenkurs (GC=F je Unze) lassen sich per Knopf mit Vorschau auf
  Bewertung nach Gewicht umstellen – behebt die Überbewertung.
- **Kupfer** (HG=F je Pfund → €/g) mit Händlerpreisen und Seitenimport.
- **Gewicht** in Bestand, Portfolio-Entwicklung und Berichten (g, ab 1 kg in kg); Ø Einstand je Gramm; Online-Preis je
  Unze und je Gramm.
- Händler-CSV meldet die Wirkung je Position und ersetzt doppelte Zeilen.

## Neu in 0.6.0 · 20.11.2026

- Neuer Name **HeimTicker** (bis 0.5.1 HomeTicker); Logo und Daten bleiben, das Paket `heimticker` ersetzt `hometicker`.
- **Edelmetall nach Gewicht:** Online-Preis (Börse je Feinunze ÷ 31,1035 g) gegen Händlerpreise; Kaufpreise zählen als
  Stichtag „Händler verkauft“; Bewertung zu „Händler kauft“; zwischen Stichtagen gleitend, danach fortgeschrieben,
  davor Pauschalabweichung; Goldkonto (Online-Beschaffung) zum Online-Preis.
- **Händlerpreise erfassen** als Tabelle je Größe (1, 2, 2,5, 5, 10, 20 g …) mit Ø €/g, Abweichung und Spanne;
  Händlerseite öffnen oder auslesen (pro aurum, Ophirum) – erst prüfen, dann speichern.
- **Grafik mit drei Linien** (Online, Händler verkauft, Händler kauft), Käufe markiert, je g / je Stück / Gesamt.
- **Einstand** nach Durchschnittskosten, Gesamtkaufpreis in Buchungen, Plausibilitätsprüfung mit Warnsymbol.
- Seiten unten nicht mehr abgeschnitten; Sprungmarken auf der Positionsseite; Dichte „Kompakt“.

## Neu in 0.5.1 · 20.11.2026

- **Listen** (eigener Reiter): Bestand, Favoriten und eigene Listen mit Veränderung 1T/1W/1M/1J, Verlauf, Ampel, Suche.
- **Vergleich** als Start = 100, Prozent, Log, Preis oder Einzeln; Legende hebt Linien hervor.
- **Designs** aus Heimora (Klassik, Nachtblau, Dunkelwald, Hoher Kontrast, System), Hintergrundbild der Übersicht, Kachelstile.
- **Widget-Editor** mit Reitern Inhalt/Darstellung und Live-Vorschau; Stil gilt auch für Android- und KDE-Widget.
- **Berichte** (eigener Reiter): Beschaffung, Portfolio-Entwicklung (Jahr, 10 Jahre, seit Beginn, frei), Bestandsliste, Verkäufe – als PDF und CSV.
- **Assetkategorie** je Position, **Verkäufer/Herkunft** je Buchung; **Geschäftszahlen** von US-Firmen (SEC).
- **Linux-Pakete** DEB, RPM, AppImage und `.plasmoid` aus einem Ubuntu-22.04-Build; Autostart des Mini-Fensters.

## Neu in 0.4.2 · 20.11.2026

- Neuer Name **HomeTicker** und neues Logo auf allen Plattformen; „TradingView“ heißt in der App jetzt „Online-Chart“.
- Interne Kennungen bleiben, damit Updates und Daten erhalten bleiben (Details in der Installationsanleitung).

## Neu in 0.4.1 · 19.–20.11.2026

- Listen (bisher Vergleichsgruppen) per CSV importieren und exportieren, bis 20 Werte je Liste; neue Arten Rohstoff und Krypto.
- Einstellungen, Listen, Kacheln und Dashboards als JSON übertragbar (ohne Bestand und API-Schlüssel).
- Beispiel: `docs/beispiele/listen_beispiel.csv` (Rohstoffe, ETF-Portfolio, KI-Aktien, Krypto).

## Neu in 0.4.0 · 19.11.2026

- **Vergleichsgruppen** (Analysen › Vergleich), z. B. „KI-Aktien“: 2–8 Werte auf 100 normiert gegen den Vergleichsindex, gleichgewichtete Gruppe, Kennzahlentabelle, Korrelation, Kachel „Vergleich“.
- **Anzeigegröße** 70–130 % (Einstellungen › Darstellung).

## Neu in 0.3.0 · 18.11.2026

- **Nachrichten:** Schlagzeilen zu Portfolio und Favoriten (Yahoo, EQS Ad-hoc, Google News; optional Finnhub und Alpha Vantage mit Stimmungswert), Filter, Gelesen-Status, Zähler am Reiter.
- **Analysen Einzelwert:** 50/200-Tage-Linie, Bollinger, Kerzen, RSI, MACD, Indikator-Ampel mit Begründung, Volatilität, max. Rückgang, Beta/Korrelation, Saisonalität.
- **Analysen Portfolio:** zeitgewichtete Rendite gegen Vergleichsindex (Standard MSCI World), Aufteilung, Heatmap, Korrelationsmatrix, Gold/Silber-Verhältnis, Händleraufschlag.
- Online-Chart optional (Browser oder eingebettet auf Android); Kacheln „Nachrichten“ und „Analyse“.
- Datenquellen und Rechte: `docs/Datenquellen_HeimTicker.md`.

## Neu in 0.2.0 · 18.11.2026

- Yahoo-Abruf für GC=F/SI=F repariert; Kennzeichnung „je Feinunze (Terminkurs)“.
- Gold/Silber: Kauf mit Artikel und Reingewicht; Händlerkurse je Metall oder Position; Ø-Aufschlag und Ø-Spanne.
- Positionsergebnis: Invest und Verkäufe mit/ohne Gebühren, Gewinn/Verlust bei Verkauf heute.
- Mein Portfolio: Linien Wert/Invest/Verkäufe (1M, 1J, 5J, 10J, Max) und Gewinn/Verlust-Balken.
- Mehrere Dashboards, neue Kacheln (Portfolio-Chart, Kurschart, Positionen), Widget-Verwaltung; KDE-Widget mit Dashboard-Modus.

## Funktionen aus 0.1.0 · 15.11.2026

- **Bestand:** Positionen (Aktie, ETF, ETC, Fonds, physisches Edelmetall), Buchungen (Kauf, Verkauf, Dividende, Gebühr), Favoriten.
- **Kurse:** Yahoo Finance (Tageswerte 10 Jahre, davor Monatswerte), Fremdwährung mit EZB-Kursen in EUR umgerechnet.
- **Gold/Silber ohne Kurs:** Faktor-Modell über Feingewicht und Metallpreis, Stichtagspreise (Ankauf/Verkauf/Mitte), Interpolation zwischen Stichtagen, Kennzeichnung „Stichtag / abgeleitet / geschätzt“.
- **Portfolioentwicklung:** Messpunkte pro Jahr einstellbar (1, 2, 4, 12, 52, täglich); Wert, eingesetztes Kapital, Erträge, Gewinn; manuelle Werte direkt am Messpunkt erfassbar.
- **Import/Export:** Bestandsveränderungsliste, Stichtagspreise, Portfoliohistorie (CSV), Komplettsicherung (JSON) – siehe `docs/CSV-Formate.md`.
- **Kacheln/Widgets:** Favoriten, Einzelwert, Mein Portfolio – in der App, als Android-Widget, als KDE-Plasma-Miniprogramm und als Mini-Fenster (`heimticker --mini`).

</details>

## Aufbau für Entwickler

| Ordner | Inhalt |
| --- | --- |
| `lib/core` | Rechenkern (Messpunkte, Bewertung, Portfolio), CSV, Kursabruf, Datenablage, Widget-Schnappschuss |
| `lib/ui` | Oberfläche (Übersicht, Bestand, Listen, Entwicklung, Nachrichten, Analysen, Berichte, Einstellungen, Widget-Editor, Mini-Fenster) |
| `assets` | Logo, Hintergrundbilder, Schrift für PDF-Berichte (Liberation Sans, SIL OFL 1.1) |
| `test` | Dart-Tests des Rechenkerns (`flutter test`) |
| `reference` | Python-Referenz des Rechenkerns mit denselben Testfällen (`python3 -m pytest reference`) |
| `platform_overlay/android` | Android-Widget (Kotlin, Layouts) und Manifest-Ergänzung |
| `platform_overlay/plasmoid` | KDE-Plasma-6-Miniprogramm (QML) |
| `packaging` | Linux: DEB, RPM, AppImage, Plasmoid, Container-Build (Ubuntu 22.04); Inno-Setup-Installer (Windows); APK-Skript |
| `tool` | `bootstrap.sh` / `bootstrap.ps1`: Plattform-Ordner mit `flutter create` erzeugen |

Installations- und Testhinweise zur Vorversion: `docs/Installationsanleitung_HeimTicker_0.13.0_V00-01.md`, `docs/Testanleitung_HeimTicker_0.13.0_V00-01.md`. Datenquellen: `docs/Datenquellen_HeimTicker.md`.

## Hinweise

- Yahoo-Kurse sind inoffiziell; Yahoo erlaubt nur den persönlichen Gebrauch und untersagt automatisierte Abrufe – Einrichtung in eigener Verantwortung, siehe `NUTZUNGSHINWEISE.md`.
- Keine Anlage- oder Steuerberatung (auch nicht die Indikator-Ampel oder die Berichte). Werte mit Bewertungsart „geschätzt“ beruhen auf der eingestellten Standardspanne.

## Lizenz

Copyright (C) 2026 HeimTicker-Autoren

HeimTicker ist freie Software: Sie dürfen sie unter den Bedingungen der GNU General Public License,
Version 3 oder (nach Ihrer Wahl) jeder späteren Version, weitergeben und/oder ändern (GPL-3.0-or-later).
HeimTicker wird ohne jede Gewährleistung bereitgestellt. Den Lizenztext enthält `LICENSE`.

Eingebaute Fremdkomponenten, ihre Hersteller und Lizenzen: `THIRD_PARTY_LICENSES.md`.
