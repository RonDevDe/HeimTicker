# HeimTicker – CSV-Formate (Version 2, ab HeimTicker 0.2.0)

Alle Dateien: UTF-8 mit BOM, Trennzeichen Semikolon, Dezimalkomma, Datum `JJJJ-MM-TT`, Zeilenende CRLF.
Beim Import werden auch Komma als Trennzeichen und Dezimalpunkt erkannt. Spaltennamen sind nicht
groß-/kleinschreibungsabhängig, die Reihenfolge ist frei. Felder mit `;` oder `"` stehen in Anführungszeichen.

Beispiele: `docs/beispiele/` (alle Werte erfunden).

## 1. Bestandsveränderungsliste – `bestandsveraenderungen.csv`

Eine Zeile je Buchung. Fehlende Positionen legt der Import an (Stammdaten aus der ersten Zeile).
Importierte Buchungen werden ergänzt, nicht ersetzt.

| Spalte | Pflicht | Inhalt |
| --- | --- | --- |
| datum | ja | Buchungstag |
| typ | ja | `KAUF`, `VERKAUF`, `DIVIDENDE`, `GEBUEHR` |
| position_id | ja* | eindeutige Kennung; *ersatzweise isin, symbol oder name |
| name | nein | Anzeigename |
| art | nein | `AKTIE`, `ETF`, `ETC`, `FONDS`, `EDELMETALL`, `ROHSTOFF`, `KRYPTO`, `SONSTIGES` |
| isin | nein | ISIN |
| symbol | nein | Yahoo-Kurssymbol, z. B. `SAP.DE` |
| waehrung | nein | Kurswährung des Symbols (Standard EUR) |
| metall | nein | `GOLD`, `SILBER`, `PLATIN`, `PALLADIUM`, `KUPFER` (ab 0.6.1) |
| feingewicht_g | nein | Edelmetall: Reingewicht je Stück in Gramm laut Buchung (1 oz = 31,1035) |
| bewertung | nein | `KURS`, `METALL`, `MANUELL` (Standard: METALL bei Metall, sonst KURS) |
| menge | ja | Stück; bei DIVIDENDE/GEBUEHR 1 |
| preis | ja | Preis je Stück in EUR (beim Kauf inkl. Aufgeld); bei DIVIDENDE/GEBUEHR der Betrag |
| gebuehren | nein | Gebühren in EUR; bei DIVIDENDE einbehaltene Steuern |
| notiz | nein | Freitext |
| artikel | nein | Edelmetall: Artikel laut Kauf/Verkauf, z. B. „Krügerrand 1 oz“ (neu in Version 2) |
| herkunft | nein | ab 0.5.1: Verkäufer/Herkunft beim Kauf (z. B. Händler, Bank, Erbschaft) bzw. Käufer beim Verkauf; erscheint im Beschaffungsbericht. Spaltenname `verkaeufer` wird ebenfalls erkannt |
| kategorie | nein | ab 0.5.1: Assetkategorie der Position (z. B. `Aktien`, `ETF/Fonds`, `Edelmetalle`, `Rohstoffe`, `Krypto` oder eigene); leer = automatisch aus der Art. Gilt nur für neu angelegte Positionen |
| beschaffung | nein | ab 0.6.0: Edelmetall `LOKAL` (Händler, Münzen/Barren – Bewertung mit Händlerpreisen) oder `ONLINE` (Goldkonto – Bewertung zum Online-Preis); leer = LOKAL bei Bewertung METALL |
| als_stichtag | nein | ab 0.6.0: `nein` = Kauf-/Verkaufspreis nicht als Stichtagspreis verwenden (z. B. Sonderpreis, Erbschaft); leer = ja |

Dateien der Version 1 (ohne Spalte `artikel`) und ohne die Spalten `herkunft`/`kategorie`/`beschaffung`/`als_stichtag`
werden weiter gelesen.

## 2. Stichtagspreise – `stichtagspreise.csv`

