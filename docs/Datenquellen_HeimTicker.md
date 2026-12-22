# HeimTicker – Datenquellen

Alle Abrufe laufen direkt aus der App (kein Server, Entscheidung E1). Nur für private Nutzung.

## Kurse (ab 0.11.0 austauschbar: Einstellungen › Datenquellen)

Jede Datenart hat genau eine gewählte Quelle; es gibt keinen automatischen Wechsel (B122). Jeder Anbieter ist eine
**persönliche Konfiguration**: Einschalten nur nach Bestätigung der Nutzungsbedingungen; Abrufe gehen nur vom eigenen
Gerät aus; Schlüssel nur im Schlüsselspeicher (B126). Siehe `NUTZUNGSHINWEISE.md`.

| Quelle | Abruf | Schlüssel | Datenarten | Grenzen in HeimTicker |
| --- | --- | --- | --- | --- |
| Yahoo Finance Chart-API (Voreinstellung) | `query1.finance.yahoo.com/v8/finance/chart/<Symbol>`, Suche `query2…/v1/finance/search` | heute nein; Feld vorbereitet (optional, als `x-api-key`) – **ggf. muss ein Schlüssel ergänzt werden** | Kurse, Historie, Suche, Vergleichsindizes, Edelmetall-Terminkurse, Schlagzeilen | Mindestalter 5 Min., Pause nach 429 |
| EZB-Referenzkurse über Frankfurter | `api.frankfurter.dev` | nein | Wechselkurse (immer an) | Mindestalter 1 Std. |
| EODHD | `eodhd.com/api/eod/<SYM.BÖRSE>`, `/api/search` | Pflicht (eigener) | Historie, Suche | 20 Abrufe/Tag kostenlos; Mindestalter 12 Std. |
| Alpha Vantage | `www.alphavantage.co/query?function=TIME_SERIES_DAILY` / `SYMBOL_SEARCH` | Pflicht (eigener, gleicher Schlüssel wie Nachrichten) | Historie, Suche | 25/Tag; Abstand 1,2 s; Mindestalter 12 Std. |
| Twelve Data | `api.twelvedata.com/time_series`, `/symbol_search` | Pflicht (eigener) | Historie, Suche | 800/Tag, 8/Min.; Abstand 7,6 s; Mindestalter 1 Std. |

Symbole: Gespeichert wird weiter das Yahoo-Symbol. Für andere Anbieter wird es aus der Börsenendung umgesetzt
(SAP.DE → EODHD `SAP.XETRA`, Alpha Vantage `SAP.DEX`, Twelve Data `SAP:XETR`); je Wert änderbar („Symbol je Anbieter“).
Indizes (`^…`) und Terminkontrakte (`=F`) gibt es nur über Yahoo. Pence-Kurse (London) werden in Pfund umgerechnet.

Abrufbremse: Mindestabstand je Anbieter, Tageszähler, nach HTTP 429 Pause 4, 8, 16 … höchstens 240 Minuten (bzw.
„Retry-After“). Zustand in `provider-state.json` und in der Diagnose. Quelle und Stand je Kurs in `price-cache.json`
(`sources`) und auf der Wertseite.

## Edelmetall: Online-Preis und Händlerpreise (ab 0.6.0)

| Quelle | Abruf | Verwendung |
| --- | --- | --- |
| Yahoo Finance `GC=F`, `SI=F`, `PL=F`, `PA=F` | wie Kurse | Börsenpreis in USD je Feinunze (31,1034768 g), mit EZB-Kurs in € je Gramm umgerechnet = **Online-Preis** |
| Yahoo Finance `XAUUSD=X`, `XAGUSD=X`, `XPTUSD=X`, `XPDUSD=X` (ab 0.8.1) | nur als Ersatz | Spotkurs in USD je Feinunze. Wird angehängt, wenn der Terminkurs fehlt oder seit mehr als 4 Tagen steht (z. B. beim Kontraktwechsel); auf den Terminkurs am letzten gemeinsamen Tag skaliert. Quelle und Stand zeigt die Positionsseite |
| Händlerseiten aus Händlerprofilen (ab 0.11.0 keine voreingerichteten Händler; Import unter Einstellungen › Datenquellen, Format in `examples/haendler/`) | nur auf Knopfdruck im Dialog „Händlerpreise erfassen“; vor dem ersten Abruf Hinweis auf die Händlerbedingungen | Artikel, Feingewicht, Preis „Händler verkauft“, falls angezeigt „Händler kauft“ |

