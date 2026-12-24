// Widget-Schnappschüsse: Die App rechnet, die Widgets zeichnen nur.
// Eine JSON-Datei versorgt App-Kacheln, Android-Widgets (über home_widget) und das KDE-Plasmoid.

import 'dart:convert';
import 'dart:io';

import 'package:home_widget/home_widget.dart';

import 'analysis.dart';
import 'engine.dart';
import 'lists.dart';
import 'models.dart';
import 'providers.dart';
import 'reports.dart' show PortfolioWorth;
import 'security.dart';
import 'store.dart';
import 'style.dart';
import 'widget_modules.dart';

const androidProvider = 'de.tvlight.tvlight.TvlWidgetProvider';
const snapshotKey = 'tvlight_snapshot';
const snapshotFormat = 'tvlight-widgets-3'; // ab 0.5.1 mit 'style' je Kachel

DateTime rangeStart(String range, DateTime now) => rangeStartFor(range, now);

const rangeLabels = {'1T': '1 Tag', '1W': '1 Woche', '1M': '1 Monat', 'YTD': 'Seit Jahresbeginn', '1J': '1 Jahr', '5J': '5 Jahre', '10J': '10 Jahre', 'MAX': 'Max (seit Beginn)'};

// Zusätzlich alle von Analyse- und Vergleichskacheln übernommenen Zeiträume.
final widgetRangeLabels = Map<String, String>.unmodifiable({
  for (final entry in rangeLabels.entries) ...{
    entry.key: entry.value,
    if (entry.key == '1M') ...{'3M': '3 Monate', '6M': '6 Monate'},
    if (entry.key == '1J') ...{'2J': '2 Jahre', '3J': '3 Jahre'},
  },
});

// Nur Kacheln mit einem Verlauf oder Zeitraumvergleich erhalten die Auswahl.
const rangedTileTypes = {
  'PORTFOLIO', 'PORTFOLIO_CHART', 'PORTFOLIO_BENCH', 'EINZELWERT', 'KURSCHART',
  'KURS_BENCH', 'VERGLEICH', 'ANALYSE', 'AMPEL', 'ONLINE', 'FAVORITEN', 'LISTE',
  'FIRMA', 'SPEZIAL',
};

const tileTypeLabels = {
  'PORTFOLIO': 'Mein Portfolio (Kennzahlen)',
  'PORTFOLIO_CHART': 'Portfolioentwicklung (Chart)',
  'POSITIONEN': 'Positionen mit Gewinn/Verlust',
  'EINZELWERT': 'Einzelwert (Kennzahlen)',
  'KURSCHART': 'Kurschart einer Position',
  'FAVORITEN': 'Favoriten',
  'NACHRICHTEN': 'Nachrichten (Portfolio/Favoriten oder eine Position)',
  'ANALYSE': 'Analyse einer Position (Indikator-Ampel)',
  'VERGLEICH': 'Vergleichsgruppe gegen Vergleichsindex',
  'LISTE': 'Liste (Bestand, Favoriten oder eigene Liste) mit Veränderung',
  'PORTFOLIO_BENCH': 'Portfolio gegen Benchmark',
  'KURS_BENCH': 'Einzelwert gegen Benchmark',
  'AMPEL': 'Indikator-Ampel einer Position',
  'FUNDAMENTAL': 'Fundamentaldaten einer Position',
  'ONLINE': 'Online-Abfrage (beliebiges Symbol)',
  'EDELMETALL': 'Edelmetall (Gewicht, Händlerpreise)',
  'BERICHTE': 'Berichte',
  'WISSEN': 'Wissen (Wiki-Artikel)',
  'FIRMA': 'Firma und Geschäftszahlen',
  'SPEZIAL': 'Spezialanalyse',
};

/// F2 (ab 0.9.0): Kennzahlzeilen nach Auswahl (Standard: Investiert, Wiederbeschaffung + G/V, Verkaufswert + G/V).
List<Map<String, dynamic>> portfolioRows(PortfolioWorth w, List<String> details) {
  final d = details.isEmpty ? defaultTileDetails : details;
  final grams = <String, double>{};
  for (final p in w.held) {
    if (p.grams > 0) grams[p.inst.metal] = (grams[p.inst.metal] ?? 0) + p.grams;
  }
  return [
    for (final k in d)
      ...switch (k) {
        'INVESTIERT' => [_row('Investiert', fmtEur(w.invested))],
        'WIEDERBESCHAFFUNG' => [
            _row('Wiederbeschaffung', fmtEur(w.replacement),
                change: '${fmtEur(w.replacementGain)} · ${fmtPct(w.replacementGainPct)}', up: w.replacementGain >= 0)
          ],
        'VERKAUFSWERT' => [
            _row('Verkaufswert', fmtEur(w.sale), change: '${fmtEur(w.saleGain)} · ${fmtPct(w.saleGainPct)}', up: w.saleGain >= 0)
          ],
        'REALISIERT' => [_row('Realisiert', fmtEur(w.realized), up: w.realized >= 0)],
        'ERTRAEGE' => [_row('Erträge', fmtEur(w.income))],
        'GEWICHT' => [for (final e in grams.entries) _row('${metalLabels[e.key] ?? e.key} fein', fmtWeight(e.value))],
        _ => const <Map<String, dynamic>>[],
      },
  ];
}