| Spalte | Inhalt |
| --- | --- |
| datum | Stichtag |
| position_id | muss in HeimTicker existieren (sonst übersprungen) |
| preisart | `ANKAUF` (Händler kauft), `VERKAUF` (Händler verkauft), `MITTE`, `KURS` |
| preis | je Stück in EUR (Edelmetall: je Artikel laut `feingewicht_g`) |
| quelle | z. B. Händlername |
| feingewicht_g | ab 0.6.0, optional: Feingewicht des bepreisten Artikels; leer = wie die Position. So kann z. B. ein 1-g-Preis für eine 10-g-Position erfasst werden (Umrechnung je Gramm) |
| artikel | ab 0.6.0, optional: bepreister Artikel |
| online_eur_g | ab 0.6.0, optional: Online-Preis in € je Gramm am Stichtag (beim Erfassen gespeichert); leer = aus der Kursreihe |

## 2a. Händlerpreise Gold/Silber – `haendlerkurse.csv` (neu in Version 2)

Händlerpreis am Stichtag. Ohne `position_id` gilt er ab 0.6.0 für Positionen des Metalls **derselben
Gewichtsklasse** (Feingewicht ±5 %, umgerechnet je Gramm); Preise anderer Größen fließen nur in die Spanne
Ankauf/Verkauf ein. Mit `position_id` gilt er nur für diese Position und hat am selben Tag Vorrang.

| Spalte | Pflicht | Inhalt |
| --- | --- | --- |
| datum | ja | Stichtag |
| metall | ja | `GOLD`, `SILBER`, `PLATIN`, `PALLADIUM`, `KUPFER` (ab 0.6.1) |
| artikel | nein | z. B. „Maple Leaf 1 oz“ |
| feingewicht_g | ja | Reingewicht je Artikel in Gramm |
| ankauf | ja* | Ankaufpreis des Händlers je Artikel (er kauft von dir) |
| verkauf | ja* | Verkaufspreis des Händlers je Artikel (du kaufst) – *mindestens eines von beiden |
| haendler | nein | Händler/Quelle |
| position_id | nein | leer = gilt je Metall |
| online_eur_g | nein | ab 0.6.0: Online-Preis in € je Gramm am Stichtag (beim Erfassen gespeichert) |

## 3. Portfoliohistorie – `portfoliohistorie.csv` (nur Export)

Je Messpunkt eine Zeile pro Position und eine Zeile `GESAMT`. Wird aus 1 und 2 neu gerechnet,
deshalb kein Import.

| Spalte | Inhalt |
| --- | --- |
| datum | Messpunkt |
| position_id | Position oder `GESAMT` |
| name | Anzeigename |
| menge, preis, wert | Bestand, Preis je Stück, Wert (Positionszeilen) |
| bewertungsart | `KURS`, `MANUELL`, `STICHTAG`, `ABGELEITET`, `GESCHAETZT`, `SPOT`, `FEHLT` |
| investiert | netto eingesetztes Kapital (Käufe inkl. Gebühren minus Verkaufserlöse) – nur GESAMT |
| ertraege | Dividenden minus Gebühren-Buchungen – nur GESAMT |
| gewinn | wert − investiert + ertraege – nur GESAMT |
| kaeufe | kumulierte Käufe inkl. Gebühren – nur GESAMT (neu in Version 2) |
| verkaeufe | kumulierte Verkaufserlöse nach Gebühren – nur GESAMT (neu in Version 2) |

## 4. Komplettsicherung – `heimticker-sicherung.json`

Alle Daten inklusive Einstellungen, Händlerkurse, Kacheln und Dashboards. Kennung
`"format": "hometicker-sicherung-2"`; Sicherungen aus früheren Versionen (`tvlight-sicherung-1`, `tvlight-sicherung-2`) werden weiter gelesen.
Der Import ersetzt den gesamten Bestand (Entscheidung E2: Geräteabgleich über diese Datei).

## Formaterkennung beim Import (ab 0.2.1)

