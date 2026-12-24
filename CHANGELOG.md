# Änderungen

Der erste erhaltene Quellstand (0.1.0) stammt vom **15. November 2026**. Die älteren Versionsdaten bezeichnen interne Entwicklungsstände.

## 0.14.4 – 24.12.2026 – Bestandsvergleich und Versionsanzeige

- Die Einstellungen zeigen Version und Buildnummer an. Android liest beide direkt aus dem installierten Paket.
- „Mein Portfolio“ vergleicht den heutigen Bestand mit denselben Kaufbeträgen im eingestellten Benchmark. Teilverkäufe zählen anteilig. Fehlen passende Kurse, erscheint ein Hinweis statt eines Schätzwerts.

## 0.14.1 – 22.12.2026 – Erste öffentliche Beta

- Widget-Assistent mit Inhalt, Umfang, Darstellung und Format. Zu kleine Rastergrößen sind gesperrt.
- Auswahl von Vergleichsmaßstab, Firmenbereichen und Spezialanalysen; Übergabe aus den Fachansichten.
- Vorschau und Dashboard nutzen ein gemeinsames Raster. Lange Werte und der Wechsel von Ampel zu Chart sind korrigiert.
- Android: gleiche App-ID und Release-Signatur wie 0.14.0, kein erneuter Schlüsselwechsel.

## 0.14.0 – 22.12.2026 – Interne Beta

- Bestand und Simulation: Stichtage, Gebühren, Ganzstücke und gespeicherte Bruchstückauswahl korrigiert.
- Einheitliche Widget-Zeiträume und separate Android-Widget-Verwaltung in den Einstellungen.
- „Max“ berücksichtigt die früheste Beschaffung; fehlende Yahoo-Tageskurse je Position ergänzen, ohne manuelle Preise zu ersetzen.

- Diagramme: Datum, Kurzbezeichnung und Wert statt logarithmischer Rohwerte. Vergleichsindex in Punkten statt Euro.
- Komplettsicherung vor dem Ersetzen des Bestandes auf Lesbarkeit prüfen. Android-Signaturwechsel: siehe `docs/Android-Wechsel-0.14.0.md`.

## 0.13.0 – 20.12.2026 – Geschäftszahlen neu

- Sechs Abschnitte mit Frage, einklappbar und umsortierbar; Farben nach Bedeutung
- Fluss vom Umsatz zum Gewinn (Sankey) und Wasserfall; Jahr/Quartal/TTM; Vorjahresvergleich
- Margen, Kostenquoten, Wachstum, Cashflow-Wasserfall, Cash-Conversion, ROE/ROA, Verwässerung, Ausschüttungsquote
- Bilanzstruktur, Nettoverschuldung, Piotroski F-Score, Altman Z-Score
- Neue Berichtsposten aus SEC und ESEF; Wiki-Artikel

## 0.12.0 – 15.12.2026 – Firmen-Chart: Zukunft, Bestand, Simulation

- Zukunftsbereich im Firmen-Chart (aus, 3M, 6M, 1J, 2J, bis Ende der letzten Marke); Marken in die Zukunft
- Skala automatisch oder fest je Firma
- Marken einfügen und direkt im Chart an Ecken/Endpunkten ziehen (Preis × Zeitraum)
- Reiter Bestand: Ø Einstand inkl. Gebühren, Gewinnschwelle, Buchungen
- Reiter Simulation: Nachkauf in Zone 1, Komplettverkauf in Zone 2, Szenarien je Firma
- Build-Workflow: libsecret, optionale APK-Signierung über Repository-Secrets

## 0.11.0 – 13.12.2026 – Datenquellen austauschbar

- Einstellungen › Datenquellen: Quelle je Datenart (Kurse/Historie, Suche, Wechselkurse, Edelmetall)
- Yahoo Finance als persönliche Konfiguration mit Hinweis auf Nutzungsbedingungen und automatisierte Abfrage;
  bestehende Installationen laufen weiter; Schlüsselfeld vorbereitet (ggf. muss ein Schlüssel ergänzt werden)
- EODHD, Alpha Vantage, Twelve Data mit eigenem Schlüssel; Wechselkurse weiter EZB über Frankfurter
- API-Schlüssel im Schlüsselspeicher, nie in Sicherung, Export, Protokoll, Fehlermeldung
- Keine voreingerichteten Händler; Händlerprofile importieren/exportieren; bisherige Seiten werden übernommen
- Abrufbremse mit Pause nach HTTP 429; Quelle und Stand je Kurs; Symbol je Anbieter im Wertformular
- Nutzungshinweis beim ersten Start; NUTZUNGSHINWEISE.md
- Linux: neue Abhängigkeit libsecret

Frühere Versionen ab 0.1.0: siehe [Versionsgeschichte in der README](README.md).
