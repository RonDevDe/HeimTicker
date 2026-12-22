# Testanleitung HeimTicker 0.13.0 (V00-01)

Stand 20.12.2026. Prüft „Geschäftszahlen neu“ (B137–B144, U187–U195). Ergebnis bitte je Zeile mit ✔ / ✘ und Notiz.
Am besten mit einer großen US-Firma (z. B. Apple, Microsoft), einer EU-Firma mit ESEF-Bericht (z. B. SAP) und einer
Bank (z. B. JPMorgan) testen. Screenshots ohne eigenen Bestand sind unbedenklich.

## 1. Bau

| Nr. | Schritt | Erwartet |
| --- | --- | --- |
| T1 | `packaging/linux/build_on_host.sh` | „✔ Analyse und Tests in Ordnung.“ (134 Tests), „✔ Paketprüfung …“ |
| T2 | Bei ✘ | `dist/build-0.13.0.log` an Claude schicken |
| T3 | Einstellungen (unten) | „HeimTicker 0.13.0“ |

## 2. Aufbau und Farben

| Nr. | Schritt | Erwartet |
| --- | --- | --- |
| T10 | Firma öffnen › „Laden“ › Reiter Geschäftszahlen | sechs Abschnitte: 1 Wachstum · 2 Vom Umsatz zum Gewinn · 3 Cash · 4 Je Aktie · 5 Bilanz · 6 Bewertung, je mit Frage |
| T11 | Überschrift antippen | Abschnitt klappt ein/aus; bleibt nach Neustart so |
| T12 | „Abschnitte ordnen“ › „Bilanz“ nach oben ziehen › Übernehmen | Bilanz ist Abschnitt 1; „Standard“ stellt zurück |
| T13 | Einstellungen › „Geschäftszahlen: Abschnitte ordnen“ | gleicher Dialog |
| T14 | Hell und dunkel vergleichen | Erlöse blau, Ergebnisse grün, Kosten ocker, Verluste rot; gut lesbar |

## 3. Vom Umsatz zum Gewinn

| Nr. | Schritt | Erwartet |
| --- | --- | --- |
| T20 | US-Firma, Jahr, jüngstes GJ | Fluss: Umsatz → Bruttoergebnis/Herstellkosten → F&E, Vertrieb & Verwaltung, Sonstiges, EBIT → Nettoergebnis, Steuern, Finanzergebnis; Werte und % an den Knoten |
| T21 | Werte mit Geschäftsbericht vergleichen | Umsatz, Herstellkosten, EBIT, Steuern, Netto stimmen (Rundung) |
| T22 | Knoten und Band antippen | Meldung mit Betrag und Anteil am Umsatz; „Sonstiges“ als Rest gekennzeichnet |
| T23 | „Wasserfall“ | gleiche Zahlen als Treppe, endet beim Nettoergebnis |
| T24 | „Quartal“, älteres Quartal wählen | Fluss für dieses Quartal (Q4 ggf. abgeleitet) |
| T25 | „TTM“ | letzte 4 Quartale |
| T26 | „Vergleich Vorjahr“ | Tabelle je Posten mit Vorjahr, aktuell, Veränderung (Kosten rot bei Anstieg) |
| T27 | EU-Firma (ESEF) | Fluss nach Funktionen oder – bei Gesamtkostenverfahren – Material, Personal, Abschreibungen; Hinweis darunter |
| T28 | Bank | einfacher Fluss (Betriebskosten, Ergebnis) mit Hinweis |
| T29 | Firma mit Verlust | Verlust rot umrandet; bei Betriebsverlust Hinweis auf den Wasserfall |
| T30 | Handy | Fluss passt in die Breite, Beschriftungen lesbar |

## 4. Weitere Auswertungen

| Nr. | Schritt | Erwartet |
| --- | --- | --- |
| T40 | Wachstum | Umsatz-Balken, „Umsatz ggü. Vorjahr“ in %, EPS |
| T41 | Margen / Kostenquoten | Linien Brutto/Operativ/Netto; Quoten der vorhandenen Kostenarten; antippen zeigt Werte |
| T42 | Cash | Wasserfall Op. Cashflow → Investitionen → FCF → Dividenden, Rückkäufe, Tilgung → verbleibt; Cash-Conversion |
| T43 | Je Aktie | Aktien, Verwässerung/Rückkauf und Ausschüttungsquote, Dividende, ROE/ROA |
| T44 | Bilanz | Aktiva/Passiva-Stapel (antippbar), Nettoverschuldung × EBITDA, Liquidität, Eigenkapital |
| T45 | Scores | Piotroski „x von 9“, Altman Z mit Zone; antippen zeigt jeden Prüfpunkt bzw. Teilwert |
| T46 | Bank | Altman: „nicht anwendbar“ |
| T47 | Wiki-„?“ an den Karten | öffnet die passenden neuen Artikel |
| T48 | „CSV“ | neue Spalten (cogs, rnd, sga, tax, divPaid …) |
| T49 | „Eigener Wert“ | neue Posten wählbar (z. B. Herstellkosten für eine ESEF-Firma mit Lücke) |
