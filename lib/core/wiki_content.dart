// Mini-Wiki „Wissen“ (ab 0.7.0): mitgelieferte Artikel zu Analysen, Bewertungen und Kennzahlen.
// Text in einfachem Markdown (# Überschrift, - Aufzählung, 1. Liste, | Tabelle |, **fett**).
// Eigene Artikel und Notizen des Nutzers liegen in der Datendatei (AppStore.wikiArticles / wikiNotes).

class WikiArticle {
  String id;
  String category; // TECHNIK, RISIKO, ZAHLEN, METALL, EIGEN
  String title;
  List<String> tags;
  String body; // Markdown
  String app; // Wo in HeimTicker? (Markdown, optional)
  final bool builtIn;
  WikiArticle(this.id, this.category, this.title, this.tags, this.body, {this.app = '', this.builtIn = true});

  Map<String, dynamic> toJson() =>
      {'id': id, 'category': category, 'title': title, 'tags': tags, 'body': body, 'app': app};
  static WikiArticle fromJson(Map<String, dynamic> j) => WikiArticle(
        j['id'] as String,
        j['category'] as String? ?? 'EIGEN',
        j['title'] as String? ?? '',
        (j['tags'] as List<dynamic>? ?? []).cast<String>(),
        j['body'] as String? ?? '',
        app: j['app'] as String? ?? '',
        builtIn: false,
      );
}

const wikiCategoryLabels = {
  'TECHNIK': 'Technische Analyse',
  'RISIKO': 'Risiko und Portfolio',
  'ZAHLEN': 'Geschäftszahlen',
  'METALL': 'Edelmetall',
  'EIGEN': 'Eigene Artikel',
};

const _hinweis = '\n\n*Keine Anlageberatung – Kennzahlen helfen beim Einordnen, sie sagen keine Kurse voraus.*';