/// Zwei normierte Reihen (Start 100) auf gemeinsamen Daten.
Map<String, dynamic> benchChart(String label, List<PricePoint> mine, List<PricePoint> bench, String benchLabel, {int max = 80}) {
  final dates = sampleList(mine.map((p) => p.date).toList(), max);
  List<double?> at(List<PricePoint> l) =>
      [for (final d in dates) lastOnOrBefore(l, d) == null ? null : _r2(lastOnOrBefore(l, d)!.value)];
  return {
    'dates': [for (final d in dates) isoDay(d)],
    'labels': [label, if (bench.isNotEmpty) benchLabel],
    'colors': [colorGroup, if (bench.isNotEmpty) colorBench],
    'lines': [at(mine), if (bench.isNotEmpty) at(bench)],
    'bars': null,
  };
}

/// Farben der Gruppenmitglieder (Index orange, Gruppe blau).
const compareColors = ['#3A9D5D', '#B4442E', '#7B5BB6', '#1F9AA8', '#9A7B1F', '#C2185B', '#5D6D7E', '#8D6E63'];
const colorGroup = '#2E6DB4', colorBench = '#E08A00';

/// Daten eines Gruppenvergleichs: normierte Reihen (Start 100) der Mitglieder, Gruppe und Index.
/// Ab 0.9.0 gilt immer der gewählte Zeitraum: Werte mit kürzerer Kurshistorie beginnen später bei 100 (0 %) und
/// sind als unvollständig markiert ([complete] = false); sie zählen nicht zur gleichgewichteten Gruppe.
class CompareData {
  final List<Instrument> members;
  final List<List<PricePoint>> normalized; // je Mitglied, ab Start bzw. ab dem ersten eigenen Kurs
  final List<PricePoint> group, bench;
  final DateTime? start;
  final List<bool> complete; // je Mitglied: Kurse ab Start vorhanden
  const CompareData(this.members, this.normalized, this.group, this.bench, this.start, [this.complete = const []]);
  bool isComplete(int i) => i < complete.length ? complete[i] : true;
  List<int> get incomplete => [for (var i = 0; i < members.length; i++) if (normalized[i].isNotEmpty && !isComplete(i)) i];
}

CompareData compareData(AppStore s, CompareGroup g, DateTime from, {TileConfig? tile}) {
  final benchmark = s.benchmarkFor(tile);
  final members = [for (final id in g.instrumentIds) if (s.instruments[id] != null) s.instruments[id]!];
  final series = [for (final m in members) s.analysisSeries(m)];
  final usable = [for (var i = 0; i < members.length; i++) if (series[i].length >= 2) i];
  final start = compareStart([for (final i in usable) series[i]], from);
  if (start == null || usable.isEmpty) {
    return CompareData(members, [for (final _ in members) <PricePoint>[]], [], [], null, [for (final _ in members) false]);
  }
  final complete = [for (var i = 0; i < members.length; i++) usable.contains(i) && coversFrom(series[i], start)];
  final full = [for (final i in usable) if (complete[i]) i];
  final ref = series[full.isNotEmpty ? full.first : usable.first];
  final bench = _benchmarkLine(benchmark, start, ref.last.date);
  final dates = [for (final p in ref) if (!p.date.isBefore(start)) p.date];
  final norm = [for (var i = 0; i < members.length; i++) usable.contains(i) ? normalize(series[i], start) : <PricePoint>[]];
  return CompareData(
    members,
    norm,
    equalWeightIndex([for (final i in full) series[i]], start, dates),
    bench,
    start,
    complete,
  );
}

/// Kacheltypen, die eine Position brauchen bzw. optional erlauben.
const tileTypesWithInstrument = {'EINZELWERT', 'KURSCHART', 'ANALYSE', 'KURS_BENCH', 'AMPEL', 'FUNDAMENTAL', 'FIRMA', 'SPEZIAL'};
const tileTypesOptionalInstrument = {'NACHRICHTEN'};

/// Farben der Chart-Linien (auch für Android und Plasmoid).
const colorValue = '#2E6DB4';
const colorBought = '#7A7A7A';
const colorSold = '#E08A00';
const colorPrice = '#2E6DB4';
// ab 0.9.0 (F4): Verkaufswert, Wiederbeschaffungswert, Investiert
const colorSaleValue = '#00897B';
const colorReplacement = '#4FA3E0';
const colorInvested = '#8E6CC9';

List<double> sample(List<double> v, int max) {
  if (v.length <= max) return v;
  final out = <double>[];
  for (var i = 0; i < max; i++) {
    out.add(v[(i * (v.length - 1) / (max - 1)).round()]);
  }
  return out;
}

