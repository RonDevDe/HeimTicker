// Reiter "Analysen" (ab 0.3.0): Einzelwert (Indikatoren, Ampel, Risiko, Saisonalität)
// und Portfolio (Vergleichsindex, Aufteilung, Heatmap, Korrelation, Gold/Silber, Händleraufschlag).
// Alles wird lokal aus den geladenen Kursen berechnet; keine Anlageberatung.

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/analysis.dart';
import '../core/engine.dart';
import '../core/models.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import 'analysis_charts.dart';
import 'common.dart';
import 'widget_editor.dart';
import 'chart_period.dart';
import 'wiki_page.dart';
import 'fundamentals_card.dart';
import 'company_page.dart';
import 'compare_page.dart';
import 'links.dart';
import 'news_page.dart';

const _disclaimer = 'Mechanische Auswertung technischer Indikatoren aus Yahoo-Kursen – keine Anlageberatung.';

class AnalysisPage extends StatelessWidget {
  final String? instrumentId;
  final bool standalone;
  final TileConfig? preset;
  const AnalysisPage({super.key, this.instrumentId, this.standalone = false, this.preset});

  @override
  Widget build(BuildContext context) {
    final tabs = DefaultTabController(
      length: 4,
      child: Column(children: [
        // ab 0.10.0: Reiter „Firmen“ (Firmenbewertung, B112)
        const TabBar(tabs: [Tab(text: 'Einzelwert'), Tab(text: 'Vergleich'), Tab(text: 'Portfolio'), Tab(text: 'Firmen')]),
        Expanded(
          child: TabBarView(children: [
            SingleAnalysis(initialId: instrumentId),
            const ComparisonAnalysis(),
            const PortfolioAnalysis(),
            const CompanyListTab(),
          ]),
        ),
      ]),
    );
    if (!standalone) return tabs;
    return Scaffold(
      appBar: AppBar(title: Text('Analyse: ${appStore.instruments[instrumentId]?.name ?? ''}')),
      body: SingleAnalysis(initialId: instrumentId, preset: preset),
    );
  }
}

Widget _kpi(BuildContext context, String label, String value, {bool? up, String? hint}) {
  final theme = Theme.of(context);
  return SizedBox(
    width: 180,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          withWikiHelp(Text(label, style: theme.textTheme.labelSmall), label),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.titleMedium?.copyWith(color: up == null ? null : changeColor(context, up))),
          if (hint != null) Text(hint, style: theme.textTheme.bodySmall),
        ]),
      ),
    ),
  );
}

Widget _section(BuildContext context, String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        withWikiHelp(Text(title, style: Theme.of(context).textTheme.titleMedium), title),
        const SizedBox(height: 8),
        ...children,
      ]),
    );

String get _benchName => benchmarkLabels[appStore.benchmarkSymbol] ?? appStore.benchmarkSymbol;

// ====================================================================== Einzelwert

class SingleAnalysis extends StatefulWidget {
  final String? initialId;
  final TileConfig? preset;
  const SingleAnalysis({super.key, this.initialId, this.preset});
  @override
  State<SingleAnalysis> createState() => _SingleAnalysisState();
}

class _SingleAnalysisState extends State<SingleAnalysis> {

  String? _id;
  String _range = '1J';
  bool _sma50 = true, _sma200 = true, _bb = false, _candles = false;
  bool _loadingCandles = false;
  String? _candleError;

  @override
  void initState() {
    super.initState();
    _id = widget.initialId;
    final preset = widget.preset;
    if (preset != null) {
      if (widgetRangeLabels.containsKey(preset.range)) _range = preset.range;
      if (preset.indicators.isNotEmpty) {
        final layers = preset.indicators.split(',');
        _sma50 = layers.contains('SMA50');
        _sma200 = layers.contains('SMA200');
        _bb = layers.contains('BOLLINGER');
        _candles = layers.contains('KERZEN') && appStore.candles.containsKey(_id);
      }
    }
  }