final builtInWiki = <WikiArticle>[
  // ------------------------------------------------------------------ Technische Analyse
  WikiArticle('sma-cross', 'TECHNIK', '50- und 200-Tage-Linie · Golden Cross und Death Cross',
      ['Golden Cross', 'Death Cross', 'Gleitender Durchschnitt', 'SMA', '200-Tage-Linie', '50-Tage-Linie'], '''
Das Kreuzen der **50-Tage-Linie und der 200-Tage-Linie** ist ein wichtiges Signal in der technischen Aktienanalyse. Es gibt Hinweise darauf, ob sich ein Aufwärts- oder Abwärtstrend entwickelt.

Die beiden Linien sind gleitende Durchschnittskurse (Moving Averages).

## 1. Golden Cross – bullisches Signal 🟢

Ein Golden Cross entsteht, wenn:

- Die 50-Tage-Linie von unten nach oben durch die 200-Tage-Linie steigt.
- Der kurzfristige Trend stärker wird als der langfristige Trend.

**Was bedeutet das?**

- Positives Zeichen für einen möglichen langfristigen Aufwärtstrend.
- Das Kaufinteresse könnte zunehmen.
- Viele technische Anleger interpretieren es als Kaufsignal.

## 2. Death Cross – bärisches Signal 🔴

Ein Death Cross entsteht, wenn:

- Die 50-Tage-Linie von oben nach unten durch die 200-Tage-Linie fällt.
- Der kurzfristige Trend schwächer wird als der langfristige Trend.

**Was bedeutet das?**

- Warnsignal für einen möglichen längerfristigen Abwärtstrend.
- Verkaufsdruck könnte zunehmen.
- Viele technische Anleger interpretieren es als Verkaufssignal.

## 3. Wie interpretiert man die Signale?

| Situation | Interpretation |
| --- | --- |
| 50 Tage über 200 Tage | Langfristig eher positiv |
| 50 Tage unter 200 Tage | Langfristig eher negativ |
| Golden Cross | Möglicher Trendwechsel nach oben |
| Death Cross | Möglicher Trendwechsel nach unten |
| Beide Linien steigen | Stabiler Aufwärtstrend |
| Beide Linien fallen | Stabiler Abwärtstrend |

## 4. Wie zuverlässig sind diese Signale?

Wichtig: Ein Golden Cross bedeutet nicht automatisch, dass eine Aktie steigt. Ein Death Cross bedeutet nicht zwangsläufig, dass sie fällt.

Es gibt drei typische Probleme:

1. **Zeitverzögerung:** Die Linien basieren auf vergangenen Kursen. Das Signal kommt häufig erst, wenn ein Teil der Kursbewegung bereits stattgefunden hat.
2. **Fehlsignale:** In Seitwärtsmärkten können sich die Linien mehrfach kreuzen.
3. **Marktumfeld:** Zinspolitik, Unternehmenszahlen und wirtschaftliche Entwicklungen können technische Signale überlagern.

## 5. Tipp für die Aktienbewertung

Die beiden Linien mit drei weiteren Kennzahlen kombinieren:

- **RSI:** Zeigt, ob eine Aktie möglicherweise überkauft oder überverkauft ist.
- **MACD:** Hilft, die Stärke und Richtung des Trends einzuschätzen.
- **Handelsvolumen:** Ein Golden Cross mit deutlich steigendem Handelsvolumen ist tendenziell aussagekräftiger.

**Eine besonders interessante Konstellation:**

Wenn eine Aktie:

- über der 200-Tage-Linie notiert,
- die 50-Tage-Linie über die 200-Tage-Linie steigt,
- der RSI zwischen 50 und 70 liegt,
- und das Handelsvolumen zunimmt,

dann ergibt sich ein vergleichsweise starkes technisches Kaufsignal.

Das ist allerdings keine Garantie für weitere Kurssteigerungen.''',
      app: 'Analysen › Position: Schalter „50 Tage“ und „200 Tage“ im Chart; Kennzahlen „Abstand 200-Tage-Linie“ und '
          '„Letztes Kreuzen 50/200“. Die Indikator-Ampel zählt „Kurs über/unter 200-Tage-Linie“ und „50 über/unter 200“ je mit +1/−1.'),
  WikiArticle('rsi', 'TECHNIK', 'RSI – Relative Strength Index (14)', ['RSI', 'überkauft', 'überverkauft', 'Momentum'], '''
Der **RSI** misst, wie stark die Kursgewinne der letzten 14 Handelstage im Vergleich zu den Verlusten waren. Er liegt immer zwischen 0 und 100.

## Berechnung

- Durchschnittlicher Gewinn und durchschnittlicher Verlust der letzten 14 Tage (geglättet nach Wilder).
- RS = Ø-Gewinn ÷ Ø-Verlust, RSI = 100 − 100 ÷ (1 + RS).

## Lesart

| RSI | Interpretation |
| --- | --- |
| über 70 | überkauft – Rücksetzer wahrscheinlicher |
| 50 bis 70 | intakter Aufwärtsimpuls |
| 30 bis 50 | schwacher Impuls |
| unter 30 | überverkauft – Gegenbewegung möglich |

## Grenzen

- In starken Trends bleibt der RSI lange über 70 oder unter 30; „überkauft“ heißt dann nicht „Verkaufen“.
- Aussagekräftiger sind **Divergenzen**: Kurs macht neues Hoch, RSI nicht – der Schwung lässt nach.''' + _hinweis,
      app: 'Analysen › Position: Teilgrafik „RSI (14)“ und Kennzahl „RSI (14)“. Ampel: unter 30 = +1, über 70 = −1, sonst 0.'),
  WikiArticle('macd', 'TECHNIK', 'MACD (12/26/9)', ['MACD', 'Signallinie', 'Histogramm', 'EMA', 'Trend'], '''
Der **MACD** (Moving Average Convergence Divergence) zeigt Richtung und Stärke eines Trends.

## Bestandteile

- **MACD-Linie:** 12-Tage-EMA minus 26-Tage-EMA (exponentiell gleitende Durchschnitte).
- **Signallinie:** 9-Tage-EMA der MACD-Linie.
- **Histogramm:** MACD-Linie minus Signallinie.

## Lesart

- MACD steigt über die Signallinie → Aufwärtsimpuls nimmt zu.
- MACD fällt unter die Signallinie → Abwärtsimpuls nimmt zu.
- MACD über der Nulllinie → kurzfristiger Durchschnitt über dem langfristigen (Aufwärtstrend).
- Ein wachsendes Histogramm zeigt zunehmende Dynamik.

## Grenzen

Wie alle Durchschnitte reagiert der MACD verzögert und erzeugt in Seitwärtsphasen viele Fehlsignale.''' + _hinweis,
      app: 'Analysen › Position: Teilgrafik „MACD (12/26/9)“. Ampel: MACD über Signallinie = +1, darunter = −1.'),
  WikiArticle('bollinger', 'TECHNIK', 'Bollinger-Bänder (20, 2)', ['Bollinger', 'Volatilität', 'Bänder', 'Standardabweichung'], '''
**Bollinger-Bänder** legen einen Korridor um den Kurs: Mittellinie = 20-Tage-Durchschnitt, oberes und unteres Band = Mittellinie ± 2 Standardabweichungen.

## Lesart

- Rund 95 % der Kurse liegen statistisch innerhalb der Bänder.
- Kurs über dem oberen Band → kurzfristig stark gestiegen (überdehnt).
- Kurs unter dem unteren Band → kurzfristig stark gefallen.
- **Enge Bänder** („Squeeze“) zeigen ruhige Phasen; danach folgen oft größere Bewegungen.

## Grenzen

In starken Trends „läuft“ der Kurs am Band entlang – ein Bandkontakt ist dann kein Umkehrsignal.''' + _hinweis,
      app: 'Analysen › Position: Schalter „Bollinger“. Ampel: unter dem unteren Band = +1, über dem oberen = −1.'),
  WikiArticle('kerzen', 'TECHNIK', 'Kerzen (Candlesticks)', ['Kerzen', 'Candlestick', 'OHLC', 'Docht'], '''
Eine **Kerze** fasst einen Handelstag zusammen: Eröffnung, Hoch, Tief und Schluss (OHLC).

- **Körper:** von Eröffnung bis Schluss. Grün/hell = Schluss über Eröffnung, rot/dunkel = darunter.
- **Dochte:** Hoch und Tief des Tages.
- Lange Dochte zeigen, dass Käufer oder Verkäufer ein Niveau nicht halten konnten.

Bekannte Muster (Hammer, Doji, Engulfing) sind Hinweise auf mögliche Wendepunkte, aber allein wenig verlässlich – erst im Zusammenhang mit Trend und Volumen.''' + _hinweis,
      app: 'Analysen › Position: Schalter „Kerzen“ (letzte 2 Jahre).'),
  WikiArticle('volumen', 'TECHNIK', 'Handelsvolumen', ['Volumen', 'Umsatz', 'Bestätigung'], '''
Das **Handelsvolumen** ist die Zahl der gehandelten Aktien je Tag. Es zeigt, wie viel Überzeugung hinter einer Bewegung steckt.

- Kursanstieg mit steigendem Volumen → breite Kaufbereitschaft, Bewegung eher tragfähig.
- Kursanstieg mit fallendem Volumen → wenige Käufer, Bewegung eher schwach.
- Ein Golden Cross oder Ausbruch mit deutlich höherem Volumen ist aussagekräftiger.''' + _hinweis,
      app: 'HeimTicker zeigt das Volumen derzeit nicht an; im TradingView-Chart (Analysen › „Online-Chart“) ist es sichtbar.'),
  WikiArticle('ampel', 'TECHNIK', 'Indikator-Ampel in HeimTicker', ['Ampel', 'Signal', 'Kaufen', 'Verkaufen', 'Punkte'], '''
Die **Indikator-Ampel** fasst fünf Signale zu einer Punktzahl zusammen. Jedes Signal zählt −1, 0 oder +1:

| Signal | +1 | −1 |
| --- | --- | --- |
| Kurs zur 200-Tage-Linie | darüber | darunter |
| 50- zur 200-Tage-Linie | darüber | darunter |
| RSI (14) | unter 30 | über 70 |
| MACD zur Signallinie | darüber | darunter |
| Bollinger-Bänder | unter dem unteren Band | über dem oberen Band |

Ab **+2 Punkten** zeigt die Ampel „Kaufen“, ab **−2** „Verkaufen“, dazwischen „Neutral“. Fehlen 200 Tage Kursdaten, wird statt der 200-Tage-Linie die 50-Tage-Linie geprüft.

Die Ampel ist eine mechanische Zusammenfassung, keine Empfehlung: Sie kennt weder Bewertung noch Nachrichten.''',
      app: 'Analysen › Position › „Indikator-Ampel“; als Kachel auf dem Dashboard möglich.'),
  WikiArticle('saison', 'TECHNIK', 'Saisonalität', ['Saisonalität', 'Monatsrendite', 'Sell in May'], '''
Die **Saisonalität** zeigt die durchschnittliche Rendite je Kalendermonat über bis zu 10 Jahre.

- Sie macht wiederkehrende Muster sichtbar (z. B. schwache Sommermonate).
- Mit wenigen Jahren sind die Durchschnitte stark vom Zufall geprägt; einzelne Ausreißer verzerren sie.
- Saisonale Muster sind eine Randinformation, keine Grundlage für Kaufentscheidungen.''',
      app: 'Analysen › Position › „Saisonalität (Ø-Monatsrendite, bis 10 Jahre)“.'),

  // ------------------------------------------------------------------ Risiko und Portfolio
  WikiArticle('volatilitaet', 'RISIKO', 'Volatilität', ['Volatilität', 'Schwankung', 'Risiko', 'Standardabweichung'], '''
Die **Volatilität** misst, wie stark ein Kurs schwankt: Standardabweichung der täglichen Renditen, hochgerechnet auf ein Jahr (× √252).

| Volatilität p. a. | Einordnung |
| --- | --- |
| unter 15 % | ruhig (z. B. breite Indizes, Anleihen-ETF) |
| 15 bis 30 % | typisch für Einzelaktien |
| über 30 % | stark schwankend (Wachstumswerte, Krypto, Rohstoffe) |

Faustregel: In zwei von drei Jahren liegt die Jahresrendite innerhalb von ± einer Volatilität um den Durchschnitt.''',
      app: 'Analysen › Position: „Volatilität 1 Jahr“; Analysen › Portfolio: „Volatilität Portfolio“.'),
  WikiArticle('beta', 'RISIKO', 'Beta', ['Beta', 'Marktrisiko', 'Benchmark'], '''
**Beta** gibt an, wie stark eine Position im Mittel mit dem Vergleichsindex mitschwingt.

- Beta 1: bewegt sich wie der Index.
- Beta über 1: verstärkt die Indexbewegungen (z. B. 1,3 → +13 % bei +10 % im Index).
- Beta unter 1: dämpft sie; nahe 0: weitgehend unabhängig; negativ: gegenläufig.

Berechnet aus Wochenrenditen eines Jahres. Beta misst nur das Marktrisiko – firmeneigene Risiken erfasst es nicht.''',
      app: 'Analysen › Position: „Beta zu …“ (Vergleichsindex in den Einstellungen).'),
  WikiArticle('korrelation', 'RISIKO', 'Korrelation', ['Korrelation', 'Streuung', 'Diversifikation'], '''
Die **Korrelation** (−1 bis +1) zeigt, wie gleichläufig zwei Werte sind.

| Wert | Bedeutung |
| --- | --- |
| nahe +1 | laufen fast gleich – wenig Streuung |
| nahe 0 | unabhängig – gute Streuung |
| negativ | gegenläufig – dämpft Schwankungen im Depot |

Korrelationen ändern sich: In Krisen steigen sie oft gleichzeitig an.''',
      app: 'Analysen › Portfolio › „Korrelation der größten Positionen“ (Wochenrenditen, 1 Jahr).'),
  WikiArticle('heatmap', 'RISIKO', 'Heatmap und Aufteilung', ['Heatmap', 'Aufteilung', 'Klumpenrisiko'], '''
Die **Heatmap** zeigt jede Position als Fläche: Breite = Anteil am Depot, Farbe = Veränderung im Zeitraum.

Große Flächen zeigen **Klumpenrisiken**. Die Aufteilung nach Anlageklasse hilft zu prüfen, ob die Mischung zur eigenen Planung passt.''',
      app: 'Analysen › Portfolio › „Aufteilung“ und „Heatmap“.'),
  WikiArticle('twr', 'RISIKO', 'Zeitgewichtete Rendite (Portfolio gegen Index)', ['zeitgewichtet', 'TWR', 'Benchmark', 'Start = 100'], '''
Die **zeitgewichtete Rendite** misst die Entwicklung der Anlagen selbst – Käufe, Verkäufe und Erträge verschieben die Linie nicht.

So lässt sich das Depot fair mit einem Index vergleichen: Beide starten bei 100. Liegt die Depotlinie darüber, hat die Auswahl besser abgeschnitten als der Index.''',
      app: 'Analysen › Portfolio › „Portfolio gegen … (zeitgewichtet, Start = 100)“.'),
  WikiArticle('dietz', 'RISIKO', 'Rendite nach Modified Dietz und Rendite p. a.', ['Modified Dietz', 'Rendite', 'p. a.', 'Entwicklungsbericht'], '''
Die **Modified-Dietz-Rendite** rechnet Ein- und Auszahlungen anteilig nach ihrer Verweildauer im Zeitraum:

Rendite = (Endwert − Anfangswert − Nettozuflüsse) ÷ (Anfangswert + zeitgewichtete Zuflüsse)

Ein Kauf kurz vor Periodenende zählt also kaum zum eingesetzten Kapital. **p. a.** rechnet die Rendite auf ein Jahr um (nur bei Zeiträumen über 18 Monaten angezeigt).''',
      app: 'Berichte › Portfolio-Entwicklung: Kennzahl „Rendite“ und „p. a.“.'),
  WikiArticle('einstand', 'RISIKO', 'Einstand nach Durchschnittskosten, realisiert und offen',
      ['Einstand', 'Durchschnittskosten', 'realisiert', 'offen', 'Gewinn'], '''
**Einstand** = Kaufpreise plus Gebühren der Stücke, die noch im Bestand sind.

HeimTicker rechnet nach **Durchschnittskosten**: Bei einem Verkauf sinkt der Einstand um den Durchschnittspreis je Stück; der Ø-Preis der restlichen Stücke bleibt gleich.

- **Realisiert:** Verkaufserlös minus anteiliger Einstand der verkauften Stücke.
- **Offen:** heutiger Wert minus Einstand des Restbestands.

Bei Edelmetall wird der Ø-Einstand **je Gramm** angezeigt. Steuerlich kann eine andere Reihenfolge gelten (FIFO); HeimTicker berechnet keine Steuern.''',
      app: 'Bestand › Position › Karte „Einstand (Durchschnittskosten)“; Berichte › Bestandsliste und Verkäufe.'),

  // ------------------------------------------------------------------ Geschäftszahlen
  WikiArticle('umsatz', 'ZAHLEN', 'Umsatz, operatives Ergebnis, Nettoergebnis', ['Umsatz', 'Operatives Ergebnis', 'EBIT', 'Nettoergebnis', 'Marge'], '''
- **Umsatz:** Erlöse aus dem Verkauf von Waren und Leistungen.
- **Operatives Ergebnis:** Gewinn aus dem Kerngeschäft vor Zinsen und Steuern.
- **Nettoergebnis:** was nach allen Kosten, Zinsen und Steuern übrig bleibt.
- **Marge** = Ergebnis ÷ Umsatz. Steigende Margen zeigen Preissetzungsmacht oder Effizienz.

Wichtiger als ein einzelnes Jahr ist die **Entwicklung über mehrere Jahre**.''',
      app: 'Analysen › Position › „Geschäftszahlen (US-Firmen, SEC)“.'),
  WikiArticle('eps', 'ZAHLEN', 'Gewinn je Aktie (EPS) und KGV', ['EPS', 'Gewinn je Aktie', 'KGV', 'Bewertung'], '''
**Gewinn je Aktie** (EPS, verwässert) = Nettoergebnis ÷ Zahl der Aktien inklusive möglicher neuer Aktien aus Optionen.

Das **KGV** (Kurs-Gewinn-Verhältnis) = Kurs ÷ Gewinn je Aktie: wie viele Jahresgewinne der Kurs kostet. Ein hohes KGV kann hohe Wachstumserwartungen oder eine Überbewertung bedeuten; Vergleiche nur innerhalb einer Branche.''',
      app: 'Analysen › Position › Geschäftszahlen: „Gewinn je Aktie (verwässert)“. Das KGV rechnest du mit dem aktuellen Kurs selbst aus.'),
  WikiArticle('bilanz', 'ZAHLEN', 'Bilanzsumme, Eigenkapital und Eigenkapitalquote', ['Bilanzsumme', 'Eigenkapital', 'Eigenkapitalquote', 'Liquide Mittel'], '''
- **Bilanzsumme:** alles, was das Unternehmen besitzt.
- **Eigenkapital:** was nach Abzug aller Schulden den Aktionären gehört.
- **Eigenkapitalquote** = Eigenkapital ÷ Bilanzsumme. Über 30 % gilt meist als solide; Banken und Versicherer liegen branchenbedingt deutlich darunter.
- **Liquide Mittel:** Bargeld und kurzfristige Anlagen – Puffer für schwache Jahre.''',
      app: 'Analysen › Position › Geschäftszahlen: „Bilanzsumme“, „Eigenkapital“, „Eigenkapitalquote“, „Liquide Mittel“.'),

  // ab 0.13.0: Geschäftszahlen neu
  WikiArticle('guv-fluss', 'ZAHLEN', 'Vom Umsatz zum Gewinn: Fluss und Wasserfall',
      ['Fluss', 'Sankey', 'Wasserfall', 'Herstellkosten', 'Bruttoergebnis', 'Betriebsergebnis', 'Gewinn- und Verlustrechnung'], '''
Der **Fluss** zeigt die Gewinn- und Verlustrechnung als Bänder: links der Umsatz, rechts das Nettoergebnis. Je breiter ein Band, desto größer der Betrag.

1. **Umsatz − Herstellkosten = Bruttoergebnis** (was nach den direkten Kosten der Ware bleibt)
2. **Bruttoergebnis − Forschung & Entwicklung − Vertrieb & Verwaltung − Sonstiges = Betriebsergebnis (EBIT)**
3. **EBIT ± Finanzergebnis − Ertragsteuern = Nettoergebnis**

Die Zahlen kommen aus den Geschäftsberichten (SEC bzw. ESEF). Fehlende Posten fasst HeimTicker als **„Sonstiges“** bzw. **„Übriges“** zusammen, damit sich der Fluss schließt – sie sind als Rest gekennzeichnet.

- **Gesamtkostenverfahren:** Viele europäische Firmen zeigen Material, Personal und Abschreibungen statt Herstellkosten. Dann zeigt der Fluss diese Kostenarten.
- **Banken und Versicherungen** haben keine Herstellkosten; der Fluss zeigt dort nur Betriebskosten und Ergebnis.
- Der **Wasserfall** zeigt dieselben Zahlen als Treppe – bei Verlusten oft übersichtlicher.''' + _hinweis,
      app: 'Analysen › Firmen › Wert › Geschäftszahlen › „2 Vom Umsatz zum Gewinn“.'),
  WikiArticle('margen', 'ZAHLEN', 'Margen und Kostenquoten', ['Marge', 'Bruttomarge', 'operative Marge', 'Nettomarge', 'Kostenquote', 'Skaleneffekt'], '''
- **Bruttomarge** = Bruttoergebnis ÷ Umsatz – Preissetzungsmacht und Herstellkosten.
- **Operative Marge** = Betriebsergebnis ÷ Umsatz – Effizienz des Kerngeschäfts.
- **Nettomarge** = Nettoergebnis ÷ Umsatz – nach Zinsen und Steuern.
- **Kostenquote** = Kostenart ÷ Umsatz. Sinkt sie bei wachsendem Umsatz, wirken Skaleneffekte.

Vergleiche Margen nur innerhalb einer Branche: Software hat oft 70 % Bruttomarge, Handel 25 %.''' + _hinweis,
      app: 'Geschäftszahlen › „Margen“ und „Kostenquoten in % vom Umsatz“.'),
  WikiArticle('cashflow', 'ZAHLEN', 'Cashflow-Wasserfall und Cash-Conversion', ['Free Cashflow', 'Cashflow', 'Cash-Conversion', 'Rückkäufe', 'Dividenden'], '''
- **Operativer Cashflow:** Geld, das das Geschäft tatsächlich einbringt.
- **Free Cashflow** = operativer Cashflow − Investitionen in Sachanlagen.
- Der **Wasserfall** zeigt, wofür der Free Cashflow verwendet wird: Dividenden, Aktienrückkäufe, Schuldentilgung; „verbleibt“ ist der Rest.
- **Cash-Conversion** = Free Cashflow ÷ Nettoergebnis. Dauerhaft unter 80 % kann bedeuten, dass Gewinne nicht als Geld ankommen.''' + _hinweis,
      app: 'Geschäftszahlen › „3 Cash“.'),
  WikiArticle('roe', 'ZAHLEN', 'Eigenkapitalrendite (ROE) und Gesamtkapitalrendite (ROA)', ['ROE', 'ROA', 'Eigenkapitalrendite', 'Gesamtkapitalrendite'], '''
- **ROE** = Nettoergebnis ÷ durchschnittliches Eigenkapital: wie viel Gewinn je Euro der Aktionäre entsteht.
- **ROA** = Nettoergebnis ÷ durchschnittliche Bilanzsumme: wie gut das gesamte Vermögen arbeitet.

Ein hoher ROE bei niedrigem ROA entsteht oft durch viele Schulden. Bei negativem Eigenkapital zeigt HeimTicker keinen ROE.''' + _hinweis,
      app: 'Geschäftszahlen › „4 Je Aktie“ › „Rendite: ROE / ROA“.'),
  WikiArticle('ausschuettung', 'ZAHLEN', 'Ausschüttungsquote, Verwässerung und Rückkauf', ['Ausschüttungsquote', 'Verwässerung', 'Rückkauf', 'Aktienzahl'], '''
- **Ausschüttungsquote** = gezahlte Dividenden ÷ Nettoergebnis. Über 100 % zahlt die Firma mehr aus, als sie verdient.
- **Aktienzahl ggü. Vorjahr:** negativ = Rückkauf (jede Aktie bekommt einen größeren Anteil), positiv = Verwässerung (z. B. Mitarbeiteraktien, Kapitalerhöhung).''' + _hinweis,
      app: 'Geschäftszahlen › „4 Je Aktie“.'),
  WikiArticle('bilanzstruktur', 'ZAHLEN', 'Bilanzstruktur und Nettoverschuldung', ['Bilanzstruktur', 'Aktiva', 'Passiva', 'Nettoverschuldung', 'EBITDA', 'Liquidität'], '''
- **Aktiva:** Umlaufvermögen, Sachanlagen, Firmenwert (aus Übernahmen) und übriges Anlagevermögen.
- **Passiva:** Eigenkapital, langfristige und kurzfristige Verbindlichkeiten.
- **Nettoverschuldung** = Schulden − liquide Mittel; negativ heißt Nettoliquidität. Im Verhältnis zum **EBITDA** (Betriebsergebnis + Abschreibungen): unter 2 gilt meist als solide.
- **Liquidität** = Umlaufvermögen ÷ kurzfristige Verbindlichkeiten; unter 1 kann eng werden.''' + _hinweis,
      app: 'Geschäftszahlen › „5 Bilanz“.'),
  WikiArticle('piotroski', 'ZAHLEN', 'Piotroski F-Score und Altman Z-Score', ['Piotroski', 'F-Score', 'Altman', 'Z-Score', 'Qualität', 'Insolvenz'], '''
**Piotroski F-Score (0–9):** neun Prüfpunkte im Vergleich zum Vorjahr – je erfüllter Punkt ein Zähler:
1. Gesamtkapitalrendite positiv
2. Operativer Cashflow positiv
3. Gesamtkapitalrendite gestiegen
4. Cashflow über Gewinn
5. Verschuldung gesunken
6. Liquidität gestiegen
7. Keine neuen Aktien
8. Bruttomarge gestiegen
9. Kapitalumschlag gestiegen

7–9 gilt als stark, 0–3 als schwach. Fehlen Daten, zählt HeimTicker nur die prüfbaren Punkte.

**Altman Z-Score** (Fassung für börsennotierte Industriefirmen) = 1,2 × Working Capital/Bilanzsumme + 1,4 × Gewinnrücklagen/Bilanzsumme + 3,3 × EBIT/Bilanzsumme + 0,6 × Börsenwert/Verbindlichkeiten + 1,0 × Umsatz/Bilanzsumme. Unter 1,81 Gefahrenzone, über 2,99 sicher. Nicht geeignet für Banken, Versicherungen und junge Wachstumsfirmen.''' + _hinweis,
      app: 'Geschäftszahlen › „5 Bilanz“ › „Qualität (Scores)“ – antippen zeigt jeden Prüfpunkt.'),

  // ------------------------------------------------------------------ Edelmetall
  // ab 0.10.0: Firmenbewertung
  WikiArticle('firmenbewertung', 'ZAHLEN', 'Firmenbewertung: Quellen, TTM, Geschäftsjahr',
      ['Firmenbewertung', 'TTM', 'Geschäftsjahr', 'SEC', 'ESEF', 'LEI', '10-K', '10-Q', '8-K'], '''
**Einschalten:** unter „Listen“ je Aktie das Firmen-Symbol, für eine ganze Liste „Firmenbewertung für alle Aktien“ oder für alle Favoriten. Nur Aktien – ETF, Fonds und Edelmetall haben keine Geschäftszahlen.

**Quellen (ohne Schlüssel, geladen nur auf Knopfdruck):**

| Firma | Zahlen | Berichte |
| --- | --- | --- |
| US (Kürzel ohne Börsenendung, z. B. NVDA) | SEC companyfacts (XBRL), Jahre und Quartale | SEC: 10-K, 10-Q, 8-K |
| EU/EWR (ISIN DE…, FR…, NL… usw.) | ESEF-Jahresberichte über filings.xbrl.org, nur Jahreswerte ab 2020, lückenhaft | ESEF-Bericht, eigene Links |
| andere | eigene Werte | eigene Links und PDF |

Für EU-Firmen sucht HeimTicker die **LEI** (Rechtsträgerkennung) über GLEIF anhand der ISIN; sie lässt sich unter „Berichte“ auch selbst eintragen. Das Profil ist die Einleitung des Wikipedia-Artikels (Lizenz CC BY-SA 4.0).

**Geschäftsjahr (FY):** benannt nach dem Jahr, in dem es endet. Endet es im Januar (z. B. NVIDIA), gehört das Quartal Februar–April 2025 zu FY2026. Die Achse lässt sich auf Kalenderdaten umstellen.

**TTM** (trailing twelve months) = Summe der letzten vier Quartale; gibt es keine vier zusammenhängenden Quartale, gilt das letzte Geschäftsjahr. Q4 meldet die SEC selten einzeln – HeimTicker rechnet Q4 = Jahr − Q1 − Q2 − Q3 (heller Balken). Gewinn und Dividende je Aktie werden für Q4 nicht abgeleitet.

**Aktiensplits:** Springt die Aktienzahl um einen ganzzahligen Faktor, werden ältere Werte je Aktie geteilt und Aktienzahlen vervielfacht (Hinweis unter „Datenbasis“).

**Kennzahlen:** Marktkapitalisierung = Kurs × Aktien im Umlauf · KGV = Kurs ÷ EPS TTM · KUV = Marktkap. ÷ Umsatz TTM · KBV = Marktkap. ÷ Eigenkapital · FCF-Rendite = (operativer Cashflow − Investitionen) ÷ Marktkap. · ROE = Nettoergebnis TTM ÷ Eigenkapital · EV/EBIT = (Marktkap. + langfristige Schulden − liquide Mittel) ÷ operatives Ergebnis TTM. Der Kurs wird dafür mit dem EZB-Kurs in die Berichtswährung umgerechnet.

**Nicht offen verfügbar:** Analystenschätzungen (KGV 2027/2028 usw.) – dafür gibt es die eigene „KGV-Schätzung“.$_hinweis''',
      app: 'Analysen › Firmen; Listen › Firmen-Symbol je Aktie; Firmenseite › Übersicht, Chart, Kennzahlen, Berichte, Nachrichten, Bewertung.'),
  WikiArticle('ampel-firmen', 'ZAHLEN', 'Ampel der Firmenbewertung (Standardregeln)',
      ['Gesamtbewertung', 'Ampel Firmen', 'Wachstum', 'Profitabilität', 'Bewertung', 'Bilanz', 'Dividende', 'Trend'], '''
| Punkt | grün | gelb | rot |
| --- | --- | --- | --- |
| Wachstum (Umsatz p. a., 5 J, sonst 3 J) | ab 10 % | 0–10 % | unter 0 % |
| Profitabilität (Nettomarge TTM) | ab 10 % | 0–10 % | Verlust |
| Bewertung (KGV zum eigenen 5-Jahres-Mittel) | höchstens +20 % | +20 bis +50 % | über +50 % oder Verlust |
| ohne 5-Jahres-Verlauf: KGV | bis 15 | 15–30 | über 30 |
| Bilanz (Eigenkapitalquote) | ab 40 % | 20–40 % | unter 20 % |
| Dividende | Rendite ab 2 % | Rendite unter 2 % | Ausschüttung über 100 % des Gewinns |
| Trend (Chart) | über 200-Tage-Linie | über der Linie mit RSI über 70 oder darunter mit RSI unter 30 | unter 200-Tage-Linie |

Grau = keine Daten bzw. keine Dividende. Banken und Versicherungen haben naturgemäß niedrige Eigenkapitalquoten – dort sagt der Punkt „Bilanz“ wenig. Die Ampel fasst Daten zusammen; sie ist keine Kauf- oder Verkaufsempfehlung.$_hinweis''',
      app: 'Analysen › Firmen (Punkte je Firma) und Firmenseite › Bewertung.'),
  WikiArticle('fibonacci', 'TECHNIK', 'Fibonacci-Rücksetzer, Allzeithoch und eigene Chartmarken',
      ['Fibonacci', 'Retracement', 'Allzeithoch', 'Elliott', 'Wellen', 'Chartmarken', '4 Stunden'], '''
**Fibonacci automatisch:** aus dem höchsten und tiefsten Kurs im gewählten Zeitraum. Liegt das Tief vor dem Hoch (Aufwärtsbewegung), zeigen die Stufen 23,6 / 38,2 / 50 / 61,8 / 78,6 % mögliche Rücksetzer vom Hoch; sonst mögliche Erholungen vom Tief. Viele Marktteilnehmer beachten 38,2–61,8 % als Unterstützungs- bzw. Widerstandszone.

**Allzeithoch:** höchster Kurs der geladenen Kurshistorie (in EUR).

**Elliott-Wellen** (1–5, A–C) sind eine Deutung des Kursverlaufs; verschiedene Analysten zählen unterschiedlich. HeimTicker zählt deshalb nicht selbst. Mit **eigenen Chartmarken** (Linie zwischen zwei Punkten, waagerechte Linie, Zone, Beschriftung) lässt sich eine Zählung wie in Analysen-Grafiken nachzeichnen; lange auf den Chart drücken setzt eine Marke an dieser Stelle. Marken werden je Wert gespeichert und gehen in die Sicherung.

**4-Stunden-Kerzen:** aus Yahoo-Stundenkursen der letzten etwa 2 Jahre, je Handelstag in Blöcken zu vier Stunden.$_hinweis''',
      app: 'Firmenseite › Chart: Ebenen „Fibonacci automatisch“, „Allzeithoch“, „eigene Marken“, Zeitraster „4 Std.“.'),
  WikiArticle('online-preis', 'METALL', 'Online-Preis je Feinunze und je Gramm', ['Online-Preis', 'Feinunze', 'Spot', 'GC=F', 'SI=F', 'Gramm'], '''
Die Börse notiert Gold, Silber, Platin und Palladium in **US-Dollar je Feinunze** (31,1034768 g), Kupfer in US-Dollar je Pfund (453,59237 g).

HeimTicker rechnet um: **€/g = USD je Einheit ÷ Gramm je Einheit ÷ EUR/USD-Kurs (EZB)**.

Beispiel: 2.650 \$/oz ÷ 31,1035 g ÷ 1,08 = 78,89 €/g.

Der Online-Preis ist der Börsenwert des reinen Metalls – ohne Prägekosten, Händlerspanne und Steuer.''',
      app: 'Bestand › Metallposition › Bewertungskarte: „Online-Preis je Feinunze“ und „je Gramm“; graue Linie in der Grafik.'),
  WikiArticle('haendlerpreise', 'METALL', 'Händler verkauft, Händler kauft, Spanne', ['Händler verkauft', 'Händler kauft', 'Ankauf', 'Verkauf', 'Spanne', 'Aufschlag'], '''
- **Händler verkauft:** was du beim Kauf zahlst – der **Wiederbeschaffungswert**.
- **Händler kauft (Ankauf):** was du beim Verkauf bekommst – der **Portfoliowert** in HeimTicker.
- **Spanne** = 1 − Ankauf ÷ Verkauf. Kleine Barren und Münzen haben höhere Spannen als große Barren.

Zeigt eine Händlerseite nur den Verkaufspreis, schätzt HeimTicker den Ankauf mit dem Aufschlag aus den Einstellungen (Gold: Verkauf 16 % über Ankauf, Silber 27 %).

| Beispiel 10 g Gold | €/g |
| --- | --- |
| Online | 103,28 |
| Händler verkauft | 105,43 |
| Händler kauft | 100,70 |''',
      app: 'Bestand › „Händlerpreise“ (neben „+“) oder Position › „Händlerpreise“; Einstellungen › Edelmetall: Aufschlag je Metall.'),
  WikiArticle('stichtage', 'METALL', 'Stichtag, zwischen Stichtagen, fortgeschrieben, Pauschale',
      ['Stichtag', 'Interpolation', 'fortgeschrieben', 'Pauschale', 'Faktor'], '''
Jeder Stichtag liefert einen **Faktor** = Händlerpreis je Gramm ÷ Online-Preis je Gramm am selben Tag. Quellen: Kaufpreise, Verkaufserlöse, Stichtagspreise und Händlerpreise derselben Größe.

| Grundlage | Bedeutung |
| --- | --- |
| Stichtag | an diesem Tag liegt ein Preis vor |
| zwischen Stichtagen | Faktor gleitet linear zwischen zwei Stichtagen |
| letzter Stichtag fortgeschrieben | nach dem letzten Stichtag gilt dessen Faktor × aktueller Online-Preis |
| Entwicklung anderer Größen übertragen | ab 0.9.1: gibt es nach dem letzten Stichtag neuere Händlerpreise **anderer Größen im Bestand**, wird deren Veränderung auf den eigenen Faktor übertragen – der eigene Aufschlag bleibt, nur die Bewegung kommt von der anderen Größe |
| Pauschalabweichung | vor dem ersten Stichtag gelten die Pauschalwerte aus den Einstellungen |

So folgt der Wert dem Börsenpreis, behält aber die Händlerspanne deiner Größe.''',
      app: 'Bestand › Metallposition › „Grundlage heute“; gestrichelte Linien in der Grafik = Pauschale oder fortgeschrieben, gepunktete = Entwicklung anderer Größen übertragen.'),
  WikiArticle('je-kauf', 'METALL', 'Bewertung je Kauf (mit eigenem Gewicht)', ['Bewertung je Kauf', 'Gewicht', 'Los', 'Bewertungsdetails'], '''
Ab Version 0.7.0 bewertet HeimTicker jeden Metallkauf mit **seinem eigenen Gewicht** und der Händlerspanne **seiner Größe**:

Wert = Σ Restmenge × Gewicht × Händler-kauft-Preis je Gramm der Größe

Beispiel Position „Gold“ mit 1 × 10 g und 2 × 5 g: 20 g, nicht 3 × 10 g = 30 g.

Ein **Verkauf** baut den ältesten Kauf gleichen Gewichts ab. Der Einstand bleibt nach Durchschnittskosten.''',
      app: 'Position › „Bewertung“ (Tabelle je Kauf); Bestand › „Bewertungsdetails Edelmetall“.'),
  WikiArticle('gold-silber', 'METALL', 'Gold/Silber-Verhältnis', ['Gold/Silber', 'Ratio', 'Verhältnis'], '''
Das **Gold/Silber-Verhältnis** gibt an, wie viele Unzen Silber eine Unze Gold kostet.

- Historisch meist zwischen 40 und 90.
- Hohe Werte: Silber ist im Verhältnis zu Gold günstig; niedrige Werte: teuer.
- Manche Anleger schichten bei Extremwerten zwischen beiden Metallen um – eine Garantie für eine Rückkehr zum Mittelwert gibt es nicht.''',
      app: 'Analysen › Portfolio › „Gold/Silber-Verhältnis (10 Jahre)“.'),
  WikiArticle('aufschlag', 'METALL', 'Händleraufschlag gegenüber dem Metallwert', ['Aufschlag', 'Prämie', 'Metallwert'], '''
Der **Händleraufschlag** = Händlerpreis ÷ (Online-Preis × Feingewicht) − 1.

- Bei Gold-Barren ab 10 g typisch 2–6 %, bei 1-g-Barren deutlich mehr.
- Silber trägt in Deutschland Umsatzsteuer (Barren 19 %, viele Münzen differenzbesteuert); der Aufschlag liegt daher oft bei 20–30 %.
- Der Ankauf liegt meist unter dem Online-Preis.''',
      app: 'Analysen › Portfolio › „Händleraufschlag gegenüber dem Metallwert“.'),
];