List<T> sampleList<T>(List<T> v, int max) {
  if (v.length <= max) return v;
  return [for (var i = 0; i < max; i++) v[(i * (v.length - 1) / (max - 1)).round()]];
}

double _r2(double v) => (v * 100).roundToDouble() / 100;

Map<String, dynamic> _row(String label, String value, {String change = '', bool? up}) =>
    {'label': label, 'value': value, 'change': change, 'up': up};

String _qty(double q) => fmtNum(q, digits: q == q.roundToDouble() ? 0 : 4);

/// Chart-Daten: gemeinsame Datumsachse, mehrere Linien, optional Gewinn/Verlust-Balken.
/// Bestandsentwicklung (ab 0.9.0, F4): Hauptlinie Verkaufswert, zuschaltbar Wiederbeschaffungswert und
/// Investiert (Ø-Kosten). 'trades' = Käufe/Verkäufe je Messabschnitt als Balken in der Liniengrafik, die den
/// Sprung der Linie überbrücken (von Wert − Zufluss bis Wert). Darunter wie bisher Gewinn/Verlust je Messpunkt.
Map<String, dynamic> portfolioChart(List<HistoryPoint> pts,
    {int max = 80, bool replacement = false, bool invested = false}) {
  final s = sampleList(pts, max);
  final withRepl = replacement && s.any((p) => p.replacement != null);
  final trades = <Map<String, dynamic>>[];
  for (var i = 0; i < s.length; i++) {
    final buy = i == 0 ? s[0].bought : s[i].bought - s[i - 1].bought;
    final sell = i == 0 ? s[0].sold : s[i].sold - s[i - 1].sold;
    final rz = i == 0 ? s[0].realized : s[i].realized - s[i - 1].realized;
    if (buy.abs() < 0.005 && sell.abs() < 0.005) continue;
    trades.add({'i': i, 'buy': _r2(buy), 'sell': _r2(sell), 'realized': _r2(rz)});
  }
  return {
    'dates': [for (final p in s) isoDay(p.date)],
    'labels': ['Verkaufswert', if (withRepl) 'Wiederbeschaffungswert', if (invested) 'Investiert'],
    'colors': [colorSaleValue, if (withRepl) colorReplacement, if (invested) colorInvested],
    'lines': [
      [for (final p in s) _r2(p.value)],
      if (withRepl) [for (final p in s) p.replacement == null ? null : _r2(p.replacement!)],
      if (invested) [for (final p in s) _r2(p.heldCost)],
    ],
    'trades': trades,
    'bars': [for (final p in s) _r2(p.gain)],
    'barsLabel': 'Gewinn/Verlust',
  };
}

Map<String, dynamic> priceChart(String label, List<PricePoint> pts, {int max = 80}) {
  final s = sampleList(pts, max);
  return {
    'dates': [for (final p in s) isoDay(p.date)],
    'labels': [label],
    'colors': [colorPrice],
    'lines': [
      [for (final p in s) _r2(p.value)]
    ],
    'bars': null,
  };
}

String _ago(DateTime t, DateTime now) {
  final m = now.difference(t).inMinutes;
  if (m < 60) return 'vor ${m < 1 ? 1 : m} Min.';
  if (m < 24 * 60) return 'vor ${m ~/ 60} Std.';
  final l = t.toLocal();
  return '${l.day.toString().padLeft(2, '0')}.${l.month.toString().padLeft(2, '0')}.';
}

/// Kurschart mit gleitenden Durchschnitten 50/200 Tage (für die Analyse-Kachel).
Map<String, dynamic> analysisChart(String label, List<PricePoint> full, DateTime from, {int max = 80}) {
  final closes = full.map((p) => p.value).toList();
  final s50 = sma(closes, 50), s200 = sma(closes, 200);
  final idx = [for (var i = 0; i < full.length; i++) if (!full[i].date.isBefore(from)) i];
  final pick = sampleList(idx, max);
  return {
    'dates': [for (final i in pick) isoDay(full[i].date)],
    'labels': [label, '50 Tage', '200 Tage'],
    'colors': [colorPrice, '#E08A00', '#7A7A7A'],
    'lines': [
      [for (final i in pick) _r2(closes[i])],
      [for (final i in pick) s50[i] == null ? null : _r2(s50[i]!)],
      [for (final i in pick) s200[i] == null ? null : _r2(s200[i]!)],
    ],
    'bars': null,
  };
}

/// Keine Scheinrendite, wenn der Index erst deutlich später beginnt oder früher endet.
List<PricePoint> _benchmarkLine(List<PricePoint> benchmark, DateTime start, DateTime end) {
  if (benchmark.isEmpty || !start.isBefore(end)) return const [];
  final window = [for (final p in benchmark) if (!p.date.isBefore(start) && !p.date.isAfter(end)) p];
  if (window.length < 2 || !coversFrom(window, start) || window.last.date.isBefore(end.subtract(const Duration(days: 7)))) {
    return const [];
  }
  return normalize(window, start);
}