  List<Instrument> get _candidates => appStore.instruments.values
      .where((i) => appStore.analysisSeries(i).length >= 30)
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));

  Future<void> _toggleCandles(Instrument inst, bool on) async {
    setState(() {
      _candles = on;
      _candleError = null;
    });
    if (!on || appStore.candles.containsKey(inst.id)) return;
    setState(() => _loadingCandles = true);
    try {
      await appStore.loadCandles(inst);
    } catch (e) {
      _candleError = 'Kerzen nicht geladen: $e';
      _candles = false;
    }
    if (mounted) setState(() => _loadingCandles = false);
  }

  Future<void> _addTile(Instrument inst) => openWidgetEditor(context, preset: TileConfig(
      id: appStore.newId(), type: 'SPEZIAL', instrumentId: inst.id, range: _range,
      module: _bb ? 'BOLLINGER' : 'SMA', size: 'L', cells: '4x3',
      indicators: ['KURS', if (_sma50) 'SMA50', if (_sma200) 'SMA200',
        if (_bb) 'BOLLINGER', if (_candles) 'KERZEN'].join(',')));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final cands = _candidates;
        if (widget.initialId != null && !cands.any((i) => i.id == _id)) {
          return const Center(child: Text('Für die Analyse sind mindestens 30 Kurse nötig. Bitte Historie nachladen.'));
        }
        if (cands.isEmpty) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Noch keine Kursreihen – bitte Positionen anlegen und Kurse aktualisieren.')));
        }
        final inst = appStore.instruments[_id] ?? cands.first;
        _id = inst.id;
        final theme = Theme.of(context);
        final now = today();
        final from = rangeStart(_range, now);
        final canCandles = inst.valuation == 'KURS' && inst.symbol.isNotEmpty;
        final loaded = _candles && canCandles ? appStore.candles[inst.id] : null;
        final candles = loaded != null && loaded.length >= 30 ? loaded : null;

        // Basisreihe: Kerzen (2 Jahre) oder die volle Tagesreihe (für die 200-Tage-Linie vor dem Zeitraum).
        final List<PricePoint> full = candles != null
            ? [for (final c in candles) PricePoint(c.date, c.close)]
            : appStore.analysisSeries(inst);
        final closes = full.map((p) => p.value).toList();
        final first = full.indexWhere((p) => !p.date.isBefore(from));
        final start = _range == '1T' ? max(0, full.length - 2) : (first < 0 ? full.length - 1 : first);
        List<T> cut<T>(List<T> v) => v.length > start ? v.sublist(start) : <T>[];
        final dates = cut(full.map((p) => p.date).toList());
        final s50 = sma(closes, 50), s200 = sma(closes, 200);
        final bb = bollinger(closes);
        final r = rsi(closes);
        final m = macd(closes);
        final sig = technicalSignal(closes);
        final view = cut(closes);
        final cross = lastCross(s50, s200);
        final yearAgo = DateTime.utc(now.year - 1, now.month, now.day);
        final vol = volatility(full.where((p) => !p.date.isBefore(yearAgo)).map((p) => p.value).toList());
        final dd = maxDrawdown(view);
        final change = view.length >= 2 && view.first != 0 ? view.last / view.first - 1 : null;
        double? betaV, corrV, benchChange;
        if (appStore.benchmark.isNotEmpty) {
          final wr = weeklyReturns([full, appStore.benchmark], yearAgo, now);
          if (wr[0].length >= 8) {
            betaV = beta(wr[0], wr[1]);
            corrV = correlation(wr[0], wr[1]);
          }
          final b0 = lastOnOrBefore(appStore.benchmark, dates.isEmpty ? from : dates.first);
          final b1 = appStore.benchmark.last;
          if (b0 != null && b0.value != 0) benchChange = b1.value / b0.value - 1;
        }
        final (season, seasonCounts) = seasonality(appStore.analysisSeries(inst)
            .where((p) => !p.date.isBefore(DateTime.utc(now.year - 10, now.month, 1)))
            .toList());
        final verdictUp = sig.verdict == 'KAUFEN' ? true : (sig.verdict == 'VERKAUFEN' ? false : null);
        final metalNote = inst.valuation == 'METALL' ? ' (Metallwert ohne Händleraufschlag)' : '';

        // Bestandsänderungen (ab 0.7.2 Käufe blau, ab 0.7.3 Verkäufe grün bei Gewinn, rot bei Verlust):
        // senkrechte Linie mit Punkt beim Preis je Stück. Kerzen stehen in der Handelswährung – dann den
        // EUR-Preis mit dem Verhältnis Kerze/EUR-Kurs am Buchungstag umrechnen.
        final eurSeries = appStore.analysisSeries(inst);
        final events = <ChartMarker>[];
        for (final t in appStore.tradesOf(inst)) {
          var v = appStore.tradeUnitPrice(inst, t);
          if (candles != null) {
            final eur = lastOnOrBefore(eurSeries, t.date)?.value;
            final cur = lastOnOrBefore(full, t.date)?.value;
            if (eur == null || cur == null || eur <= 0) continue;
            v = v * cur / eur;
          }
          events.add(ChartMarker(t.date, v, tradeColor(t.buy, t.gain)));
        }

        final lines = <OverlayLine>[
          if (candles == null) OverlayLine('Kurs$metalNote', view.cast<double?>(), theme.colorScheme.primary, width: 2),
          if (_sma50) OverlayLine('50 Tage', cut(s50), const Color(0xFFE08A00)),
          if (_sma200) OverlayLine('200 Tage', cut(s200), const Color(0xFF7A7A7A)),
          if (_bb) ...[
            OverlayLine('Bollinger oben', cut(bb.upper), const Color(0xFF7B5BB6), width: 1),
            OverlayLine('Bollinger Mitte', cut(bb.mid), const Color(0x997B5BB6), width: 1),
            OverlayLine('Bollinger unten', cut(bb.lower), const Color(0xFF7B5BB6), width: 1),
          ],
        ];

        return ListView(padding: pagePadding(context), children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            DropdownButton<String>(
              value: inst.id,
              items: [for (final i in cands) DropdownMenuItem(value: i.id, child: Text(i.name))],
              onChanged: (v) => setState(() {
                _id = v;
                _candles = false;
              }),
            ),
            ChartPeriod(value: _range, onChanged: (v) => setState(() => _range = v)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const WikiHelp(id: 'sma-cross'),
            FilterChip(label: const Text('50 Tage'), selected: _sma50, onSelected: (v) => setState(() => _sma50 = v)),
            FilterChip(label: const Text('200 Tage'), selected: _sma200, onSelected: (v) => setState(() => _sma200 = v)),
            FilterChip(label: const Text('Bollinger'), selected: _bb, onSelected: (v) => setState(() => _bb = v)),
            if (canCandles)
              FilterChip(
                avatar: _loadingCandles
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
                label: const Text('Kerzen'),
                selected: _candles,
                onSelected: (v) => _toggleCandles(inst, v),
              ),
          ]),
          if (_candleError != null) Text(_candleError!, style: TextStyle(color: theme.colorScheme.error)),
          if (candles != null && _range == '5J')
            Text('Kerzen gibt es für die letzten 2 Jahre.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          IndicatorChart(
            dates: dates,
            panel: ChartPanel(lines: lines, candles: candles == null ? null : cut(candles), events: events),
            height: 280,
          ),
          const SizedBox(height: 12),
          IndicatorChart(
            title: 'RSI (14) – unter 30 überverkauft, über 70 überkauft',
            dates: dates,
            panel: ChartPanel(
                lines: [OverlayLine('RSI', cut(r), theme.colorScheme.primary)], fixedMin: 0, fixedMax: 100, hlines: const [30, 70]),
            height: 90,
            showDates: false,
          ),
          const SizedBox(height: 12),
          IndicatorChart(
            title: 'MACD (12/26/9)',
            dates: dates,
            panel: ChartPanel(lines: [
              OverlayLine('MACD', cut(m.macd), theme.colorScheme.primary),
              OverlayLine('Signal', cut(m.signal), const Color(0xFFE08A00)),
            ], hist: cut(m.hist), hlines: const [0]),
            height: 110,
            showDates: false,
          ),
          _section(context, 'Indikator-Ampel', [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${verdictLabels[sig.verdict]} (Punkte ${sig.score >= 0 ? '+' : ''}${sig.score})',
                      style: theme.textTheme.headlineSmall?.copyWith(color: changeColor(context, verdictUp))),
                  const SizedBox(height: 6),
                  for (final e in sig.reasons)
                    Row(children: [
                      Icon(e.$2 > 0 ? Icons.arrow_upward : (e.$2 < 0 ? Icons.arrow_downward : Icons.remove),
                          size: 16, color: changeColor(context, e.$2 == 0 ? null : e.$2 > 0)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(e.$1)),
                    ]),
                  const SizedBox(height: 6),
                  Text('Regel: je Indikator −1/0/+1; ab +2 „Kaufen“, ab −2 „Verkaufen“. $_disclaimer',
                      style: theme.textTheme.bodySmall),
                ]),
              ),
            ),
          ]),
          _section(context, 'Kennzahlen', [
            Wrap(children: [
              _kpi(context, 'Kurs$metalNote', fmtEur(closes.isEmpty ? null : closes.last)),
              _kpi(context, 'Veränderung $_range', fmtPct(change), up: change == null ? null : change >= 0),
              if (benchChange != null)
                _kpi(context, '$_benchName $_range', fmtPct(benchChange), up: benchChange >= 0),
              _kpi(context, 'Abstand 200-Tage-Linie',
                  s200.last == null || s200.last == 0 ? '–' : fmtPct(closes.last / s200.last! - 1),
                  up: s200.last == null ? null : closes.last >= s200.last!),
              _kpi(
                context,
                'Letztes Kreuzen 50/200',
                cross == null ? '–' : (cross.golden ? 'Golden Cross' : 'Death Cross'),
                up: cross?.golden,
                hint: cross == null ? null : deDay(full[cross.index].date),
              ),
              _kpi(context, 'RSI (14)', r.last == null ? '–' : fmtNum(r.last!, digits: 0)),
              _kpi(context, 'Volatilität 1 Jahr', vol == null ? '–' : '${fmtNum(vol * 100, digits: 1)} % p. a.'),
              _kpi(context, 'Max. Rückgang $_range', fmtPct(dd.max), up: false,
                  hint: view.isEmpty ? null : 'heute ${fmtPct(dd.current)} unter Hoch'),
              if (betaV != null)
                _kpi(context, 'Beta zu $_benchName', fmtNum(betaV, digits: 2),
                    hint: 'Korrelation ${corrV == null ? '–' : fmtNum(corrV, digits: 2)} (Wochen, 1 Jahr)'),
            ]),
          ]),
          _section(context, 'Saisonalität (Ø-Monatsrendite, bis 10 Jahre)', [
            SeasonalityChart(values: season, counts: seasonCounts),
          ]),
          if (inst.kind == 'AKTIE')
            _section(context, 'Geschäftszahlen (US-Firmen, SEC)', [FundamentalsCard(inst: inst)]),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
                icon: const Icon(Icons.dashboard_customize_outlined),
                label: const Text('Als Kachel anlegen'),
                onPressed: () => _addTile(inst)),
            OutlinedButton.icon(
              icon: const Icon(Icons.newspaper),
              label: const Text('Nachrichten'),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => NewsPage(instrumentId: inst.id, standalone: true))),
            ),
            if (tradingViewEnabled)
              OutlinedButton.icon(
                  icon: const Icon(Icons.candlestick_chart),
                  label: const Text('Online-Chart'),
                  onPressed: () => openTradingView(context, inst)),
          ]),
        ]);
      },
    );
  }
}