Beide Importe (Einstellungen → „Stichtagspreise importieren“ und „Händlerkurse importieren“) lesen zuerst die Kopfzeile:

| Kopfzeile enthält | erkannt als | Verhalten |
|---|---|---|
| `preisart` und `preis` | Stichtagspreise | wird als Stichtagspreise importiert – egal über welchen Knopf |
| `metall` und `ankauf`/`verkauf` | Händlerkurse | wird als Händlerkurse importiert – egal über welchen Knopf |
| sonst | – | nichts importiert, Meldung nennt gefundenes und erwartetes Format |

Stichtagspreise brauchen eine vorhandene `position_id` (z. B. `silber-dec-26`); Zeilen mit unbekannter Position werden übersprungen. Händlerkurse gelten pro Metall, `position_id` ist optional.


## Listen (ab 0.4.1)

Datei: `listen_<datum>.csv` – eine Zeile je Wert, gleiche `liste` = gleiche Liste. Beispiel: `beispiele/listen_beispiel.csv`.

| Spalte | Pflicht | Inhalt |
|---|---|---|
| `liste` | ja | Name der Liste, z. B. `KI-Aktien` |
| `name` | nein | Anzeigename; leer = Symbol |
| `symbol` | ja* | Yahoo-Symbol, z. B. `NVDA`, `SAP.DE`, `GC=F`, `BTC-EUR`. *Leer = Zeile wird gemeldet und übersprungen (z. B. nicht börsennotiert) |
| `art` | nein | `AKTIE`, `ETF`, `ETC`, `FONDS`, `ROHSTOFF`, `KRYPTO`, `SONSTIGES`; leer = aus dem Symbol (`=F` → Rohstoff, `-EUR`/`-USD` → Krypto, sonst Aktie) |
| `isin` | nein | ISIN |
| `notiz` | nein | wird beim Import nur in Meldungen verwendet |

Import ergänzt: gleichnamige Listen bekommen neue Werte dazu, vorhandene Positionen werden über das Symbol
wiederverwendet, neue als Position ohne Bestand angelegt (Kurse werden sofort geladen). Höchstens 20 Werte je Liste.

## Einstellungen, Listen, Widgets (JSON, ab 0.4.1)

Datei: `heimticker-einstellungen_<datum>.json` (bis 0.5.1 `hometicker-…`), Format `hometicker-einstellungen-1` (ältere Dateien `tvlight-einstellungen-1` werden weiter gelesen). Enthält Einstellungen, Listen,
Kacheln und Dashboards – **keinen** Bestand, keine Buchungen, keine API-Schlüssel. Positionen sind über
Symbol/Name/ISIN beschrieben, nicht über interne IDs; so passt die Datei auf jedem Gerät.
Import ersetzt Einstellungen, Kacheln und Dashboards; Listen werden nach Namen ergänzt bzw. ersetzt.

## Berichte als CSV (ab 0.5.1, nur Export)

Reiter Berichte › „Tabelle (CSV)“ schreibt alle Abschnitte eines Berichts untereinander in eine Datei: Titelzeilen,
je Abschnitt eine Überschriftzeile, Kennzahlen (Bezeichnung;Wert;Hinweis), Tabellenkopf, Zeilen und Summenzeile.
Beträge stehen formatiert wie im Bericht (z. B. `1.234,56 €`). Die Datei ist zum Weiterverarbeiten in einer
Tabellenkalkulation gedacht, nicht zum Import.


## Schutz vor Formeln (ab 0.7.1)

Beginnt ein Textfeld mit `=`, `+`, `-`, `@`, Tabulator oder Wagenrücklauf, schreibt HeimTicker beim Export ein `'`
davor (z. B. `'=1+1`). Excel und LibreOffice zeigen den Inhalt dann als Text und führen keine Formel aus. Negative
Zahlen wie `-12,50` bleiben unverändert. Beim Import entfernt HeimTicker das `'` wieder.