Händlerseiten werden nicht automatisch oder regelmäßig abgerufen. Die App liest strukturierte Produktdaten
(schema.org/JSON-LD), Microdata oder als Rückfall den Seitentext und zeigt die gefundenen Artikel vor dem Speichern
zur Prüfung an. Lädt ein Shop Preise erst im Browser nach, kann die im Browser gespeicherte Seite eingelesen werden.
Bitte die Nutzungsbedingungen des jeweiligen Händlers beachten; der Abruf ist für die private Bewertung gedacht.

## Geschäftszahlen (ab 0.5.1)

| Quelle | Abruf | Schlüssel | Hinweis |
| --- | --- | --- | --- |
| SEC EDGAR – Kürzelliste | `www.sec.gov/files/company_tickers.json` | nein | Kürzel → CIK; Cache 30 Tage (`sec-tickers.json`) |
| SEC EDGAR – XBRL companyfacts | `data.sec.gov/api/xbrl/companyfacts/CIK<10 Ziffern>.json` | nein | Jahreswerte aus 10-K/20-F; Cache 7 Tage (`fundamentals-cache.json`) |

Die SEC verlangt im Abruf einen User-Agent mit Kontaktangabe; HeimTicker sendet `HeimTicker/<Version> <E-Mail aus
Einstellungen › Analysen>`. Ohne E-Mail findet kein Abruf statt. Höchstens 10 Abrufe je Sekunde (SEC-Regel) – die App
ruft nur bei Knopfdruck ab. EU-Firmen veröffentlichen strukturierte Berichte im ESEF-Format (filings.xbrl.org); die
Abdeckung ist lückenhaft; ab 0.10.0 in der Firmenbewertung angebunden.

### Firmenbewertung (ab 0.10.0, nur auf Knopfdruck)

| Quelle | Adresse | Schlüssel | Inhalt |
| --- | --- | --- | --- |
| SEC EDGAR – companyfacts | `data.sec.gov/api/xbrl/companyfacts/CIK…json` | nein | Jahre und Quartale (10-K/10-Q), bis 40 MB je Firma |
| SEC EDGAR – submissions | `data.sec.gov/submissions/CIK…json` (+ bis zu 3 Zusatzdateien) | nein | Berichtsliste 10-K, 10-Q, 8-K, Profil (Branche, Börse, Geschäftsjahresende) |
| GLEIF | `api.gleif.org/api/v1/lei-records?filter[isin]=<ISIN>` | nein | ISIN → LEI für EU-Firmen |
| filings.xbrl.org | `filings.xbrl.org/api/filings?filter[entity.identifier]=<LEI>` und `json_url` der Berichte | nein | ESEF-Jahresberichte (xBRL-JSON), Jahreswerte ab 2020 |
| Wikipedia | `de.wikipedia.org/w/api.php` (Suche) und `/api/rest_v1/page/summary/<Titel>` (de, sonst en) | nein | Einleitung des Artikels, Lizenz CC BY-SA 4.0 |
| Yahoo Finance | `query1.finance.yahoo.com/v8/finance/chart/<Symbol>?interval=60m&range=730d` | nein | Stundenkerzen für den 4-Stunden-Chart |

Gesendet werden Firmenname, Kürzel, ISIN bzw. LEI – keine Mengen oder Werte. Gespeichert in `company-cache.json`
(nicht in der Sicherung); eigene Werte, KGV-Schätzungen, Links und Chartmarken gehen in die Sicherung, gespeicherte
PDF-Dateien (Ordner `berichte`) nicht.