Map<String, dynamic> buildTile(AppStore s, TileConfig t) {
  final now = today();
  final from = rangeStart(t.range, now);
  final symbol = s.benchmarkSymbolFor(t);
  final benchmark = s.benchmarkFor(t);
  final benchLabel = benchmarkLabels[symbol] ?? symbol;
  double? perf(List<PricePoint> l) => l.length < 2 ? null : l.last.value / 100 - 1;
  String comparison(List<PricePoint> line) => symbol.isEmpty ? '' :
      ' · $symbol ${line.isEmpty ? 'nicht verfügbar' : fmtPct(perf(line))}';
  List<PricePoint> benchmarkLine(List<PricePoint> mine) {
    if (mine.length < 2) return const [];
    return _benchmarkLine(benchmark, mine.first.date, mine.last.date);
  }

  // 1T: Die Suche überbrückt das Wochenende, der Chart zeigt nur das letzte Kurspaar.
  List<PricePoint> prices(Instrument inst) {
    final points = s.chartSeries(inst, from);
    return t.range == '1T' && points.length > 2 ? points.sublist(points.length - 2) : points;
  }

  ({Instrument inst, double? price, double? change}) widgetLine(Instrument inst) {
    final series = s.analysisSeries(inst);
    final price = series.isEmpty ? s.priceOn(inst, now).price : series.last.value;
    final start = t.range == 'MAX' ? series.firstOrNull : lastOnOrBefore(series, from);
    final change = listPeriods.contains(t.range)
        ? periodChange(series, t.range, now)
        : series.length < 2 || start == null || start.value == 0 ? null : series.last.value / start.value - 1;
    return (inst: inst, price: price, change: change);
  }

  final base = <String, dynamic>{
    'id': t.id,
    'type': t.type,
    'size': t.size,
    'range': t.range,
    if (rangedTileTypes.contains(t.type)) 'rangeLabel': widgetRangeLabels[t.range] ?? t.range,
    'title': t.title.isNotEmpty ? t.title : tileTypeLabels[t.type] ?? t.type,
    'headline': '–',
    'sub': '',
    'up': null,
    'rows': <Map<String, dynamic>>[],
    'spark': <double>[],
    'chart': null,
    'table': null,
    'style': resolveTileStyle(t, s.settings),
  };
  switch (t.type) {
    case 'FIRMA':
    case 'SPEZIAL':
      fillWidgetModule(s, t, base, now, from);
      // Indikatoren haben eigene Einheiten: Indexrendite separat statt auf derselben Achse.
      final inst = s.instruments[t.instrumentId];
      if (inst != null && symbol.isNotEmpty && (t.type == 'SPEZIAL' || t.module == 'CHART')) {
        final points = s.analysisSeries(inst).where((p) => !p.date.isAfter(now) && !p.date.isBefore(from)).toList();
        final view = t.range == '1T' && points.length > 2 ? points.sublist(points.length - 2) : points;
        if (view.length >= 2) base['sub'] = '${base['sub']}${comparison(benchmarkLine(view))}';
      }
    case 'PORTFOLIO':
    case 'PORTFOLIO_CHART':
    case 'PORTFOLIO_BENCH':
      // ab 0.9.0 (F2): Investiert, Wiederbeschaffung + Gewinn, Verkaufswert + Gewinn (Details wählbar);
      // optional nur eine Assetklasse (scope)
      bool inc(Instrument i) => t.scope.isEmpty || assetClassOf(i) == t.scope;
      final w = s.worthOn(now, t.scope.isEmpty ? null : inc);
      if (t.title.isEmpty) {
        final title = t.type == 'PORTFOLIO_BENCH' && symbol.isEmpty ? 'Portfolio (zeitgewichtet)' : tileTypeLabels[t.type];
        base['title'] = t.scope.isEmpty ? title : '$title · ${t.scope}';
      }
      base['headline'] = fmtEur(w.sale);
      base['sub'] = 'Gewinn ${fmtEur(w.saleGain)} (${fmtPct(w.saleGainPct)}) · ${widgetRangeLabels[t.range]}';
      base['up'] = w.saleGain >= 0;
      final rows = portfolioRows(w, t.details);
      if (t.type == 'PORTFOLIO' && symbol.isNotEmpty && w.invested > 0) {
        final index = rows.indexWhere((row) => row['label'] == 'Investiert');
        if (index >= 0) {
          final ref = s.benchmarkInvestment(w, t);
          rows.insert(index + 1, _row(symbol, ref == null ? 'Kurse fehlen' : fmtEur(ref.value),
              change: ref == null ? '' : fmtPct(ref.value / w.invested - 1),
              up: ref == null ? null : ref.value >= w.invested));
        }
      }
      base['rows'] = rows;
      final pts = s.portfolioSeries(t.range, replacement: false, include: t.scope.isEmpty ? null : inc);
      base['spark'] = sample(pts.map((h) => h.value).toList(), 60);
      if (t.type == 'PORTFOLIO_CHART') base['chart'] = portfolioChart(pts);
      if (t.type == 'PORTFOLIO_BENCH') {
        final twr = twrIndex(pts);
        final bench = benchmarkLine(twr);
        base['chart'] = benchChart('Portfolio (zeitgewichtet)', twr, bench, benchLabel);
        base['sub'] = 'Portfolio ${fmtPct(perf(twr))}${comparison(bench)} · ${widgetRangeLabels[t.range]}';
      }
    case 'EINZELWERT':
    case 'KURSCHART':
    case 'KURS_BENCH':
      final inst = s.instruments[t.instrumentId];
      if (inst == null) {
        base['sub'] = 'Position nicht gefunden';
        break;
      }
      if (t.title.isEmpty) base['title'] = inst.name;
      final ser = prices(inst);
      final price = s.priceOn(inst, now);
      double? change;
      if (ser.length >= 2 && ser.first.value != 0) change = ser.last.value / ser.first.value - 1;
      final unit = inst.valuation == 'KURS' && isOunceFuture(inst.symbol) ? ' je Unze (Terminkurs)' : '';
      base['headline'] = '${fmtEur(price.price)}$unit';
      base['sub'] = '${widgetRangeLabels[t.range]}: ${fmtPct(change)} · ${methodLabels[price.method] ?? price.method}';
      base['up'] = change == null ? null : change >= 0;
      final pws = s.worthOn(now, (i) => i.id == inst.id).held.toList();
      final pw = pws.isEmpty ? null : pws.first;
      if (pw != null) {
        base['rows'] = [
          _row('Bestand', _qty(pw.qty)),
          ...portfolioRows(PortfolioWorth(now, [pw]), t.details),
        ];
      }
      base['spark'] = sample(ser.map((p) => p.value).toList(), 60);
      if (t.type == 'KURSCHART') base['chart'] = priceChart(inst.name, ser);
      if (t.type == 'KURS_BENCH' && ser.length >= 2) {
        final mine = normalize(ser, ser.first.date);
        final bench = benchmarkLine(mine);
        base['chart'] = benchChart(inst.name, mine, bench, benchLabel);
        base['sub'] = '${widgetRangeLabels[t.range]}: ${fmtPct(perf(mine))}${comparison(bench)}';
      }
    case 'POSITIONEN':
      // ab 0.9.0: Werte aus portfolioWorth (Investiert nach Ø-Kosten, Verkaufs-/Wiederbeschaffungswert)
      bool incP(Instrument i) => t.scope.isEmpty || assetClassOf(i) == t.scope;
      final w = s.worthOn(now, t.scope.isEmpty ? null : incP);
      final list = [...w.held]..sort((a, b) => b.sale.compareTo(a.sale));
      final rows = <Map<String, dynamic>>[];
      final table = <List<String>>[];
      for (final p in list) {
        final shown = t.details.contains('WIEDERBESCHAFFUNG') && !t.details.contains('VERKAUFSWERT')
            ? (p.replacement, p.replacementGain, p.replacementGainPct)
            : (p.sale, p.saleGain, p.saleGainPct);
        rows.add(_row(p.inst.name, fmtEur(shown.$1), change: '${fmtEur(shown.$2)} · ${fmtPct(shown.$3)}', up: shown.$2 >= 0));
        table.add([
          p.inst.name, _qty(p.qty), fmtEur(p.invested), fmtEur(p.replacement), fmtEur(p.sale), fmtEur(p.saleGain),
          fmtPct(p.saleGainPct), fmtEur(p.realized),
        ]);
      }
      base['headline'] = 'G/V ${fmtEur(w.saleGain)}';
      base['sub'] = 'Verkaufswert ${fmtEur(w.sale)} · ${fmtPct(w.saleGainPct)} auf Investiert';
      base['up'] = w.saleGain >= 0;
      base['rows'] = rows;
      base['table'] = {
        'header': ['Position', 'Bestand', 'Investiert', 'Wiederbeschaffung', 'Verkaufswert', 'G/V', 'G/V %', 'Realisiert'],
        'rows': table,
      };
    case 'FAVORITEN':
      final favs = s.instruments.values.where((i) => i.favorite).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      final rows = <Map<String, dynamic>>[];
      for (final inst in favs) {
        final line = widgetLine(inst);
        rows.add(_row(inst.name, fmtEur(line.price), change: fmtPct(line.change),
            up: line.change == null ? null : line.change! >= 0));
      }
      base['headline'] = '${favs.length} Werte';
      base['sub'] = favs.isEmpty ? 'Keine Favoriten markiert' : 'Veränderung · ${widgetRangeLabels[t.range]}';
      base['rows'] = rows;
    case 'NACHRICHTEN':
      final nowUtc = DateTime.now().toUtc();
      final inst = s.instruments[t.instrumentId];
      final list = s.news.where((n) => inst == null || n.instrumentIds.contains(inst.id)).toList();
      final unread = list.where((n) => !s.newsRead.contains(n.id)).length;
      if (inst != null && t.title.isEmpty) base['title'] = 'Nachrichten: ${inst.name}';
      base['headline'] = unread == 0 ? 'nichts Neues' : '$unread neu';
      final adhoc = list.where((n) => n.adhoc && !s.newsRead.contains(n.id)).length;
      base['sub'] = '${list.length} Meldungen${adhoc > 0 ? ' · $adhoc Ad-hoc neu' : ''}';
      base['up'] = null;
      base['rows'] = [
        for (final n in list.take(t.size == 'L' ? 12 : 6))
          _row('${s.newsRead.contains(n.id) ? '' : '● '}${n.adhoc ? '[Ad-hoc] ' : ''}${n.title}',
              _ago(n.published, nowUtc),
              change: n.sentiment == null ? '' : (n.sentiment! >= 0.15 ? 'positiv' : n.sentiment! <= -0.15 ? 'negativ' : ''),
              up: n.sentiment == null || n.sentiment!.abs() < 0.15 ? null : n.sentiment! > 0),
      ];
      base['links'] = [for (final n in list.take(12)) n.link];
    case 'VERGLEICH':
      final g = s.groupById(t.instrumentId);
      if (g == null) {
        base['sub'] = 'Vergleichsgruppe nicht gefunden';
        break;
      }
      if (t.title.isEmpty) base['title'] = 'Vergleich: ${g.name}';
      final cd = compareData(s, g, from, tile: t);
      final gp = perf(cd.group), bp = perf(cd.bench);
      base['headline'] = fmtPct(gp);
      base['up'] = gp == null ? null : gp >= 0;
      base['sub'] = 'gleichgewichtet · ${t.range}${comparison(cd.bench)}';
      base['rows'] = [
        for (var i = 0; i < cd.members.length; i++)
          cd.isComplete(i)
              ? _row(cd.members[i].name, '', change: fmtPct(perf(cd.normalized[i])), up: perf(cd.normalized[i]) == null ? null : perf(cd.normalized[i])! >= 0)
              : _row('${cd.members[i].name} ¹', 'vollständige Daten nicht verfügbar'),
        if (bp != null) _row(benchLabel, '', change: fmtPct(bp), up: bp >= 0),
      ];
      if (cd.group.length >= 2) {
        final dates = sampleList(cd.group.map((p) => p.date).toList(), 80);
        List<double?> at(List<PricePoint> l) => [for (final d in dates) lastOnOrBefore(l, d) == null ? null : _r2(lastOnOrBefore(l, d)!.value)];
        base['chart'] = {
          'dates': [for (final d in dates) isoDay(d)],
          'unit': 'Pkt.',
          'identifiers': [for (final m in cd.members) m.symbol.isNotEmpty ? m.symbol : m.isin.isNotEmpty ? m.isin : m.id],
          'labels': [
            for (var i = 0; i < cd.members.length; i++)
              cd.isComplete(i) || cd.normalized[i].isEmpty
                  ? cd.members[i].name
                  : '${cd.members[i].name} (ab ${deDay(cd.normalized[i].first.date)})',
            'Gruppe',
            if (bp != null) benchLabel,
          ],
          'colors': [for (var i = 0; i < cd.members.length; i++) compareColors[i % compareColors.length], colorGroup, if (bp != null) colorBench],
          'lines': [...cd.normalized.map(at), at(cd.group), if (bp != null) at(cd.bench)],
          'bars': null,
        };
        base['spark'] = sample(cd.group.map((p) => p.value).toList(), 60);
      }
    case 'LISTE':
      final id = t.instrumentId.isEmpty ? listFavoriten : t.instrumentId;
      if (!isFixedList(id) && s.groupById(id) == null) {
        base['sub'] = 'Liste nicht gefunden';
        break;
      }
      if (t.title.isEmpty) base['title'] = listName(s, id);
      final lines = [for (final i in listMembers(s, id)) widgetLine(i)];
      final ch = lines.map((l) => l.change).whereType<double>().toList();
      final avg = ch.isEmpty ? null : ch.reduce((a, b) => a + b) / ch.length;
      final ups = ch.where((c) => c >= 0).length;
      base['headline'] = '${lines.length} Werte';
      base['sub'] = ch.isEmpty ? 'noch keine Kurse' : 'Ø ${fmtPct(avg)} · $ups steigend, ${ch.length - ups} fallend · ${widgetRangeLabels[t.range]}';
      base['up'] = avg == null ? null : avg >= 0;
      base['rows'] = [
        for (final l in lines)
          _row(l.inst.name, l.price == null ? '–' : fmtEur(l.price),
              change: fmtPct(l.change), up: l.change == null ? null : l.change! >= 0),
      ];
    case 'ANALYSE':
    case 'AMPEL':
      final inst = s.instruments[t.instrumentId];
      if (inst == null) {
        base['sub'] = 'Position nicht gefunden';
        break;
      }
      if (t.title.isEmpty) base['title'] = 'Analyse: ${inst.name}';
      final twoY = DateTime.utc(now.year - 2, now.month, now.day);
      final full = s.analysisSeries(inst);
      final sig = technicalSignal([for (final p in full) if (!p.date.isBefore(twoY)) p.value]);
      base['headline'] = verdictLabels[sig.verdict] ?? sig.verdict;
      base['up'] = sig.verdict == 'KAUFEN' ? true : (sig.verdict == 'VERKAUFEN' ? false : null);
      final vol = volatility(full.where((p) => !p.date.isBefore(DateTime.utc(now.year - 1, now.month, now.day))).map((p) => p.value).toList());
      base['sub'] = 'Indikatoren ${sig.score >= 0 ? '+' : ''}${sig.score} · Volatilität ${fmtPct(vol)} p. a.';
      base['rows'] = [
        for (final r in sig.reasons)
          _row(r.$1, '', change: r.$2 > 0 ? '+1' : (r.$2 < 0 ? '−1' : '0'), up: r.$2 == 0 ? null : r.$2 > 0),
      ];
      final start = t.range == '1T' && full.length >= 2 ? full[full.length - 2].date : from;
      base['spark'] = sample(full.where((p) => !p.date.isBefore(start)).map((p) => p.value).toList(), 60);
      if (t.type == 'ANALYSE') base['chart'] = analysisChart(inst.name, full, start);
    // ------------------------------------------------ ab 0.9.0 (Z9, Mockup 12)
    case 'ONLINE':
      final inst = s.instruments[t.instrumentId];
      if (inst == null) {
        base['headline'] = 'Symbol abfragen';
        base['sub'] = 'Kachel antippen: Aktie, ETF, Rohstoff oder Index suchen';
        break;
      }
      if (t.title.isEmpty) base['title'] = 'Online-Abfrage: ${inst.name}';
      final ser = prices(inst);
      final price = s.priceOn(inst, now);
      double? dayChange;
      if (ser.length >= 2 && ser[ser.length - 2].value != 0) dayChange = ser.last.value / ser[ser.length - 2].value - 1;
      final twoY = DateTime.utc(now.year - 2, now.month, now.day);
      final sig = technicalSignal(s.analysisSeries(inst).where((p) => !p.date.isBefore(twoY)).map((p) => p.value).toList());
      final held = s.quantityOf(inst.id).abs() > 1e-12;
      base['headline'] = fmtEur(price.price);
      base['sub'] = '${inst.symbol} · heute ${fmtPct(dayChange)} · ${held ? 'im Bestand' : 'nicht im Bestand'}';
      base['up'] = dayChange == null ? null : dayChange >= 0;
      final pos = sig.reasons.where((r) => r.$2 > 0).length;
      base['rows'] = [
        _row('Ampel', verdictLabels[sig.verdict] ?? sig.verdict,
            change: '$pos von ${sig.reasons.length} positiv', up: sig.verdict == 'KAUFEN' ? true : (sig.verdict == 'VERKAUFEN' ? false : null)),
        _row('Quelle', 'Yahoo Finance'),
      ];
      base['spark'] = sample(ser.map((p) => p.value).toList(), 60);
      base['chart'] = priceChart(inst.name, ser);
    case 'FUNDAMENTAL':
      final inst = s.instruments[t.instrumentId];
      if (inst == null) {
        base['sub'] = 'Position nicht gefunden';
        break;
      }
      if (t.title.isEmpty) base['title'] = 'Fundamentaldaten: ${inst.name}';
      final tk = s.secTickerOf(inst);
      final f = tk == null ? null : s.fundamentals[tk];
      if (f == null || f.years.isEmpty) {
        base['headline'] = '–';
        base['sub'] = tk == null
            ? 'Keine US-Firma (SEC) – Kachel antippen'
            : 'Geschäftszahlen noch nicht geladen – Kachel antippen (Einstellungen: SEC-Kontakt)';
        break;
      }
      final y = f.years.last;
      String money(double? v) => v == null
          ? '–'
          : v.abs() >= 1e9
              ? '${fmtNum(v / 1e9, digits: 1)} Mrd. ${f.currency}'
              : v.abs() >= 1e6
                  ? '${fmtNum(v / 1e6, digits: 1)} Mio. ${f.currency}'
                  : '${fmtNum(v, digits: 0)} ${f.currency}';
      base['headline'] = money(y.values['revenue']);
      base['sub'] = 'Umsatz Geschäftsjahr ${y.year} · Quelle SEC · Stand ${deDay(f.fetchedAt)}';
      final g = f.growth('revenue');
      base['up'] = g == null ? null : g >= 0;
      final oneY = DateTime.utc(now.year - 1, now.month, now.day);
      double? b;
      if (benchmark.isNotEmpty) {
        final wr = weeklyReturns([s.analysisSeries(inst), benchmark], oneY, now);
        if (wr[0].length >= 8) b = beta(wr[0], wr[1]);
      }
      base['rows'] = [
        _row('Umsatzwachstum', fmtPct(g), up: g == null ? null : g >= 0),
        _row('Operative Marge', fmtPct(y.opMargin)),
        _row('Nettomarge', fmtPct(y.netMargin)),
        _row('Eigenkapitalquote', fmtPct(y.equityRatio)),
        if (y.values['eps'] != null) _row('Gewinn je Aktie', '${fmtNum(y.values['eps']!)} ${f.currency}'),
        if (b != null) _row('Beta zu $symbol', fmtNum(b, digits: 2)),
      ];
    case 'EDELMETALL':
      final w = s.worthOn(now, (i) => i.valuation == 'METALL');
      final byMetal = <String, ({double g, double sale, double repl, int lots, String method})>{};
      for (final p in w.held) {
        final o = byMetal[p.inst.metal] ?? (g: 0.0, sale: 0.0, repl: 0.0, lots: 0, method: p.method);
        byMetal[p.inst.metal] = (
          g: o.g + p.grams,
          sale: o.sale + p.sale,
          repl: o.repl + p.replacement,
          lots: o.lots + s.lotValuesOf(p.inst).length,
          method: o.method,
        );
      }
      base['headline'] = fmtEur(w.sale);
      base['sub'] = 'Verkaufswert · Wiederbeschaffung ${fmtEur(w.replacement)}';
      base['up'] = w.saleGain >= 0;
      base['rows'] = [
        for (final e in byMetal.entries)
          _row('${metalLabels[e.key] ?? e.key} · ${fmtWeight(e.value.g)} in ${e.value.lots} Käufen', fmtEur(e.value.sale),
              change: methodLabels[e.value.method] ?? e.value.method),
        for (final m in byMetal.keys)
          if (s.spotPerGram(m, now) case final o?) _row('${metalLabels[m] ?? m} online (${s.spotSource[m] ?? metalSymbols[m] ?? ''})', '${fmtEur(o)}/g'),
        _row('Gewinn/Verlust (Verkaufswert)', fmtEur(w.saleGain), change: fmtPct(w.saleGainPct), up: w.saleGain >= 0),
      ];
      if (byMetal.isEmpty) base['sub'] = 'Kein Edelmetall im Bestand';
    case 'BERICHTE':
      base['headline'] = 'Berichte';
      base['sub'] = 'Antippen: Bericht erstellen, als PDF speichern';
      base['rows'] = [
        _row('Portfolio-Entwicklung', 'PDF'),
        _row('Beschaffungsbericht Edelmetall', 'PDF'),
        _row('Bestandsliste', 'PDF'),
        _row('Verkäufe', 'PDF'),
      ];
    case 'WISSEN':
      final all = s.wiki;
      if (all.isEmpty) break;
      final a = s.wikiById(t.instrumentId) ?? all[now.difference(DateTime.utc(2020)).inDays % all.length];
      if (t.title.isEmpty) base['title'] = t.instrumentId.isEmpty ? 'Begriff des Tages' : 'Wissen';
      base['headline'] = a.title;
      final plain = a.body.replaceAll(RegExp(r'[#*_`>\[\]]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
      base['sub'] = plain.length > 160 ? '${plain.substring(0, 160)} …' : plain;
      base['rows'] = [_row('Kategorie', a.category), if (a.tags.isNotEmpty) _row('Stichworte', a.tags.take(4).join(', '))];
  }
  return base;
}

Map<String, dynamic> buildSnapshots(AppStore s) {
  final now = DateTime.now();
  return {
    'format': snapshotFormat,
    'updatedAt': now.toIso8601String(),
    'updatedLabel':
        'Stand ${deDay(now)} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
    'tiles': s.tiles.map((t) => buildTile(s, t)).toList(),
    'androidTiles': s.androidTiles.map((t) => buildTile(s, t)).toList(),
    'unreadNews': s.unreadNews,
    'dashboards': s.dashboards.map((d) => d.toJson()).toList(),
  };
}

/// Linux: feste Ablage für das Plasmoid (~/.local/share/hometicker/widgets.json).
String? linuxWidgetPath() {
  final env = Platform.environment;
  final base = env['XDG_DATA_HOME'] ?? (env['HOME'] == null ? null : '${env['HOME']}/.local/share');
  return base == null ? null : '$base/hometicker/widgets.json';
}

Future<void> writeSnapshots(Map<String, dynamic> snap, Directory dataDir) async {
  final text = jsonEncode(snap);
  File('${dataDir.path}${Platform.pathSeparator}widgets.json').writeAsStringSync(text);
  if (Platform.isLinux) {
    final p = linuxWidgetPath();
    if (p != null) {
      final f = File(p);
      f.parent.createSync(recursive: true);
      restrictToOwner(f.parent.path, directory: true); // ab 0.7.1: Werte nur für den eigenen Benutzer
      f.writeAsStringSync(text);
    }
  }
  if (Platform.isAndroid) {
    await HomeWidget.saveWidgetData<String>(snapshotKey, text);
    await HomeWidget.updateWidget(qualifiedAndroidName: androidProvider);
  }
}