/// Artikel zu einer Beschriftung in der App (für das „?“ an Kennzahlen).
String? wikiIdFor(String label) {
  final l = label.toLowerCase();
  const map = [
    ('50/200', 'sma-cross'), ('200-tage', 'sma-cross'), ('50 tage', 'sma-cross'), ('200 tage', 'sma-cross'),
    ('golden', 'sma-cross'), ('rsi', 'rsi'), ('macd', 'macd'), ('bollinger', 'bollinger'), ('kerzen', 'kerzen'),
    ('ampel', 'ampel'), ('saison', 'saison'), ('volatilität', 'volatilitaet'), ('beta', 'beta'),
    ('korrelation', 'korrelation'), ('heatmap', 'heatmap'), ('aufteilung', 'heatmap'), ('zeitgewichtet', 'twr'),
    ('vom umsatz zum gewinn', 'guv-fluss'), ('gewinn- und verlust', 'guv-fluss'), ('wasserfall', 'guv-fluss'),
    ('cashflow-wasserfall', 'cashflow'), ('free cashflow', 'cashflow'), ('cash-conversion', 'cashflow'),
    ('eigenkapitalrendite', 'roe'), ('roe', 'roe'), ('ausschüttung', 'ausschuettung'), ('verwässerung', 'ausschuettung'),
    ('bilanzstruktur', 'bilanzstruktur'), ('piotroski', 'piotroski'), ('altman', 'piotroski'), ('scores', 'piotroski'),
    ('kostenquote', 'margen'), ('marge', 'margen'),
    ('dietz', 'dietz'), ('rendite', 'dietz'), ('einstand', 'einstand'), ('geschäftszahlen', 'umsatz'),
    ('gold/silber', 'gold-silber'), ('händleraufschlag', 'aufschlag'), ('bewertung je kauf', 'je-kauf'),
    ('bewertungsdetails', 'je-kauf'), ('händlerpreise', 'haendlerpreise'), ('händler kauft', 'haendlerpreise'),
    ('online-preis', 'online-preis'), ('grundlage', 'stichtage'), ('bewertung ', 'stichtage'),
  ];
  for (final (k, id) in map) {
    if (l.contains(k)) return id;
  }
  return null;
}