## Nachrichten

| Quelle | Abruf | Schlüssel | Hinweis |
| --- | --- | --- | --- |
| Yahoo Finance RSS | `feeds.finance.yahoo.com/rss/2.0/headline?s=<Symbol>` | nein | bis 20 Meldungen je Kürzel, meist englisch |
| EQS News | Google-News-RSS mit `site:eqs-news.com <Suchbegriff>` | nein | Ad-hoc- und Pflichtmitteilungen, Inhalt verantwortet der Emittent |
| Google News | `news.google.com/rss/search?q=<Suchbegriff>&hl=de&gl=DE` | nein | deutschsprachige Presse; Links sind Weiterleitungen |
| Finnhub | `finnhub.io/api/v1/company-news` | ja (kostenlos) | Schwerpunkt Nordamerika; kostenloser Tarif nur privat |
| Alpha Vantage | `alphavantage.co/query?function=NEWS_SENTIMENT` | ja (kostenlos) | Stimmungswert je Kürzel; sehr wenige Abrufe am Tag |

Gespeichert werden nur Schlagzeile, Quelle, Zeit, Link, Kurztext und ggf. Stimmungswert (`news-cache.json`,
Aufbewahrung einstellbar). Artikeltexte werden nicht geladen oder gespeichert – sie öffnen sich im Browser.
API-Schlüssel liegen in `secrets.json` im Datenordner und sind nicht Teil der Komplettsicherung.

## Online-Chart (optional, standardmäßig aus) – Anbieter TradingView

In der App heißt die Funktion „Online-Chart“. Der Anbieter wird hier genannt, weil seine Daten und sein kostenloses
Widget verwendet werden; im eingebetteten Chart bleibt dessen Hinweis sichtbar (Nutzungsbedingung).

- „Im Browser öffnen“: Link auf `tradingview.com/chart/?symbol=<Börse:Kürzel>`.
- „Eingebettet“ (Android): kostenloses Widget „Advanced Chart“ (`s3.tradingview.com/external-embedding/...`)
  in einer Webansicht; der Hinweis „Charts von TradingView“ bleibt sichtbar. Es zeigt TradingView-Daten.
- Die TradingView-Bibliothek „Advanced Charts“ wird nicht verwendet: Sie ist nur für öffentliche,
  frei zugängliche Anwendungen kostenlos.

## Dateien im Datenordner

| Datei | Inhalt | in Sicherung |
| --- | --- | --- |
| `hometicker-data.json` | Positionen, Buchungen, Preise, Kacheln, Einstellungen | ja |
| `price-cache.json` | Kursreihen, Metallpreise, Vergleichsindex, ab 0.11.0 Quelle je Reihe | nein (neu ladbar) |
| `news-cache.json` | Schlagzeilen und Gelesen-Status | nein |
| `secrets.json` | API-Schlüssel bis 0.10.x – ab 0.11.0 in den Schlüsselspeicher übernommen und gelöscht (bleibt nur ohne Schlüsselbund) | nein |
| Schlüsselspeicher des Systems | API-Schlüssel ab 0.11.0 (`heimticker.apikey.<anbieter>`) | nein |
| `provider-state.json` | Abrufzähler und Pausen je Anbieter (ab 0.11.0) | nein |
| `widgets.json` | Schnappschuss für Widgets (ab 0.5.1 mit Stil je Kachel) | nein |
| `sec-tickers.json`, `fundamentals-cache.json` | SEC-Kürzelliste und Geschäftszahlen | nein (neu ladbar) |
| `company-cache.json` | Firmenbewertung: Zahlen, Berichtslisten, Profile (ab 0.10.0) | nein (neu ladbar) |
| `berichte/<Position>/*.pdf` | gespeicherte Geschäftsberichte (ab 0.10.0) | nein |
| `hintergrund.<jpg/png>` | eigenes Hintergrundbild der Übersicht | nein |