// ====================================================================== Portfolio

class PortfolioAnalysis extends StatefulWidget {
  const PortfolioAnalysis({super.key});
  @override
  State<PortfolioAnalysis> createState() => _PortfolioAnalysisState();
}

class _PortfolioAnalysisState extends State<PortfolioAnalysis> {
  String _range = '5J';
  String _heat = '1T';

  double? _changeOver(Instrument inst, String period) {
    final s = appStore.analysisSeries(inst);
    if (s.length < 2) return null;
    final last = s.last;
    final ref = switch (period) {
      '1W' => lastOnOrBefore(s, last.date.subtract(const Duration(days: 7))),
      '1M' => lastOnOrBefore(s, DateTime.utc(last.date.year, last.date.month - 1, last.date.day)),
      _ => s[s.length - 2],
    };
    if (ref == null || ref.value == 0) return null;
    return last.value / ref.value - 1;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final now = today();
        final values = appStore.currentValues();
        final total = values.values.fold<double>(0, (a, v) => a + max(0, v));
        if (values.isEmpty || total <= 0) {
          return const Center(child: Text('Kein Bestand – Analysen erscheinen, sobald Positionen gebucht sind.'));
        }
        final hist = appStore.portfolioSeries(_range);
        final twr = twrIndex(hist);
        final bench = twr.isEmpty ? <PricePoint>[] : normalize(appStore.benchmark, twr.first.date);
        final ppy = chartPointsPerYear(_range, appStore.settings.pointsPerYear);
        final pVol = volatility(twr.map((p) => p.value).toList(), periodsPerYear: ppy);
        final pDd = maxDrawdown(twr.map((p) => p.value).toList());
        final bVol = volatility(
            valuesOn(appStore.benchmark, twr.map((p) => p.date).toList()).whereType<double>().toList(),
            periodsPerYear: ppy);
        double? pBeta;
        final twr1 = twrIndex(appStore.portfolioSeries('1J'));
        if (twr1.length > 8 && appStore.benchmark.isNotEmpty) {
          final bv = valuesOn(appStore.benchmark, twr1.map((p) => p.date).toList());
          final pr = <double>[], br = <double>[];
          for (var i = 1; i < twr1.length; i++) {
            if (bv[i] == null || bv[i - 1] == null || bv[i - 1] == 0) continue;
            pr.add(twr1[i].value / twr1[i - 1].value - 1);
            br.add(bv[i]! / bv[i - 1]! - 1);
          }
          pBeta = beta(pr, br);
        }
        final pTot = twr.length >= 2 ? twr.last.value / 100 - 1 : null;
        final bTot = bench.length >= 2 ? bench.last.value / 100 - 1 : null;

        // Größte Positionen für Heatmap und Korrelation.
        final held = values.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
        final heat = [
          for (final e in held)
            HeatCell(appStore.instruments[e.key]!.name, e.value / total, _changeOver(appStore.instruments[e.key]!, _heat)),
        ];
        final top = held.take(10).map((e) => appStore.instruments[e.key]!).toList();
        final yearAgo = DateTime.utc(now.year - 1, now.month, now.day);
        final corr = correlationMatrix([for (final i in top) appStore.analysisSeries(i)], yearAgo, now);

        final gold = appStore.spot['GOLD'] ?? const <PricePoint>[];
        final silver = appStore.spot['SILBER'] ?? const <PricePoint>[];
        final tenAgo = DateTime.utc(now.year - 10, now.month, now.day);
        final ratio = sampleList(ratioSeries(gold.where((p) => !p.date.isBefore(tenAgo)).toList(), silver), 300);

        final premiumLines = <ChartLine>[];
        final premiumRows = <Widget>[];
        var colorIdx = 0;
        for (final metal in metalLabels.keys) {
          final sp = appStore.spot[metal];
          if (sp == null || sp.isEmpty) continue;
          final pts = dealerPremiums(appStore.dealerQuotes, metal, sp);
          if (pts.isEmpty) continue;
          final sell = [for (final p in pts) if (p.sellFactor != null) PricePoint(p.date, (p.sellFactor! - 1) * 100)];
          final buy = [for (final p in pts) if (p.buyFactor != null) PricePoint(p.date, (p.buyFactor! - 1) * 100)];
          if (sell.isNotEmpty) {
            premiumLines.add(ChartLine('${metalLabels[metal]} Verkauf (Aufschlag %)', slicePalette[colorIdx++ % 8], sell));
          }
          if (buy.isNotEmpty) {
            premiumLines.add(ChartLine('${metalLabels[metal]} Ankauf (Abschlag %)', slicePalette[colorIdx++ % 8], buy));
          }
          double? avg(List<PricePoint> l) => l.isEmpty ? null : l.fold<double>(0, (a, p) => a + p.value) / l.length;
          premiumRows.add(Text(
              '${metalLabels[metal]}: Ø Verkauf ${avg(sell) == null ? '–' : '${fmtNum(avg(sell)!, digits: 1)} %'} · '
              'Ø Ankauf ${avg(buy) == null ? '–' : '${fmtNum(avg(buy)!, digits: 1)} %'} '
              'gegenüber dem Metallwert (${pts.length} Händlerkurse)',
              style: theme.textTheme.bodySmall));
        }

        return ListView(padding: pagePadding(context), children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: '1J', label: Text('1 J')),
              ButtonSegment(value: '5J', label: Text('5 J')),
              ButtonSegment(value: '10J', label: Text('10 J')),
              ButtonSegment(value: 'MAX', label: Text('Max')),
            ],
            selected: {_range},
            onSelectionChanged: (s) => setState(() => _range = s.first),
          ),
          _section(context, 'Portfolio gegen $_benchName (zeitgewichtet, Start = 100)', [
            DateLineChart(lines: [
              ChartLine('Portfolio (ohne Ein-/Auszahlungseffekt)', theme.colorScheme.primary, twr),
              if (bench.isNotEmpty) ChartLine(_benchName, const Color(0xFFE08A00), bench),
            ], height: 240),
            if (appStore.benchmark.isEmpty)
              Text('Vergleichsindex noch nicht geladen – Kurse aktualisieren.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(children: [
              _kpi(context, 'Portfolio $_range', fmtPct(pTot), up: pTot == null ? null : pTot >= 0,
                  hint: 'p. a. ${fmtPct(annualized(twr))}'),
              _kpi(context, _benchName, fmtPct(bTot), up: bTot == null ? null : bTot >= 0,
                  hint: 'p. a. ${fmtPct(annualized(bench))}'),
              _kpi(context, 'Volatilität Portfolio', pVol == null ? '–' : '${fmtNum(pVol * 100, digits: 1)} % p. a.',
                  hint: 'Index ${bVol == null ? '–' : '${fmtNum(bVol * 100, digits: 1)} %'}'),
              _kpi(context, 'Max. Rückgang $_range', fmtPct(pDd.max), up: false),
              if (pBeta != null) _kpi(context, 'Beta zu $_benchName', fmtNum(pBeta, digits: 2), hint: '1 Jahr, Wochenwerte'),
            ]),
            Text('Zeitgewichtet: Käufe, Verkäufe und Erträge verschieben die Linie nicht – '
                'sie zeigt nur die Wertentwicklung der gehaltenen Positionen. '
                'Dichte der Punkte wie unter „Entwicklung“ ($ppy je Jahr).',
                style: theme.textTheme.bodySmall),
          ]),
          _section(context, 'Aufteilung', [
            Wrap(spacing: 8, runSpacing: 8, children: [
              AllocationPie(title: 'Anlageklasse', slices: allocation(values, appStore.instruments, groupByAssetClass)),
              AllocationPie(title: 'Art', slices: allocation(values, appStore.instruments, groupByKind)),
              AllocationPie(title: 'Handelswährung', slices: allocation(values, appStore.instruments, groupByCurrency)),
            ]),
          ]),
          _section(context, 'Heatmap (Breite = Anteil, Farbe = Veränderung)', [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: '1T', label: Text('Vortag')),
                ButtonSegment(value: '1W', label: Text('1 Woche')),
                ButtonSegment(value: '1M', label: Text('1 Monat')),
              ],
              selected: {_heat},
              onSelectionChanged: (s) => setState(() => _heat = s.first),
            ),
            const SizedBox(height: 8),
            Heatmap(cells: heat, cap: _heat == '1T' ? 0.03 : (_heat == '1W' ? 0.06 : 0.12)),
          ]),
          if (top.length >= 2)
            _section(context, 'Korrelation der größten Positionen (Wochenrenditen, 1 Jahr)', [
              CorrelationTable(labels: [for (final i in top) i.name], m: corr),
              Text('Nahe +1: laufen gleich; nahe 0: unabhängig; negativ: gegenläufig – streut das Risiko.',
                  style: theme.textTheme.bodySmall),
            ]),
          if (ratio.length >= 2)
            _section(context, 'Gold/Silber-Verhältnis (10 Jahre)', [
              DateLineChart(lines: [ChartLine('Gramm Silber je Gramm Gold', const Color(0xFF9A7B1F), ratio)], height: 200),
              Text('Aktuell ${fmtNum(ratio.last.value, digits: 1)} – hohe Werte: Silber im Verhältnis günstig.',
                  style: theme.textTheme.bodySmall),
            ]),
          if (premiumLines.isNotEmpty)
            _section(context, 'Händleraufschlag gegenüber dem Metallwert', [
              DateLineChart(lines: premiumLines, height: 200),
              ...premiumRows,
            ]),
          const SizedBox(height: 12),
          Text(_disclaimer, style: theme.textTheme.bodySmall),
        ]);
      },
    );
  }
}
