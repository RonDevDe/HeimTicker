// Firmenbewertung (ab 0.10.0): Reiter „Firmen“ unter Analysen und die Firmenseite mit den Reitern
// Übersicht, Chart, Bestand, Simulation (ab 0.12.0, Zeichenfläche 17), Kennzahlen, Berichte, Nachrichten und Bewertung
// (Entwurf: Mockup-Zeichenfläche 15).
// Geladen wird nur auf Knopfdruck (B114). Keine Anlageberatung.

import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/analysis.dart';
import '../core/company.dart';
import '../core/engine.dart';
import '../core/fundamentals.dart' show fmtBig;
import '../core/models.dart';
import '../core/simulation.dart';
import '../core/statements.dart';
import '../core/store.dart';
import '../core/snapshot.dart' show widgetRangeLabels, rangeStart;
import 'chart_period.dart';
import 'analysis_charts.dart';
import 'common.dart';
import 'widget_editor.dart';
import 'company_figures.dart';
import 'company_holding.dart';
import 'files.dart';
import 'links.dart';
import 'wiki_page.dart';

const _disclaimer = 'Zusammenfassung veröffentlichter Geschäftszahlen und Kurse – keine Anlageberatung.';

Color levelColor(BuildContext context, String l) => switch (l) {
      'G' => Colors.green.shade600,
      'Y' => Colors.amber.shade600,
      'R' => Colors.red.shade400,
      _ => Theme.of(context).colorScheme.outlineVariant,
    };

Widget _dot(BuildContext context, String level, {double size = 11}) => Container(
      width: size,
      height: size,
      margin: const EdgeInsets.only(right: 4),
      decoration: BoxDecoration(color: levelColor(context, level), shape: BoxShape.circle),
    );

/// Kleine Quellen-Marke (SEC, ESEF, Kurs, eigene Eingabe …).
Widget sourceTag(BuildContext context, String text) {
  final c = switch (text) {
    'SEC' => Colors.lightBlue.shade400,
    'ESEF' => Colors.deepPurple.shade300,
    'Kurs' => Colors.green.shade500,
    'manuell' || 'MANUELL' || 'eigen' => Colors.orange.shade400,
    'berechnet' => Colors.teal.shade300,
    _ => Theme.of(context).colorScheme.outline,
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(border: Border.all(color: c), borderRadius: BorderRadius.circular(9)),
    child: Text(text == 'MANUELL' ? 'manuell' : text, style: TextStyle(fontSize: 11, color: c)),
  );
}

String _x(double? v, {int d = 1}) => v == null || !v.isFinite ? '–' : fmtNum(v, digits: d);
String _p(double? v) => v == null || !v.isFinite ? '–' : '${fmtNum(v * 100, digits: v.abs() < 0.1 ? 1 : 0)} %';
String _big(double? v, String cur) => fmtBig(v, unit: cur);

/// Kennzahlen und Ampel einer Firma (für Liste und Firmenseite).
class CompanyView {
  final Instrument inst;
  final CompanyFacts? facts;
  final CompanyMetrics? metrics;
  final List<RatingItem> rating;
  final double? peMean5;
  final List<PricePoint> pe5;
  const CompanyView(this.inst, this.facts, this.metrics, this.rating, this.peMean5, this.pe5);
}

Future<CompanyView> buildCompanyView(Instrument inst) async {
  final f = appStore.companyDataOf(inst);
  final closes = appStore.analysisSeries(inst).map((p) => p.value).toList();
  if (f == null) {
    return CompanyView(inst, null, null, companyRating(const CompanyMetrics(), closes: closes), null, const []);
  }
  List<PricePoint> prices = const [];
  try {
    prices = await appStore.companyPriceSeries(inst, f.currency);
  } catch (_) {}
  final price = prices.isEmpty ? null : prices.last.value;
  final m = companyMetrics(f, price);
  final now = today();
  final from = DateTime.utc(now.year - 5, now.month, now.day);
  final pe5 = peHistory(f, prices.where((p) => !p.date.isBefore(from)).toList());
  final mean = meanOf(pe5.map((p) => p.value).where((v) => v > 0 && v < 1000));
  return CompanyView(inst, f, m, companyRating(m, peMean5: mean, closes: closes), mean, pe5);
}

// ====================================================================== Reiter „Firmen“

class CompanyListTab extends StatefulWidget {
  const CompanyListTab({super.key});
  @override
  State<CompanyListTab> createState() => _CompanyListTabState();
}

class _CompanyListTabState extends State<CompanyListTab> {
  String _list = ''; // '' = alle, FAV = Favoriten, sonst Listen-ID
  String _region = ''; // '', SEC, ESEF, MANUELL
  bool _newReports = false;
  bool _loadingAll = false;
  final Map<String, CompanyView> _views = {};
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _refreshViews();
    appStore.addListener(_onStore);
  }

  @override
  void dispose() {
    appStore.removeListener(_onStore);
    super.dispose();
  }

  void _onStore() => _refreshViews();

  Future<void> _refreshViews() async {
    final gen = ++_gen;
    final out = <String, CompanyView>{};
    for (final i in appStore.companyInstruments) {
      out[i.id] = await buildCompanyView(i);
    }
    if (!mounted || gen != _gen) return;
    setState(() {
      _views
        ..clear()
        ..addAll(out);
    });
  }

  bool _hasNewReport(Instrument i) {
    final fs = appStore.companyFilings[i.id] ?? const <Filing>[];
    final cut = DateTime.now().subtract(const Duration(days: 30));
    return fs.any((f) => (f.annual || f.quarterly) && f.filed.isAfter(cut));
  }

  List<Instrument> _filtered() => appStore.companyInstruments.where((i) {
        if (_list == 'FAV' && !i.favorite) return false;
        if (_list.isNotEmpty && _list != 'FAV' && !(appStore.groupById(_list)?.instrumentIds.contains(i.id) ?? false)) {
          return false;
        }
        if (_region.isNotEmpty && appStore.companySource(i) != _region) return false;
        if (_newReports && !_hasNewReport(i)) return false;
        return true;
      }).toList();

  Future<void> _loadAll(List<Instrument> list) async {
    setState(() => _loadingAll = true);
    for (final i in list) {
      await appStore.loadCompany(i);
      if (!mounted) return;
    }
    if (mounted) setState(() => _loadingAll = false);
  }

  Future<void> _years() async {
    final v = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Geschäftsjahre laden'),
        children: [
          for (final y in [5, 10, 15, 20, 0])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, y),
              child: Text('${y == 0 ? 'alle verfügbaren (SEC ab ca. 2009)' : '$y Jahre'}'
                  '${y == appStore.settings.companyYears ? '  ✓' : ''}'),
            ),
        ],
      ),
    );
    if (v == null) return;
    appStore.settings.companyYears = v;
    await appStore.commit();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final all = appStore.companyInstruments;
        final lists = appStore.compareGroups.where((g) => g.instrumentIds.any((id) => all.any((i) => i.id == id))).toList();
        final rows = _filtered();
        return ListView(padding: pagePadding(context, all: 12), children: [
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ChoiceChip(label: Text('alle (${all.length})'), selected: _list.isEmpty, onSelected: (_) => setState(() => _list = '')),
            ChoiceChip(label: const Text('Favoriten'), selected: _list == 'FAV', onSelected: (_) => setState(() => _list = 'FAV')),
            for (final g in lists)
              ChoiceChip(label: Text(g.name), selected: _list == g.id, onSelected: (_) => setState(() => _list = g.id)),
            const SizedBox(width: 8),
            for (final (k, l) in [('SEC', 'US (SEC)'), ('ESEF', 'Europa (ESEF)'), ('MANUELL', 'nur eigene')])
              FilterChip(
                  label: Text(l), selected: _region == k, onSelected: (on) => setState(() => _region = on ? k : '')),
            FilterChip(label: const Text('neue Berichte'), selected: _newReports, onSelected: (on) => setState(() => _newReports = on)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.download),
              label: Text(_loadingAll ? 'Lädt …' : 'Alle angezeigten laden'),
              onPressed: _loadingAll || rows.isEmpty ? null : () => _loadAll(rows),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_month),
              label: Text(appStore.settings.companyYears == 0 ? 'alle Jahre' : '${appStore.settings.companyYears} Jahre'),
              onPressed: _years,
            ),
            IconButton(
              tooltip: 'Erklärung',
              icon: const Icon(Icons.help_outline),
              onPressed: () => openWiki(context, 'firmenbewertung'),
            ),
          ]),
          const SizedBox(height: 10),
          if (all.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                    'Noch keine Firmen. Unter „Listen“ bei einer Aktie das Firmen-Symbol einschalten oder für eine '
                    'ganze Liste „Firmenbewertung für alle Aktien“ wählen. Nur Aktien sind möglich (keine ETF, Fonds '
                    'oder Edelmetalle).',
                    style: theme.textTheme.bodyMedium),
              ),
            ),
          for (final i in rows) _row(context, i, _views[i.id]),
          const SizedBox(height: 12),
          Text('Ampel: Wachstum · Profitabilität · Bewertung · Bilanz · Dividende · Trend. $_disclaimer',
              style: theme.textTheme.bodySmall),
        ]);
      },
    );
  }

  Widget _row(BuildContext context, Instrument i, CompanyView? v) {
    final theme = Theme.of(context);
    final f = v?.facts;
    final m = v?.metrics;
    final src = appStore.companySource(i);
    final busy = appStore.companyBusy.contains(i.id);
    final err = appStore.companyErrors[i.id];
    final lists = [
      for (final g in appStore.compareGroups)
        if (g.instrumentIds.contains(i.id)) g.name,
      if (i.favorite) 'Favorit',
    ];
    final fs = appStore.companyFilings[i.id] ?? const <Filing>[];
    final lastReport = fs.where((x) => x.annual || x.quarterly).isEmpty ? null : fs.firstWhere((x) => x.annual || x.quarterly);
    final stats = [
      'Umsatz 1J ${fmtPct(m?.revYoy)}',
      'Nettomarge ${_p(m?.netMargin)}',
      'KGV ${_x(m?.pe)}',
      if (lastReport != null) '${lastReport.form} ${deDay(lastReport.filed)}',
    ];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CompanyPage(instrumentId: i.id))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(i.name, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 6),
                  sourceTag(context, f?.source ?? src),
                ]),
                if (lists.isNotEmpty) Text(lists.join(' · '), style: theme.textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(f == null ? 'noch nicht geladen' : stats.join(' · '), style: theme.textTheme.bodySmall),
                if (err != null)
                  Text(err.split('\n').first,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
                const SizedBox(height: 4),
                Row(children: [for (final r in v?.rating ?? const <RatingItem>[]) Tooltip(message: '${r.label}: ${r.text}', child: _dot(context, r.level))]),
              ]),
            ),
            busy
                ? const Padding(
                    padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(
                    tooltip: 'Zahlen, Berichte und Profil laden',
                    icon: const Icon(Icons.download),
                    onPressed: () => appStore.loadCompany(i),
                  ),
          ]),
        ),
      ),
    );
  }
}

// ====================================================================== Firmenseite

class CompanyPage extends StatefulWidget {
  final String instrumentId;
  final String initialModule;
  final String scenarioId;
  final String initialRange;
  const CompanyPage({super.key, required this.instrumentId, this.initialModule = 'UEBERSICHT',
      this.scenarioId = '', this.initialRange = '1J'});
  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage> {
  static const _modules = ['UEBERSICHT', 'CHART', 'BESTAND', 'SIMULATION',
    'KENNZAHLEN', 'BERICHTE', 'NACHRICHTEN', 'BEWERTUNG'];
  final _chartKey = GlobalKey<_CompanyChartTabState>();
  late String _scenarioId = widget.scenarioId;
  CompanyView? _view;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    appStore.addListener(_refresh);
  }

  @override
  void dispose() {
    appStore.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final inst = appStore.instruments[widget.instrumentId];
    if (inst == null) return;
    final gen = ++_gen;
    final v = await buildCompanyView(inst);
    if (mounted && gen == _gen) setState(() => _view = v);
  }

  @override
  Widget build(BuildContext context) {
    final inst = appStore.instruments[widget.instrumentId];
    if (inst == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Wert gelöscht.')));
    final busy = appStore.companyBusy.contains(inst.id);
    final theme = Theme.of(context);
    final f = _view?.facts;
    final prof = appStore.companyProfiles[inst.id];
    final s = appStore.analysisSeries(inst);
    final last = s.isEmpty ? null : s.last;
    final prev = s.length < 2 ? null : s[s.length - 2];
    final ch = last == null || prev == null || prev.value == 0 ? null : last.value / prev.value - 1;
    return DefaultTabController(
      length: _modules.length,
      initialIndex: max(0, _modules.indexOf(widget.initialModule)),
      child: Scaffold(
        appBar: AppBar(
          title: Text(inst.name, overflow: TextOverflow.ellipsis),
          actions: [
            Builder(builder: (ctx) => IconButton(
              tooltip: 'Als Widget übernehmen',
              icon: const Icon(Icons.widgets_outlined),
              onPressed: () {
                final module = _modules[DefaultTabController.of(ctx).index];
                final chart = _chartKey.currentState;
                final range = chart?._range ?? widget.initialRange;
                openWidgetEditor(ctx, preset: TileConfig(
                  id: appStore.newId(), type: 'FIRMA', instrumentId: inst.id, module: module,
                  scenarioId: module == 'SIMULATION' ? _scenarioId : '',
                  range: range,
                  indicators: module == 'CHART' ? chart?._layers.join(',') ?? '' : '',
                  size: 'L', cells: '4x3',
                ));
              },
            )),
            if (busy)
              const Padding(
                  padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
            else
              IconButton(
                tooltip: 'Zahlen, Berichte und Profil laden',
                icon: const Icon(Icons.download),
                onPressed: () => appStore.loadCompany(inst),
              ),
          ],
          bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: 'Übersicht'),
            Tab(text: 'Chart'),
            Tab(text: 'Bestand'), // ab 0.12.0
            Tab(text: 'Simulation'), // ab 0.12.0
            Tab(text: 'Kennzahlen'),
            Tab(text: 'Berichte'),
            Tab(text: 'Nachrichten'),
            Tab(text: 'Bewertung'),
          ]),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(
                  [
                    if (inst.symbol.isNotEmpty) inst.symbol,
                    if (prof != null && prof.exchanges.isNotEmpty) prof.exchanges.first,
                    if (prof != null && prof.sicDescription.isNotEmpty) '${prof.sicDescription} (SIC ${prof.sic})',
                    if (f != null) 'Geschäftsjahr endet im ${_monthName(f.fyEndMonth)}',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall),
              sourceTag(context, f?.source ?? appStore.companySource(inst)),
              if (last != null)
                Text('${fmtEur(last.value)}  ${fmtPct(ch)}',
                    style: theme.textTheme.titleSmall?.copyWith(color: changeColor(context, ch == null ? null : ch >= 0))),
            ]),
          ),
          if (appStore.companyErrors[inst.id] != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(appStore.companyErrors[inst.id]!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
            ),
          Expanded(
            child: TabBarView(children: [
              _OverviewTab(inst: inst, view: _view),
              CompanyChartTab(key: _chartKey, inst: inst, initialRange: widget.initialRange),
              CompanyHoldingTab(inst: inst),
              CompanySimulationTab(inst: inst, initialScenario: widget.scenarioId,
                  onScenario: (id) => _scenarioId = id ?? ''),
              _FiguresTab(inst: inst, view: _view),
              _ReportsTab(inst: inst),
              _NewsTab(inst: inst),
              _RatingTab(inst: inst, view: _view),
            ]),
          ),
        ]),
      ),
    );
  }
}

String _monthName(int m) =>
    const ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'][
        (m - 1).clamp(0, 11)];

// ---------------------------------------------------------------- Übersicht

class _OverviewTab extends StatelessWidget {
  final Instrument inst;
  final CompanyView? view;
  const _OverviewTab({required this.inst, required this.view});

  Widget _kpi(BuildContext context, String label, String value, List<String> src, [String sub = '']) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest.withAlpha(110), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: withWikiHelp(Text(label, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant), maxLines: 2), label)),
          for (final s in src) Padding(padding: const EdgeInsets.only(left: 3), child: sourceTag(context, s)),
        ]),
        Text(value, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        if (sub.isNotEmpty) Text(sub, style: t.bodySmall),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = view?.facts;
    final m = view?.metrics;
    final man = appStore.companyManual[inst.id];
    final wiki = appStore.companyWiki[inst.id];
    if (f == null) {
      return ListView(padding: pagePadding(context, all: 12), children: [
        Text('Noch keine Geschäftszahlen geladen – oben rechts „Laden“ tippen.', style: theme.textTheme.bodyLarge),
        const SizedBox(height: 8),
        Text(
            appStore.companySource(inst) == 'MANUELL'
                ? 'Für diese Firma gibt es keine offene Quelle. Eigene Werte unter „Kennzahlen“ eintragen.'
                : 'US-Firmen kommen von der SEC (Kontakt-E-Mail unter Einstellungen › Analysen nötig), EU-Firmen aus '
                    'ESEF-Jahresberichten (filings.xbrl.org).',
            style: theme.textTheme.bodySmall),
        if (wiki != null || (man?.profileText.isNotEmpty ?? false)) ...[const SizedBox(height: 12), _profile(context, wiki, man)],
      ]);
    }
    final src = f.source == 'SEC' ? 'SEC' : (f.source == 'ESEF' ? 'ESEF' : 'manuell');
    final cur = f.currency;
    final nextYear = DateTime.now().year + 1;
    final est = man?.peEstimates ?? const <int, double>{};
    final estKeys = est.keys.where((y) => y >= DateTime.now().year).toList()..sort();
    return ListView(padding: pagePadding(context, all: 12), children: [
      KpiGrid(columns: 6, [
        _kpi(context, 'Marktkapitalisierung', _big(m?.marketCap, cur), ['Kurs', src], 'Kurs × Aktien im Umlauf'),
        _kpi(context, 'KGV', _x(m?.pe), ['Kurs', src],
            'EPS TTM ${_x(m?.epsTtm, d: 2)}${view?.peMean5 == null ? '' : ' · 5-J-Mittel ${_x(view!.peMean5)}'}'),
        _kpi(context, 'KGV-Schätzungen', estKeys.isEmpty ? '–' : estKeys.take(2).map((y) => _x(est[y])).join(' · '), ['manuell'],
            estKeys.isEmpty ? 'unter „Kennzahlen“ eintragen (z. B. $nextYear)' : estKeys.take(2).map((y) => 'FY$y').join(' · ')),
        _kpi(context, 'KUV · KBV', '${_x(m?.ps)} · ${_x(m?.pb)}', ['Kurs', src]),
        _kpi(context, 'FCF-Rendite', _p(m?.fcfYield), ['Kurs', src], 'FCF TTM ${_big(m?.fcfTtm, cur)}'),
        _kpi(context, 'Dividende · Rendite', '${_x(m?.dpsTtm, d: 2)} · ${_p(m?.divYield)}', [src],
            'Ausschüttungsquote ${_p(m?.payout)}'),
        _kpi(context, 'Eigenkapitalrendite (ROE)', _p(m?.roe), [src], 'TTM'),
        _kpi(context, 'Op. Marge · Nettomarge', '${_p(m?.opMargin)} · ${_p(m?.netMargin)}', [src], 'TTM'),
        _kpi(context, 'Umsatzwachstum p. a.', '${_p(m?.revCagr5)} (5 J)', [src], '3 J ${_p(m?.revCagr3)} · 1 J ${_p(m?.revYoy)}'),
        _kpi(context, 'EV/EBIT', _x(m?.evEbit), ['Kurs', src], 'EV ${_big(m?.ev, cur)}'),
        _kpi(context, 'Aktien im Umlauf', _big(m?.sharesOut, 'Stk.'), [src], '1 Jahr ${fmtPct(m?.sharesChange1y)}'),
        _kpi(context, 'Eigenkapitalquote', _p(m?.equityRatio), [src],
            m?.netCash == null ? '' : '${m!.netCash! >= 0 ? 'Nettoliquidität' : 'Nettoverschuldung'} ${_big(m!.netCash!.abs(), cur)}'),
      ]),
      const SizedBox(height: 12),
      _profile(context, wiki, man),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Datenbasis', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
                [
                  '${f.source == 'SEC' ? 'SEC companyfacts' : f.source == 'ESEF' ? 'ESEF-Jahresberichte (filings.xbrl.org)' : 'eigene Werte'}'
                      ' · geladen ${appStore.companyLoadedAt[inst.id] == null ? '–' : deDay(appStore.companyLoadedAt[inst.id]!)}',
                  if (f.lastYear != null) 'letztes Geschäftsjahr ${f.lastYear!.label} (bis ${deDay(f.lastYear!.end)})',
                  if (f.lastQuarter != null) 'letztes Quartal ${f.lastQuarter!.label} (bis ${deDay(f.lastQuarter!.end)})',
                  'TTM = letzte 4 Quartale, sonst letztes Geschäftsjahr',
                  'Beträge in $cur; Kurs von Yahoo, mit EZB-Kurs in $cur umgerechnet',
                  if (f.source == 'ESEF') 'ESEF enthält nur Jahreswerte ab Geschäftsjahr 2020',
                  ...f.notes,
                ].join('\n'),
                style: theme.textTheme.bodySmall),
          ]),
        ),
      ),
      Text(_disclaimer, style: theme.textTheme.bodySmall),
    ]);
  }

  Widget _profile(BuildContext context, WikiProfile? wiki, CompanyManual? man) {
    final theme = Theme.of(context);
    final own = man?.profileText ?? '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Profil', style: theme.textTheme.titleSmall),
            const Spacer(),
            TextButton.icon(
              icon: const Icon(Icons.edit, size: 16),
              label: const Text('Eigener Text / Artikel'),
              onPressed: () => _editProfile(context),
            ),
          ]),
          if (own.isNotEmpty) Text(own, style: theme.textTheme.bodyMedium),
          if (wiki != null) ...[
            if (own.isNotEmpty) const SizedBox(height: 8),
            Text(wiki.extract, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Quelle: Wikipedia, Artikel „${wiki.title}“ – Lizenz CC BY-SA 4.0 · ', style: theme.textTheme.bodySmall),
              InkWell(
                onTap: () => openUrl(context, wiki.url),
                child: Text('Artikel öffnen', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
              ),
            ]),
          ],
          if (wiki == null && own.isEmpty)
            Text('Noch kein Profil – „Laden“ holt die Einleitung des Wikipedia-Artikels.', style: theme.textTheme.bodySmall),
        ]),
      ),
    );
  }

  Future<void> _editProfile(BuildContext context) async {
    final man = appStore.companyManualFor(inst.id);
    final text = TextEditingController(text: man.profileText);
    final title = TextEditingController(text: man.wikiTitle);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Profil'),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: text, maxLines: 5, decoration: const InputDecoration(labelText: 'Eigener Text (optional)')),
            const SizedBox(height: 8),
            TextField(
                controller: title,
                decoration: const InputDecoration(
                    labelText: 'Wikipedia-Artikel (Titel, leer = automatisch suchen)', hintText: 'z. B. Nvidia')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true) return;
    final changedTitle = man.wikiTitle != title.text.trim();
    man.profileText = text.text.trim();
    man.wikiTitle = title.text.trim();
    await appStore.commit();
    if (changedTitle && context.mounted) toast(context, 'Neuer Artikel wird beim nächsten „Laden“ geholt.');
  }
}

// ---------------------------------------------------------------- Chart

class CompanyChartTab extends StatefulWidget {
  final Instrument inst;
  final String initialRange;
  const CompanyChartTab({super.key, required this.inst, this.initialRange = '1J'});
  @override
  State<CompanyChartTab> createState() => _CompanyChartTabState();
}

class _CompanyChartTabState extends State<CompanyChartTab> {

  // ab 0.12.0 (B130): Zukunftsbereich; -1 = bis Ende der letzten Marke
  static const futures = {'aus': 0, '3M': 3, '6M': 6, '1J': 12, '2J': 24, 'bis letzte Marke': -1};
  late String _range = widgetRangeLabels.containsKey(widget.initialRange) ? widget.initialRange : '1J';
  String _frame = 'TAG'; // TAG, 4H
  final Set<String> _layers = {'SMA200', 'RSI', 'FIB', 'ATH', 'MARKS', 'AVG', 'BE'};
  bool _loading4h = false;
  String? _error;

  // ab 0.12.0 (B131): Bearbeiten direkt im Chart
  final _geom = ChartGeom();
  bool _edit = false;
  String? _selId; // ausgewählte Marke
  ChartMark? _draft; // Kopie während des Ziehens
  String? _handle; // A, B, TL, TR, BL, BR, C
  int _startI = 0;
  double _startV = 0;
  ChartMark? _startMark;
  int _extraDays = 0; // beim Ziehen über den rechten Rand hinzugekommene Handelstage
  List<DateTime> _dates = const [];

  Future<void> _set4h(bool on) async {
    if (!on) {
      setState(() => _frame = 'TAG');
      return;
    }
    setState(() {
      _loading4h = true;
      _error = null;
      _edit = false;
    });
    try {
      final c = await appStore.load4hCandles(widget.inst);
      if (c.length < 30) throw Exception('zu wenige Stundenkurse');
      if (mounted) setState(() => _frame = '4H');
    } catch (e) {
      if (mounted) setState(() => _error = '4-Stunden-Kerzen nicht geladen: $e');
    }
    if (mounted) setState(() => _loading4h = false);
  }

  Future<void> _addMark(DateTime d, double v) async {
    final m = await showDialog<ChartMark>(
        context: context, builder: (_) => ChartMarkDialog(instrumentId: widget.inst.id, date: d, value: v));
    if (m == null) return;
    appStore.chartMarks.add(m);
    await appStore.commit();
  }

  Color _c(String hex) {
    final v = int.tryParse(hex.replaceAll('#', ''), radix: 16);
    return v == null ? Colors.orange : Color(0xFF000000 | v);
  }

  int _idx(List<DateTime> dates, DateTime d) {
    if (dates.isEmpty) return 0;
    final i = dates.indexWhere((x) => !x.isBefore(d));
    return i < 0 ? dates.length - 1 : i;
  }

  ChartMark _copy(ChartMark m) => ChartMark.fromJson(m.toJson());

  ChartMark? get _selected {
    if (_selId == null) return null;
    if (_draft != null && _draft!.id == _selId) return _draft;
    for (final m in appStore.chartMarks) {
      if (m.id == _selId) return m;
    }
    return null;
  }

  // ---------------------------------------------------------------- Einfügen (B131)
  Future<void> _insert(String kind) async {
    final full = appStore.analysisSeries(widget.inst);
    if (full.isEmpty) return;
    final last = full.last;
    final p = last.value;
    final prefs = appStore.prefsOf(widget.inst.id);
    final future = prefs.futureMonths != 0;
    final dates = _dates.isEmpty ? [for (final x in full) x.date] : _dates;
    DateTime at(double f) => dates[((dates.length - 1) * f).round().clamp(0, dates.length - 1)];
    final today = last.date;
    final ahead = DateTime.utc(today.year, today.month + 3, today.day);
    final m = ChartMark(
      id: appStore.newId(),
      instrumentId: widget.inst.id,
      kind: kind,
      d1: switch (kind) {
        'ZONE' => future ? today : at(0.6),
        'LINIE' => at(0.5),
        'TEXT' => today,
        _ => at(0.5),
      },
      v1: snapPrice(switch (kind) { 'ZONE' => p * 0.95, 'LINIE' => p * 0.97, _ => p }),
      d2: switch (kind) {
        'ZONE' => future ? ahead : null,
        'LINIE' => future ? DateTime.utc(today.year, today.month + 1, today.day) : today,
        _ => null,
      },
      v2: switch (kind) { 'ZONE' => snapPrice(p * 1.05), 'LINIE' => snapPrice(p * 1.03), _ => null },
      text: switch (kind) { 'ZONE' => 'Zone', 'TEXT' => 'Text', _ => '' },
      color: kind == 'ZONE' ? '#5FD38D' : '#F2B35B',
    );
    appStore.chartMarks.add(m);
    _layers.add('MARKS');
    setState(() {
      _edit = true;
      _selId = m.id;
    });
    await appStore.commit();
  }

  Future<void> _editSelected() async {
    final m = _selected;
    if (m == null) return;
    final n = await showDialog<ChartMark>(
        context: context, builder: (_) => ChartMarkDialog(instrumentId: widget.inst.id, existing: m));
    if (n == null) return;
    appStore.chartMarks
      ..removeWhere((x) => x.id == n.id)
      ..add(n);
    await appStore.commit();
  }

  Future<void> _deleteSelected() async {
    final id = _selId;
    if (id == null) return;
    appStore.chartMarks.removeWhere((x) => x.id == id);
    setState(() => _selId = null);
    await appStore.commit();
  }

  // ---------------------------------------------------------------- Ziehen (B131, U180)
  double _xOf(int i) => _geom.n < 2 ? 0 : _geom.w * i / (_geom.n - 1);
  double _yOf(double v) => 4 + _geom.h - (v - _geom.lo) / (_geom.hi - _geom.lo) * _geom.h;
  int _iAt(double dx) => _geom.n < 2 ? 0 : (dx / _geom.w * (_geom.n - 1)).round().clamp(0, _geom.n - 1);
  double _vAt(double dy) => _geom.lo + (4 + _geom.h - dy) / _geom.h * (_geom.hi - _geom.lo);

  /// Griffe der ausgewählten Marke: (Kennung, Index, Kurs).
  List<(String, int, double)> _handlesOf(ChartMark m) {
    final d = _dates;
    if (d.isEmpty) return const [];
    final i1 = _idx(d, m.d1);
    switch (m.kind) {
      case 'LINIE':
        final i2 = _idx(d, m.d2 ?? m.d1);
        final v2 = m.v2 ?? m.v1;
        return [('A', i1, m.v1), ('B', i2, v2), ('C', ((i1 + i2) / 2).round(), (m.v1 + v2) / 2)];
      case 'ZONE':
        final i2 = m.d2 == null ? d.length - 1 : _idx(d, m.d2!);
        final lo = min(m.v1, m.v2 ?? m.v1), hi = max(m.v1, m.v2 ?? m.v1);
        return [('TL', i1, hi), ('TR', i2, hi), ('BL', i1, lo), ('BR', i2, lo), ('C', ((i1 + i2) / 2).round(), (lo + hi) / 2)];
      default:
        return [('A', i1, m.v1)];
    }
  }

  /// Marke unter dem Finger (für Auswahl); Zonen innen, Linien und Waagerechte in der Nähe.
  ChartMark? _markAt(Offset o) {
    final d = _dates;
    ChartMark? best;
    var bestDist = 16.0;
    for (final m in appStore.marksOf(widget.inst.id)) {
      final x1 = _xOf(_idx(d, m.d1)), y1 = _yOf(m.v1);
      double dist;
      switch (m.kind) {
        case 'ZONE':
          final x2 = _xOf(m.d2 == null ? d.length - 1 : _idx(d, m.d2!));
          final y2 = _yOf(m.v2 ?? m.v1);
          final r = Rect.fromLTRB(min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2));
          dist = r.inflate(4).contains(o) ? 8 : 99;
        case 'LINIE':
          final x2 = _xOf(_idx(d, m.d2 ?? m.d1)), y2 = _yOf(m.v2 ?? m.v1);
          dist = _segDist(o, Offset(x1, y1), Offset(x2, y2));
        case 'WAAGERECHT':
          dist = o.dx >= x1 - 8 ? (o.dy - y1).abs() : 99;
        default:
          dist = (o - Offset(x1, y1)).distance;
      }
      if (dist < bestDist) {
        bestDist = dist;
        best = m;
      }
    }
    return best;
  }

  double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  void _panStart(DragStartDetails e) {
    if (_geom.n < 2) return;
    final o = e.localPosition;
    final sel = _selected;
    String? hit;
    if (sel != null) {
      var bestD = 24.0;
      for (final (id, i, v) in _handlesOf(sel)) {
        final dd = (o - Offset(_xOf(i), _yOf(v))).distance;
        if (dd < bestD) {
          bestD = dd;
          hit = id;
        }
      }
    }
    ChartMark? m = sel;
    if (hit == null) {
      m = _markAt(o);
      hit = m == null ? null : 'C';
    }
    final mm = m, hh = hit;
    setState(() {
      _selId = mm?.id;
      _handle = hh;
      if (mm != null && hh != null) {
        final c = _copy(mm);
        if (c.kind == 'ZONE' && c.v2 != null && c.v2! < c.v1) {
          final t = c.v1;
          c.v1 = c.v2!;
          c.v2 = t; // v1 = Unterkante, v2 = Oberkante
        }
        _draft = c;
        _startMark = _copy(c);
        _startI = _iAt(o.dx);
        _startV = _vAt(o.dy);
      }
    });
  }

  void _panUpdate(DragUpdateDetails e) {
    final m = _draft, s0 = _startMark, h = _handle;
    if (m == null || s0 == null || h == null || _dates.isEmpty) return;
    final o = e.localPosition;
    final prefs = appStore.prefsOf(widget.inst.id);
    // über den rechten Rand ziehen: Zukunftsbereich wächst (nur Tageskerzen)
    if (o.dx > _geom.w && _frame == 'TAG' && _extraDays < 520) _extraDays += 3;
    final i = _iAt(o.dx);
    var v = _vAt(o.dy);
    if (prefs.fixedScale) v = v.clamp(prefs.scaleMin!, prefs.scaleMax!);
    v = snapPrice(v);
    DateTime dAt(int k) => _dates[k.clamp(0, _dates.length - 1)];
    setState(() {
      switch (h) {
        case 'A':
          m.d1 = dAt(i);
          m.v1 = v;
        case 'B':
          m.d2 = dAt(i);
          m.v2 = v;
        case 'TL':
          m.d1 = dAt(i);
          m.v2 = v;
        case 'TR':
          m.d2 = dAt(i);
          m.v2 = v;
        case 'BL':
          m.d1 = dAt(i);
          m.v1 = v;
        case 'BR':
          m.d2 = dAt(i);
          m.v1 = v;
        case 'C':
          final di = i - _startI;
          final dv = v - snapPrice(_startV);
          m.d1 = dAt(_idx(_dates, s0.d1) + di);
          m.v1 = snapPrice(s0.v1 + dv);
          if (s0.d2 != null) m.d2 = dAt(_idx(_dates, s0.d2!) + di);
          if (s0.v2 != null) m.v2 = snapPrice(s0.v2! + dv);
      }
      if (m.d2 != null && m.kind == 'ZONE' && m.d2!.isBefore(m.d1)) {
        final t = m.d1;
        m.d1 = m.d2!;
        m.d2 = t;
      }
    });
  }

  Future<void> _panEnd() async {
    final m = _draft;
    setState(() {
      _draft = null;
      _handle = null;
      _startMark = null;
    });
    if (m == null) return;
    final i = appStore.chartMarks.indexWhere((x) => x.id == m.id);
    if (i < 0) return;
    appStore.chartMarks[i] = m;
    await appStore.commit();
  }

  String _dragInfo() {
    final m = _draft;
    if (m == null) return '';
    final h = _handle;
    final (d, v) = switch (h) {
      'B' || 'TR' => (m.d2 ?? m.d1, m.v2 ?? m.v1),
      'BR' => (m.d2 ?? m.d1, m.v1),
      'TL' => (m.d1, m.v2 ?? m.v1),
      _ => (m.d1, m.v1),
    };
    return '${deDay(d)} · ${fmtEur(v)}';
  }

  Future<void> _scaleDialog() async {
    final prefs = appStore.prefsOf(widget.inst.id);
    final lo = TextEditingController(text: prefs.scaleMin == null ? '' : numToField(prefs.scaleMin!));
    final hi = TextEditingController(text: prefs.scaleMax == null ? '' : numToField(prefs.scaleMax!));
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kursskala'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Automatisch passt sich die Skala an Kurse, Marken, Ø Einstand und Gewinnschwelle an. '
                'Mit fester Unter- und Obergrenze lassen sich Zonen weit über oder unter dem Kurs zeichnen.'),
            TextField(
                controller: lo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Untergrenze (€)')),
            TextField(
                controller: hi,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Obergrenze (€)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'AUTO'), child: const Text('Automatisch')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, 'FEST'), child: const Text('Fest übernehmen')),
        ],
      ),
    );
    if (r == null) return;
    if (r == 'AUTO') {
      prefs
        ..scaleMin = null
        ..scaleMax = null;
    } else {
      final a = parseUserNum(lo.text), b = parseUserNum(hi.text);
      if (a == null || b == null || b <= a) {
        if (mounted) toast(context, 'Bitte Unter- und Obergrenze eintragen (Obergrenze größer).');
        return;
      }
      prefs
        ..scaleMin = a
        ..scaleMax = b;
    }
    await appStore.commit();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final inst = widget.inst;
        final now = today();
        final prefs = appStore.prefsOf(inst.id);
        final from = rangeStart(_range, now);
        final c4 = _frame == '4H' ? appStore.candles4h[inst.id] : null;
        final full = c4 != null ? [for (final c in c4) PricePoint(c.date, c.close)] : appStore.analysisSeries(inst);
        if (full.length < 2) {
          return const Center(child: Text('Noch keine Kurse – bitte Kurse aktualisieren.'));
        }
        final closes = full.map((p) => p.value).toList();
        final firstPoint = full.indexWhere((p) => !p.date.isBefore(from));
        final start = _range == '1T' && _frame == 'TAG' ? full.length - 2
            : firstPoint < 0 ? full.length - 1 : firstPoint;
        List<T> cut<T>(List<T> v) => v.length > start ? v.sublist(start) : <T>[];
        final realDates = cut(full.map((p) => p.date).toList());
        // ab 0.12.0 (B130): Zukunftsbereich aus Handelstagen
        var marks = appStore.marksOf(inst.id);
        final draft = _draft;
        if (draft != null) marks = [for (final m in marks) m.id == draft.id ? draft : m];
        var future = <DateTime>[];
        if (_frame == 'TAG' && realDates.isNotEmpty) {
          final last = realDates.last;
          final end = futureEnd(last, prefs.futureMonths, marks);
          future = futureTradingDays(last, end);
          if (_extraDays > 0) {
            final base = future.isEmpty ? last : future.last;
            future.addAll(futureTradingDays(base, base.add(Duration(days: (_extraDays * 7 / 5).ceil() + 1))).take(_extraDays));
          }
        }
        final dates = [...realDates, ...future];
        _dates = dates;
        final view = cut(closes);
        final lines = <OverlayLine>[OverlayLine('Kurs', view.map<double?>((v) => v).toList(), theme.colorScheme.primary, width: 1.8)];
        if (_layers.contains('SMA50')) lines.add(OverlayLine('50-Tage-Linie', cut(sma(closes, 50)), Colors.orange.shade400));
        if (_layers.contains('SMA200')) lines.add(OverlayLine('200-Tage-Linie', cut(sma(closes, 200)), Colors.red.shade400));
        final levels = <ChartLevel>[];
        final zones = <ChartZone>[];
        final segments = <ChartSegment>[];
        final notes = <ChartNote>[];
        final selZones = <int>[];
        FibLevels? fib;
        if (_layers.contains('FIB')) {
          fib = fibonacci(view.map<double?>((v) => v).toList());
          if (fib != null) {
            for (final (r, v) in fib.levels) {
              levels.add(ChartLevel(v, r >= 0.5 ? Colors.orange.shade400 : Colors.amber.shade300,
                  '${fmtNum(r * 100, digits: 1)} % · ${compactNum(v)}',
                  from: fib.fromIndex));
            }
          }
        }
        final athSeries = appStore.analysisSeries(inst);
        final ath = athSeries.isEmpty ? null : athSeries.map((p) => p.value).reduce(max);
        if (_layers.contains('ATH') && ath != null) {
          levels.add(ChartLevel(ath, Colors.green.shade500, 'Allzeithoch ${compactNum(ath)}', dashed: false));
        }
        // ab 0.12.0: Ø Einstand und Gewinnschwelle
        final holding = appStore.holdingOf(inst.id);
        if (_layers.contains('AVG') && holding.avgPrice != null) {
          levels.add(ChartLevel(holding.avgPrice!, theme.colorScheme.outline, 'Ø Einstand ${fmtEur(holding.avgPrice!)}'));
        }
        final sim = appStore.simBreakEven[inst.id];
        final be = sim ?? SimState(holding.quantity, holding.cost).breakEven(appStore.sellFeeRule);
        if (_layers.contains('BE') && be != null) {
          levels.add(ChartLevel(be, Colors.lightBlue.shade300,
              '${sim != null ? 'Gewinnschwelle (Simulation)' : 'Gewinnschwelle'} ${fmtEur(be)}',
              dashed: false));
        }
        if (_layers.contains('MARKS') && dates.isNotEmpty) {
          for (final m in marks) {
            if (m.d1.isAfter(dates.last)) continue;
            final col = _c(m.color);
            final i1 = _idx(dates, m.d1);
            switch (m.kind) {
              case 'LINIE':
                if (m.d2 != null && m.v2 != null) segments.add(ChartSegment(i1, m.v1, _idx(dates, m.d2!), m.v2!, col));
              case 'WAAGERECHT':
                levels.add(ChartLevel(m.v1, col, m.text, from: m.d1.isBefore(dates.first) ? 0 : i1, dashed: false));
              case 'ZONE':
                if (_edit && m.id == _selId) selZones.add(zones.length);
                zones.add(ChartZone(m.v1, m.v2 ?? m.v1, col, m.text,
                    from: m.d1.isBefore(dates.first) ? 0 : i1, to: m.d2 == null ? -1 : _idx(dates, m.d2!)));
              default:
                if (!m.d1.isBefore(dates.first)) notes.add(ChartNote(i1, m.v1, m.text, col));
            }
          }
        }
        final sel = _edit ? _selected : null;
        final handles = <ChartHandle>[
          if (sel != null)
            for (final (id, i, v) in _handlesOf(sel))
              ChartHandle(i, v, _c(sel.color), square: id.length == 2, center: id == 'C'),
        ];
        final events = <ChartMarker>[
          if (_layers.contains('TRADES') && _frame == 'TAG')
            for (final t in appStore.tradesOf(inst))
              ChartMarker(t.date, appStore.tradeUnitPrice(inst, t), tradeColor(t.buy, t.gain)),
        ];
        final r = rsi(closes);
        final rsiCut = cut(r);
        Widget chip(String k, String l) => FilterChip(
            label: Text(l),
            selected: _layers.contains(k),
            onSelected: (on) => setState(() => on ? _layers.add(k) : _layers.remove(k)));
        final chart = IndicatorChart(
          dates: dates,
          height: 320,
          geom: _geom,
          panel: ChartPanel(
              lines: lines,
              candles: _frame == '4H' && c4 != null ? cut(c4) : null,
              levels: levels,
              zones: zones,
              segments: segments,
              notes: notes,
              events: events,
              fixedMin: prefs.fixedScale ? prefs.scaleMin : null,
              fixedMax: prefs.fixedScale ? prefs.scaleMax : null,
              todayIndex: future.isEmpty ? null : realDates.length - 1,
              handles: handles,
              selectedZones: selZones),
          onLongPress: _edit ? null : _addMark,
        );
        return ListView(padding: pagePadding(context, all: 12), children: [
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ChartPeriod(value: _range, onChanged: (v) => setState(() => _range = v)),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('Tag'), selected: _frame == 'TAG', onSelected: (_) => _set4h(false)),
            ChoiceChip(
                label: Text(_loading4h ? '4 Std. …' : '4 Std.'),
                selected: _frame == '4H',
                onSelected: _loading4h ? null : (_) => _set4h(true)),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Zukunft', style: theme.textTheme.labelMedium),
            for (final e in futures.entries)
              ChoiceChip(
                label: Text(e.key),
                selected: prefs.futureMonths == e.value,
                onSelected: _frame != 'TAG'
                    ? null
                    : (_) async {
                        prefs.futureMonths = e.value;
                        setState(() => _extraDays = 0);
                        await appStore.commit();
                      },
              ),
            if (_frame != 'TAG') Text('nur bei Tageskursen', style: theme.textTheme.bodySmall),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            chip('SMA200', '200-Tage-Linie'),
            chip('SMA50', '50-Tage-Linie'),
            chip('RSI', 'RSI'),
            chip('FIB', 'Fibonacci automatisch'),
            chip('ATH', 'Allzeithoch'),
            chip('MARKS', 'eigene Marken (${marks.length})'),
            chip('TRADES', 'Käufe/Verkäufe'),
            chip('AVG', 'Ø Einstand'),
            chip('BE', appStore.simBreakEven[inst.id] != null ? 'Gewinnschwelle (Simulation)' : 'Gewinnschwelle'),
          ]),
          if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 6),
          // ab 0.12.0 (B131): Einfügen und Bearbeiten
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            PopupMenuButton<String>(
              tooltip: 'Marke einfügen',
              onSelected: _insert,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'LINIE', child: ListTile(leading: Icon(Icons.show_chart), title: Text('Linie (2 Punkte)'))),
                PopupMenuItem(value: 'WAAGERECHT', child: ListTile(leading: Icon(Icons.horizontal_rule), title: Text('Waagerechte'))),
                PopupMenuItem(value: 'ZONE', child: ListTile(leading: Icon(Icons.crop_7_5), title: Text('Zone (Preis × Zeit)'))),
                PopupMenuItem(value: 'TEXT', child: ListTile(leading: Icon(Icons.text_fields), title: Text('Beschriftung'))),
              ],
              child: Chip(
                avatar: Icon(Icons.add, size: 18, color: theme.colorScheme.onPrimary),
                label: Text('Einfügen ▾', style: TextStyle(color: theme.colorScheme.onPrimary)),
                backgroundColor: theme.colorScheme.primary,
              ),
            ),
            FilterChip(
              label: const Text('Bearbeiten'),
              selected: _edit,
              onSelected: _frame != 'TAG'
                  ? null
                  : (on) => setState(() {
                        _edit = on;
                        if (on) _layers.add('MARKS');
                        if (!on) _selId = null;
                      }),
            ),
            if (_edit && _selected != null) ...[
              OutlinedButton(onPressed: _editSelected, child: const Text('Eigenschaften …')),
              OutlinedButton(onPressed: _deleteSelected, child: const Text('Löschen')),
            ],
            if (_edit) FilledButton.tonal(onPressed: () => setState(() {
                  _edit = false;
                  _selId = null;
                }), child: const Text('Fertig')),
            ActionChip(
              avatar: const Icon(Icons.height, size: 18),
              label: Text(prefs.fixedScale
                  ? 'Skala: ${compactNum(prefs.scaleMin!)}–${compactNum(prefs.scaleMax!)}'
                  : 'Skala: automatisch'),
              onPressed: _scaleDialog,
            ),
          ]),
          if (_edit)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  _draft != null
                      ? _dragInfo()
                      : _selected == null
                          ? 'Marke antippen zum Auswählen – dann Ecken bzw. Endpunkte ziehen, Mitte verschiebt alles.'
                          : 'Ausgewählt: ${chartMarkKinds[_selected!.kind] ?? _selected!.kind}'
                              '${_selected!.text.isEmpty ? '' : ' „${_selected!.text}“'} · ${deDay(_selected!.d1)}'
                              '${_selected!.d2 == null ? '' : '–${deDay(_selected!.d2!)}'} · ${fmtEur(_selected!.v1)}'
                              '${_selected!.v2 == null ? '' : '–${fmtEur(_selected!.v2!)}'}',
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: _draft != null ? FontWeight.w600 : null)),
            ),
          const SizedBox(height: 8),
          if (_edit)
            RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                _EagerPan: GestureRecognizerFactoryWithHandlers<_EagerPan>(
                  () => _EagerPan()..dragStartBehavior = DragStartBehavior.down,
                  (g) => g
                    ..onStart = _panStart
                    ..onUpdate = _panUpdate
                    ..onEnd = (_) { _panEnd(); }
                    ..onCancel = _panEnd,
                ),
              },
              child: chart,
            )
          else
            chart,
          if (_layers.contains('RSI'))
            IndicatorChart(
                dates: dates,
                height: 90,
                title: 'RSI (14)',
                panel: ChartPanel(
                    lines: [OverlayLine('RSI', rsiCut, Colors.purple.shade300)],
                    fixedMin: 0,
                    fixedMax: 100,
                    hlines: const [30, 70],
                    todayIndex: future.isEmpty ? null : realDates.length - 1)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.add_chart),
              label: const Text('Marke mit Werten …'),
              onPressed: () => _addMark(full.last.date, full.last.value),
            ),
            Text(
                _edit
                    ? 'Bearbeiten an: Ziehen im Chart verschiebt Marken, nicht die Seite. Über den rechten Rand ziehen verlängert den Zukunftsbereich.'
                    : 'Tipp: lange auf den Chart drücken setzt eine Marke an dieser Stelle – auch im Zukunftsbereich.',
                style: theme.textTheme.bodySmall),
          ]),
          for (final m in marks)
            ListTile(
              dense: true,
              selected: _edit && m.id == _selId,
              leading: Icon(
                  switch (m.kind) {
                    'LINIE' => Icons.show_chart,
                    'WAAGERECHT' => Icons.horizontal_rule,
                    'ZONE' => Icons.crop_7_5,
                    _ => Icons.text_fields,
                  },
                  color: _c(m.color)),
              title: Text('${chartMarkKinds[m.kind] ?? m.kind}${m.text.isEmpty ? '' : ': ${m.text}'}'),
              subtitle: Text('${deDay(m.d1)} · ${compactNum(m.v1)}'
                  '${m.d2 != null || m.v2 != null ? ' → ${m.d2 == null ? '' : deDay(m.d2!)} ${m.v2 == null ? '' : compactNum(m.v2!)}' : ''}'),
              onTap: () async {
                if (_edit) {
                  setState(() => _selId = m.id);
                  return;
                }
                final n = await showDialog<ChartMark>(
                    context: context, builder: (_) => ChartMarkDialog(instrumentId: inst.id, existing: m));
                if (n == null) return;
                appStore.chartMarks
                  ..removeWhere((x) => x.id == n.id)
                  ..add(n);
                await appStore.commit();
              },
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  appStore.chartMarks.removeWhere((x) => x.id == m.id);
                  if (_selId == m.id) _selId = null;
                  await appStore.commit();
                },
              ),
            ),
          const SizedBox(height: 6),
          Text(
              'Fibonacci aus Hoch und Tief im gewählten Zeitraum${fib == null ? '' : ' (${fib.up ? 'Aufwärtsbewegung: Rücksetzer vom Hoch' : 'Abwärtsbewegung: Erholung vom Tief'})'}. '
              'Elliott-Wellen zählt HeimTicker nicht selbst – sie sind eine Deutung; dafür eigene Beschriftungen, Linien '
              'und Zonen setzen. Kurse in EUR. $_disclaimer',
              style: theme.textTheme.bodySmall),
        ]);
      },
    );
  }
}

/// Ab 0.12.0: Ziehen im Bearbeiten-Modus gewinnt sofort gegen Blättern der Reiter und Scrollen der Seite.
class _EagerPan extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// Eigene Chartmarke anlegen oder ändern.
class ChartMarkDialog extends StatefulWidget {
  final String instrumentId;
  final ChartMark? existing;
  final DateTime? date;
  final double? value;
  const ChartMarkDialog({super.key, required this.instrumentId, this.existing, this.date, this.value});
  @override
  State<ChartMarkDialog> createState() => _ChartMarkDialogState();
}

class _ChartMarkDialogState extends State<ChartMarkDialog> {
  late String kind;
  late DateTime d1;
  DateTime? d2;
  late final TextEditingController v1, v2, text;
  late String color;
  static const colors = {'#F2B35B': 'Orange', '#5FD38D': 'Grün', '#FF8A80': 'Rot', '#7CC4FF': 'Blau', '#C9B6FF': 'Violett'};

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    kind = e?.kind ?? 'TEXT';
    d1 = e?.d1 ?? widget.date ?? today();
    d2 = e?.d2;
    v1 = TextEditingController(text: e != null ? numToField(e.v1) : (widget.value == null ? '' : numToField(_round(widget.value!))));
    v2 = TextEditingController(text: e?.v2 == null ? '' : numToField(e!.v2!));
    text = TextEditingController(text: e?.text ?? '');
    color = e?.color ?? '#F2B35B';
  }

  double _round(double v) => v.abs() >= 100 ? v.roundToDouble() : (v * 100).roundToDouble() / 100;

  @override
  Widget build(BuildContext context) {
    final needs2 = kind == 'LINIE' || kind == 'ZONE';
    return AlertDialog(
      title: Text(widget.existing == null ? 'Chartmarke' : 'Chartmarke ändern'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DropdownButtonFormField<String>(
              value: kind,
              decoration: const InputDecoration(labelText: 'Art'),
              items: [for (final e in chartMarkKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => kind = v!),
            ),
            const SizedBox(height: 8),
            DateField(label: kind == 'ZONE' ? 'ab Datum' : 'Datum', value: d1, onChanged: (d) => setState(() => d1 = d)),
            TextField(
                controller: v1,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: kind == 'ZONE' ? 'Kurs von (€)' : 'Kurs (€)')),
            if (needs2) ...[
              const SizedBox(height: 8),
              if (kind == 'LINIE')
                DateField(label: 'zweites Datum', value: d2 ?? today(), onChanged: (d) => setState(() => d2 = d))
              else
                Row(children: [
                  Expanded(child: Text(d2 == null ? 'bis heute' : 'bis ${deDay(d2!)}')),
                  TextButton(
                      onPressed: () async {
                        final d = await showDatePicker(
                            context: context, initialDate: d2 ?? today(), firstDate: DateTime(1990), lastDate: DateTime(2100));
                        if (d != null) setState(() => d2 = day(d));
                      },
                      child: const Text('Enddatum')),
                  if (d2 != null) TextButton(onPressed: () => setState(() => d2 = null), child: const Text('offen')),
                ]),
              TextField(
                  controller: v2,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: kind == 'ZONE' ? 'Kurs bis (€)' : 'zweiter Kurs (€)')),
            ],
            const SizedBox(height: 8),
            TextField(controller: text, decoration: const InputDecoration(labelText: 'Text (z. B. „Welle 3“, „Kaufzone“)')),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final e in colors.entries)
                ChoiceChip(label: Text(e.value), selected: color == e.key, onSelected: (_) => setState(() => color = e.key)),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            final a = parseUserNum(v1.text);
            final b = parseUserNum(v2.text);
            if (a == null) {
              toast(context, 'Bitte einen Kurs eintragen.');
              return;
            }
            if (needs2 && b == null) {
              toast(context, 'Bitte den zweiten Kurs eintragen.');
              return;
            }
            Navigator.pop(
                context,
                ChartMark(
                  id: widget.existing?.id ?? appStore.newId(),
                  instrumentId: widget.instrumentId,
                  kind: kind,
                  d1: d1,
                  v1: a,
                  d2: kind == 'LINIE' ? (d2 ?? today()) : (kind == 'ZONE' ? d2 : null),
                  v2: needs2 ? b : null,
                  text: text.text.trim(),
                  color: color,
                ));
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Kennzahlen

/// Balken je Zeitraum (negativ rot), Wert beim Antippen.
class PeriodBars extends StatelessWidget {
  final List<double?> values;
  final List<String> labels;
  final List<bool> marked; // eigene oder abgeleitete Werte (heller)
  final Color color;
  final String Function(double) format;
  const PeriodBars(
      {super.key, required this.values, required this.labels, required this.marked, required this.color, required this.format});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall ?? const TextStyle(fontSize: 10);
    return LayoutBuilder(builder: (context, c) {
      return GestureDetector(
        onTapUp: (d) {
          if (values.isEmpty) return;
          final i = (d.localPosition.dx / c.maxWidth * values.length).floor().clamp(0, values.length - 1);
          final v = values[i];
          toast(context, '${labels[i]}: ${v == null ? '–' : format(v)}${marked[i] ? ' (eigener/abgeleiteter Wert)' : ''}');
        },
        child: CustomPaint(
          size: Size(c.maxWidth, 120),
          painter: _BarsPainter(values, labels, marked, color, Colors.red.shade400, style,
              Theme.of(context).colorScheme.outlineVariant),
        ),
      );
    });
  }
}

class _BarsPainter extends CustomPainter {
  final List<double?> v;
  final List<String> labels;
  final List<bool> marked;
  final Color pos, neg;
  final TextStyle style;
  final Color grid;
  _BarsPainter(this.v, this.labels, this.marked, this.pos, this.neg, this.style, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.isEmpty) return;
    final vals = v.whereType<double>().where((x) => x.isFinite);
    if (vals.isEmpty) return;
    final hi = max(0.0, vals.reduce(max)), lo = min(0.0, vals.reduce(min));
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    const bottom = 14.0;
    final h = size.height - bottom - 2;
    double y(double x) => 2 + h - (x - lo) / span * h;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()..color = grid);
    final slot = size.width / v.length;
    final bw = max(2.0, slot * 0.62);
    final step = max(1, (v.length / 10).ceil());
    for (var i = 0; i < v.length; i++) {
      final x = slot * i + (slot - bw) / 2;
      final val = v[i];
      if (val != null && val.isFinite) {
        final base = val >= 0 ? pos : neg;
        canvas.drawRect(Rect.fromLTRB(x, min(y(val), y(0)), x + bw, max(y(val), y(0)) + 0.5),
            Paint()..color = marked[i] ? base.withAlpha(140) : base);
      }
      if (i % step == 0 || i == v.length - 1) {
        final tp = TextPainter(text: TextSpan(text: labels[i], style: style), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(slot * i + slot / 2 - tp.width / 2, size.height - bottom + 1));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) => true;
}

class _FiguresTab extends StatefulWidget {
  final Instrument inst;
  final CompanyView? view;
  const _FiguresTab({required this.inst, required this.view});
  @override
  State<_FiguresTab> createState() => _FiguresTabState();
}

class _FiguresTabState extends State<_FiguresTab> {
  bool _quarters = false;
  int _years = 10; // 0 = alle
  bool _calendar = false; // Achse: Geschäftsjahr (Standard, B110) oder Kalenderdatum des Periodenendes
  // ab 0.13.0 (B139): Fluss/Wasserfall, Zeitraum, Vorjahresvergleich
  bool _water = false;
  String _flowPeriod = 'JAHR'; // JAHR, QUARTAL, TTM
  DateTime? _flowEnd; // null = jüngster Zeitraum
  bool _cmpPrev = false;

  List<Period> _periods(CompanyFacts f) {
    final list = _quarters ? f.quarters : f.years;
    if (_years == 0 || list.isEmpty) return list;
    final minFy = (_quarters ? list.last.fy : list.last.fy) - _years + 1;
    return list.where((p) => p.fy >= minFy).toList();
  }

  String _label(Period p) => _calendar
      ? (_quarters ? '${p.end.month.toString().padLeft(2, '0')}/${(p.end.year % 100).toString().padLeft(2, '0')}' : '${p.end.year}')
      : p.shortLabel;

  Widget _card(BuildContext context, String title, List<Period> ps, double? Function(Period) val, Color color,
      String Function(double) fmt, String foot, String src, {bool Function(Period)? mark}) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: withWikiHelp(Text(title, style: theme.textTheme.titleSmall), title)),
            sourceTag(context, src),
          ]),
          const SizedBox(height: 6),
          PeriodBars(
            values: [for (final p in ps) val(p)],
            labels: [for (final p in ps) _label(p)],
            marked: [for (final p in ps) mark?.call(p) ?? false],
            color: color,
            format: fmt,
          ),
          if (foot.isNotEmpty) Text(foot, style: theme.textTheme.bodySmall),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = widget.view?.facts;
    final inst = widget.inst;
    final man = appStore.companyManual[inst.id];
    final head = Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      ChoiceChip(label: const Text('Jahr'), selected: !_quarters, onSelected: (_) => setState(() => _quarters = false)),
      ChoiceChip(label: const Text('Quartal'), selected: _quarters, onSelected: (_) => setState(() => _quarters = true)),
      const SizedBox(width: 6),
      for (final y in [3, 5, 10, 0])
        ChoiceChip(label: Text(y == 0 ? 'Max' : '${y}J'), selected: _years == y, onSelected: (_) => setState(() => _years = y)),
      const SizedBox(width: 6),
      ChoiceChip(label: const Text('Achse: Geschäftsjahr'), selected: !_calendar, onSelected: (_) => setState(() => _calendar = false)),
      ChoiceChip(label: const Text('Kalender'), selected: _calendar, onSelected: (_) => setState(() => _calendar = true)),
      const SizedBox(width: 6),
      OutlinedButton.icon(icon: const Icon(Icons.add), label: const Text('Eigener Wert'), onPressed: () => _addFact(f)),
      OutlinedButton.icon(icon: const Icon(Icons.trending_up), label: const Text('KGV-Schätzung'), onPressed: _addEstimate),
      if (f != null) OutlinedButton.icon(icon: const Icon(Icons.download), label: const Text('CSV'), onPressed: () => _csv(f)),
      OutlinedButton.icon(icon: const Icon(Icons.reorder), label: const Text('Abschnitte ordnen'), onPressed: () => editFigureOrder(context)),
    ]);
    if (f == null) {
      return ListView(padding: pagePadding(context, all: 12), children: [
        head,
        const SizedBox(height: 12),
        Text('Noch keine Zahlen – oben rechts „Laden“ oder eigene Werte eintragen.', style: theme.textTheme.bodyMedium),
        ..._manualLists(context, man),
      ]);
    }
    final ps = _periods(f);
    final src = f.source == 'SEC' ? 'SEC' : (f.source == 'ESEF' ? 'ESEF' : 'manuell');
    final cur = f.currency;
    String big(double v) => _big(v, cur);
    String pct(double v) => _p(v);
    String num2(double v) => fmtNum(v, digits: 2);
    bool mk(Period p, String k) => p.manual.contains(k) || p.derived.contains(k) || p.derived.contains('split');
    final m = widget.view?.metrics;
    final pe5 = widget.view?.pe5 ?? const <PricePoint>[];
    // ab 0.13.0 (B137–B142): sechs Abschnitte, Farben nach Bedeutung
    final pal = FigPalette.of(context);
    final years = _years == 0 || f.years.isEmpty ? f.years : [for (final p in f.years) if (p.fy > f.years.last.fy - _years) p];
    final yLabels = [for (final p in years) _label(p)];
    String pct1(double v) => _p(v);
    // Zeitraum für Fluss, Cashflow-Wasserfall und Bilanzstruktur
    final flowList = _flowPeriod == 'QUARTAL' ? f.quarters : f.years;
    final sel = flowList.isEmpty ? null : (_flowEnd == null ? flowList.last : flowList.firstWhere((p) => p.end == _flowEnd, orElse: () => flowList.last));
    final selVals = _flowPeriod == 'TTM' ? ttmValues(f) : (sel == null ? <String, double>{} : periodValues(sel));
    Period? prevOf(Period? p) {
      if (p == null) return null;
      for (final x in flowList) {
        if (x.index == p.index - 4) return x;
      }
      return null;
    }

    final prevSel = _flowPeriod == 'TTM' ? null : prevOf(sel);
    final flow = incomeFlow(selVals);
    final selName = _flowPeriod == 'TTM' ? 'letzte 4 Quartale' : (sel?.label ?? '');
    final flowCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: withWikiHelp(Text('Vom Umsatz zum Gewinn · $selName', style: theme.textTheme.titleSmall), 'Gewinn- und Verlustrechnung')),
            sourceTag(context, src),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ChoiceChip(label: const Text('Fluss'), selected: !_water, onSelected: (_) => setState(() => _water = false)),
            ChoiceChip(label: const Text('Wasserfall'), selected: _water, onSelected: (_) => setState(() => _water = true)),
            const SizedBox(width: 8),
            for (final (k, l) in [('JAHR', 'Jahr'), ('QUARTAL', 'Quartal'), ('TTM', 'TTM')])
              ChoiceChip(
                  label: Text(l),
                  selected: _flowPeriod == k,
                  onSelected: (_) => setState(() {
                        _flowPeriod = k;
                        _flowEnd = null;
                      })),
            if (_flowPeriod != 'TTM' && flowList.isNotEmpty)
              DropdownButton<DateTime>(
                value: sel?.end,
                underline: const SizedBox.shrink(),
                items: [
                  for (final p in flowList.reversed.take(16))
                    DropdownMenuItem(value: p.end, child: Text(p.label)),
                ],
                onChanged: (d) => setState(() => _flowEnd = d),
              ),
            if (prevSel != null)
              FilterChip(label: const Text('Vergleich Vorjahr'), selected: _cmpPrev, onSelected: (v) => setState(() => _cmpPrev = v)),
          ]),
          const SizedBox(height: 8),
          if (flow == null)
            const Padding(padding: EdgeInsets.all(12), child: Text('Für diesen Zeitraum fehlen Umsatz oder Ergebnis.'))
          else if (_water)
            WaterfallChart(steps: incomeWaterfall(flow), fmt: big, height: 240)
          else
            FlowChart(flow: flow, fmt: big, height: MediaQuery.sizeOf(context).width < 600 ? 300 : 360),
          if (flow != null) ...[
            Wrap(spacing: 14, runSpacing: 4, children: [
              for (final (t, c) in [('Erlöse', pal.revenue), ('Ergebnis-Stufen', pal.result2), ('Kostenarten', pal.costs[1]), ('Verlust', pal.loss)])
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 4),
                  Text(t, style: theme.textTheme.bodySmall),
                ]),
            ]),
            for (final n in flow.notes) Text(n, style: theme.textTheme.bodySmall),
            Text('Antippen eines Knotens oder Bandes: Betrag und Anteil am Umsatz. Beträge in $cur.', style: theme.textTheme.bodySmall),
          ],
          if (_cmpPrev && prevSel != null && flow != null) ..._compare(context, flow, incomeFlow(periodValues(prevSel)), prevSel.label, big),
        ]),
      ),
    );
    Widget lineCard(String title, List<FigLine> lines, String foot, {String help = ''}) => Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: withWikiHelp(Text(title, style: theme.textTheme.titleSmall), help.isEmpty ? title : help)),
                sourceTag(context, 'berechnet'),
              ]),
              const SizedBox(height: 6),
              LinesChart(lines: lines, labels: [for (final p in ps) _label(p)], fmt: pct1),
              if (foot.isNotEmpty) Text(foot, style: theme.textTheme.bodySmall),
            ]),
          ),
        );
    final vs = [for (final p in ps) periodValues(p)];
    final cr = [for (final v in vs) costRatios(v)];
    bool has(String k) => cr.any((x) => x[k] != null);
    final cashVals = selVals;
    final cw = cashWaterfall(cashVals);
    final conv = cashConversion(cashVals);
    final bal = balanceSplit(_flowPeriod == 'TTM' || sel == null ? _latestBalance(f) : periodValues(sel),
        flow: _flowPeriod == 'TTM' || sel == null ? ttmValues(f) : periodValues(sel));
    final pio = years.length >= 2 ? piotroski(years.last, years[years.length - 2]) : null;
    final alt = years.isEmpty ? null : altmanZ(periodValues(years.last), m?.marketCap);
    final noCurrent = years.isNotEmpty && years.last['curAssets'] == null;

    final sections = <String, List<Widget>>{
      'WACHSTUM': [
        _card(context, 'Umsatz', ps, (p) => p['revenue'], pal.revenue, big,
            'Wachstum 1 J ${fmtPct(m?.revYoy)} · 3 J ${_p(m?.revCagr3)} p. a. · 5 J ${_p(m?.revCagr5)} p. a.', src,
            mark: (p) => mk(p, 'revenue')),
        _card(context, _quarters ? 'Umsatz ggü. Vorjahresquartal' : 'Umsatz ggü. Vorjahr', ps,
            (p) => growthSeries(ps, 'revenue')[ps.indexOf(p)], pal.revenue, pct, 'CAGR = durchschnittliches Wachstum pro Jahr', 'berechnet'),
        _card(context, 'Gewinn je Aktie (verwässert)', ps, (p) => p['eps'], pal.result, num2,
            _quarters ? 'Q4 wird nicht abgeleitet (fehlt, wenn nicht gemeldet)' : 'EPS 5 J ${_p(m?.epsCagr5)} p. a.', src,
            mark: (p) => mk(p, 'eps')),
      ],
      'GEWINN': [
        FigWide(flowCard),
        lineCard('Margen', [
          FigLine('Brutto', pal.result, [for (final v in vs) grossMargin(v)]),
          FigLine('Operativ', pal.result2, [for (final v in vs) opMargin(v)]),
          FigLine('Netto', pal.result3, [for (final v in vs) netMargin(v)]),
        ], 'Bruttoergebnis, Betriebsergebnis und Nettoergebnis je Umsatz', help: 'Marge'),
        lineCard('Kostenquoten in % vom Umsatz', [
          if (has('cogs')) FigLine('Herstellkosten', pal.costs[0], [for (final x in cr) x['cogs']]),
          if (has('sga')) FigLine('Vertrieb & Verwaltung', pal.costs[2], [for (final x in cr) x['sga']]),
          if (has('rnd')) FigLine('F&E', pal.costs[1], [for (final x in cr) x['rnd']]),
          if (has('material')) FigLine('Material', pal.costs[3], [for (final x in cr) x['material']]),
          if (has('personnel')) FigLine('Personal', pal.costs[4], [for (final x in cr) x['personnel']]),
        ], 'sinkende Quote bei wachsendem Umsatz = Skaleneffekt'),
        _card(context, 'Nettoergebnis', ps, (p) => p['netIncome'], pal.result3, big, 'Nettomarge TTM ${_p(m?.netMargin)}', src,
            mark: (p) => mk(p, 'netIncome')),
      ],
      'CASH': [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: withWikiHelp(Text('Cashflow-Wasserfall · $selName', style: theme.textTheme.titleSmall), 'Free Cashflow')),
                sourceTag(context, src),
              ]),
              const SizedBox(height: 6),
              if (cw.isEmpty)
                const Padding(padding: EdgeInsets.all(12), child: Text('Kein operativer Cashflow gemeldet.'))
              else
                WaterfallChart(steps: cw, fmt: big, height: 200),
              Text('Cash-Conversion (Free Cashflow ÷ Nettoergebnis): ${_p(conv)} · Zeitraum wie oben im Fluss gewählt',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        ),
        _card(context, 'Free Cashflow', ps, (p) => p['fcf'], pal.result2, big, 'operativer Cashflow − Investitionen', src,
            mark: (p) => mk(p, 'ocf') || mk(p, 'capex')),
        _card(context, 'Cash-Conversion', ps, (p) => cashConversion(periodValues(p)), pal.income, pct,
            'über 100 %: mehr Geld als Buchgewinn', 'berechnet'),
      ],
      'AKTIE': [
        _card(context, 'Aktien im Umlauf', ps, (p) => p['sharesOut'] ?? p['shares'], theme.colorScheme.outline,
            (v) => _big(v, 'Stk.'), 'Splits werden erkannt und ältere Werte angepasst', src,
            mark: (p) => mk(p, 'sharesOut') || mk(p, 'shares')),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              withWikiHelp(Text('Verwässerung / Rückkauf und Ausschüttung', style: theme.textTheme.titleSmall), 'Ausschüttungsquote'),
              const SizedBox(height: 6),
              LinesChart(lines: [
                FigLine('Aktienzahl ggü. Vorjahr', pal.revenue, shareChangeSeries(years)),
                FigLine('Ausschüttungsquote', pal.costs[1], [for (final p in years) payoutRatio(periodValues(p))]),
              ], labels: yLabels, fmt: pct1),
              Text('negativ = Rückkauf, positiv = neue Aktien · Ausschüttung = gezahlte Dividenden ÷ Nettoergebnis',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        ),
        _card(context, 'Dividende je Aktie', ps, (p) => p['dps'], pal.income, num2,
            'Rendite ${_p(m?.divYield)} · Ausschüttung ${_p(m?.payout)}', src, mark: (p) => mk(p, 'dps')),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              withWikiHelp(Text('Rendite: ROE / ROA', style: theme.textTheme.titleSmall), 'Eigenkapitalrendite'),
              const SizedBox(height: 6),
              GroupedBars(series: [
                FigLine('Eigenkapitalrendite (ROE)', pal.result2, roeSeries(years)),
                FigLine('Gesamtkapitalrendite (ROA)', pal.revenue, roaSeries(years)),
              ], labels: yLabels, fmt: pct1),
              Text('Nettoergebnis ÷ Ø Eigenkapital bzw. Ø Bilanzsumme (Jahresanfang und -ende)', style: theme.textTheme.bodySmall),
            ]),
          ),
        ),
      ],
      'BILANZ': [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: withWikiHelp(Text('Bilanzstruktur', style: theme.textTheme.titleSmall), 'Bilanzstruktur')),
                sourceTag(context, src),
              ]),
              const SizedBox(height: 6),
              if (bal == null) const Text('Keine Bilanzsumme gemeldet.') else BalanceStack(b: bal, fmt: big),
              if (bal != null)
                Text(
                    '${bal.netDebt == null ? '' : (bal.netDebt! >= 0 ? 'Nettoverschuldung ${big(bal.netDebt!)}' : 'Nettoliquidität ${big(-bal.netDebt!)}')}'
                    '${bal.netDebtToEbitda == null ? '' : ' = ${_x(bal.netDebtToEbitda)} × EBITDA'}'
                    '${bal.currentRatio == null ? '' : ' · Liquidität (Umlauf ÷ kurzfr. Verb.) ${_x(bal.currentRatio, d: 2)}'}',
                    style: theme.textTheme.bodySmall),
            ]),
          ),
        ),
        _card(context, 'Eigenkapital', ps, (p) => p['equity'], pal.result2, big, 'Eigenkapitalquote ${_p(m?.equityRatio)}', src,
            mark: (p) => mk(p, 'equity')),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              withWikiHelp(Text('Qualität (Scores)', style: theme.textTheme.titleSmall), 'Piotroski F-Score'),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (pio != null)
                  ScoreTile(
                    title: 'Piotroski F-Score ${years.last.label}',
                    value: '${pio.score}',
                    scale: 'von ${pio.checked}${pio.checked < 9 ? ' prüfbaren' : ''}',
                    verdict: pio.verdict,
                    color: pio.score >= 7 ? pal.result3 : (pio.score >= 4 ? pal.costs[0] : pal.loss),
                    checks: pio.checks,
                    note: 'Je erfüllter Punkt 1 Zähler; Vergleich mit dem Vorjahr. 7–9 stark, 4–6 mittel, 0–3 schwach.',
                  )
                else
                  const Text('Piotroski: mindestens zwei Geschäftsjahre nötig.'),
                if (alt != null)
                  ScoreTile(
                    title: 'Altman Z-Score ${years.last.label}',
                    value: fmtNum(alt.z, digits: 1),
                    verdict: alt.zone,
                    color: alt.z > 2.99 ? pal.result3 : (alt.z >= 1.81 ? pal.costs[0] : pal.loss),
                    checks: [for (final (t, r, g) in alt.parts) ScoreCheck('$t × ${fmtNum(g, digits: 1)}', null, '${fmtNum(r, digits: 3)} → ${fmtNum(r * g, digits: 2)}')],
                    note: 'Fassung für börsennotierte Industriefirmen; nicht für Banken und Versicherungen. Börsenwert zum aktuellen Kurs.',
                  )
                else
                  Text(noCurrent
                      ? 'Altman Z: kein Umlaufvermögen gemeldet (z. B. Bank/Versicherung) – nicht anwendbar.'
                      : 'Altman Z: es fehlen Posten (Gewinnrücklagen, Verbindlichkeiten oder Börsenwert).'),
              ]),
            ]),
          ),
        ),
      ],
      'BEWERTUNG': [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: withWikiHelp(Text('KGV-Verlauf 5 Jahre', style: theme.textTheme.titleSmall), 'KGV')),
                sourceTag(context, 'Kurs'),
                const SizedBox(width: 3),
                sourceTag(context, src),
              ]),
              const SizedBox(height: 6),
              SizedBox(
                  height: 110,
                  child: pe5.length < 2
                      ? const Center(child: Text('kein KGV (Verlust oder keine Kurse)'))
                      : Sparkline(values: [for (final p in pe5) p.value], color: pal.revenue)),
              Text(
                  pe5.isEmpty
                      ? ''
                      : 'heute ${_x(pe5.last.value)} · Mittel ${_x(widget.view?.peMean5)} · Spanne ${_x(pe5.map((p) => p.value).reduce(min))}–${_x(pe5.map((p) => p.value).reduce(max))}',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        ),
      ],
    };
    final order = normalizeSectionOrder(appStore.settings.figuresOrder);
    return ListView(padding: pagePadding(context, all: 12), children: [
      head,
      for (var i = 0; i < order.length; i++) FigureSection(id: order[i], number: i + 1, children: sections[order[i]]!),
      const SizedBox(height: 8),
      Text(
          'Helle Balken = eigener Wert, abgeleitetes Q4 (Jahr − Q1…Q3) oder an einen Aktiensplit angepasst. '
          'Antippen zeigt den Wert. Beträge in $cur. Abschnitte antippen zum Ein- und Ausklappen.',
          style: theme.textTheme.bodySmall),
      ..._manualLists(context, man),
    ]);
  }

  /// Jüngste Bilanz (Stichtag) aus Jahr oder Quartal.
  Map<String, double> _latestBalance(CompanyFacts f) {
    final all = [...f.years, ...f.quarters].where((p) => p['assets'] != null).toList()..sort((a, b) => a.end.compareTo(b.end));
    return all.isEmpty ? {} : periodValues(all.last);
  }

  /// Vergleich mit dem Vorjahreszeitraum: je Posten Betrag und Veränderung.
  List<Widget> _compare(BuildContext context, IncomeFlow cur, IncomeFlow? prev, String prevLabel, String Function(double) fmt) {
    final theme = Theme.of(context);
    if (prev == null) return [Text('Vorjahr $prevLabel: keine vollständigen Zahlen.', style: theme.textTheme.bodySmall)];
    double signed(FlowNode n) => n.kind == FlowKind.loss ? -n.value : n.value;
    return [
      const SizedBox(height: 6),
      Text('Vergleich mit $prevLabel', style: theme.textTheme.labelLarge),
      Table(
        columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1.2), 2: FlexColumnWidth(1.2), 3: FlexColumnWidth(1)},
        children: [
          for (final n in cur.nodes)
            () {
              final p = prev.node(n.id);
              final a = p == null ? null : signed(p), b = signed(n);
              final ch = a == null || a == 0 ? null : b / a.abs() - 1;
              return TableRow(children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(n.label, style: theme.textTheme.bodySmall)),
                Text(a == null ? '–' : '${a < 0 ? '−' : ''}${fmt(a.abs())}', style: theme.textTheme.bodySmall),
                Text('${b < 0 ? '−' : ''}${fmt(b.abs())}', style: theme.textTheme.bodySmall),
                Text(ch == null ? '–' : '${ch >= 0 ? '+' : ''}${fmtPct(ch)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: ch == null ? null : ((n.kind == FlowKind.cost) == (ch > 0) ? Colors.red.shade400 : Colors.green.shade500))),
              ]);
            }(),
        ],
      ),
    ];
  }

  List<Widget> _manualLists(BuildContext context, CompanyManual? man) {
    final theme = Theme.of(context);
    if (man == null || (man.facts.isEmpty && man.peEstimates.isEmpty)) return const [];
    final est = man.peEstimates.keys.toList()..sort();
    return [
      const SizedBox(height: 12),
      Text('Eigene Werte', style: theme.textTheme.titleSmall),
      for (final x in man.facts)
        ListTile(
          dense: true,
          title: Text('${companyKeyLabels[x.key] ?? x.key} · ${x.q == 0 ? 'FY${x.fy}' : 'Q${x.q} FY${x.fy}'}'),
          subtitle: Text(fmtNum(x.value, digits: 2)),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              man.facts.remove(x);
              await appStore.commit();
            },
          ),
        ),
      for (final y in est)
        ListTile(
          dense: true,
          title: Text('KGV-Schätzung FY$y'),
          subtitle: Text(fmtNum(man.peEstimates[y]!, digits: 1)),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              man.peEstimates.remove(y);
              await appStore.commit();
            },
          ),
        ),
    ];
  }

  Future<void> _addFact(CompanyFacts? f) async {
    const keys = [
      'revenue', 'opIncome', 'netIncome', 'eps', 'ocf', 'capex', 'dps', 'equity', 'assets', 'cash', 'debt', 'sharesOut',
      // ab 0.13.0
      'cogs', 'grossProfit', 'rnd', 'sga', 'tax', 'da', 'divPaid', 'buyback', 'curAssets', 'curLiab', 'retained', 'liabilities',
    ];
    var key = 'revenue';
    var q = 0;
    final fy = TextEditingController(text: '${(f?.lastYear?.fy ?? DateTime.now().year)}');
    final val = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Eigener Wert'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: key,
                decoration: const InputDecoration(labelText: 'Kennzahl'),
                items: [for (final k in keys) DropdownMenuItem(value: k, child: Text(companyKeyLabels[k] ?? k))],
                onChanged: (v) => setD(() => key = v!),
              ),
              TextField(controller: fy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Geschäftsjahr (z. B. 2026)')),
              DropdownButtonFormField<int>(
                value: q,
                decoration: const InputDecoration(labelText: 'Zeitraum'),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('ganzes Geschäftsjahr')),
                  DropdownMenuItem(value: 1, child: Text('Q1')),
                  DropdownMenuItem(value: 2, child: Text('Q2')),
                  DropdownMenuItem(value: 3, child: Text('Q3')),
                  DropdownMenuItem(value: 4, child: Text('Q4')),
                ],
                onChanged: (v) => setD(() => q = v!),
              ),
              TextField(
                  controller: val,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: InputDecoration(
                      labelText: 'Wert in ${f?.currency ?? 'Berichtswährung'}',
                      helperText: 'ganze Zahl, z. B. 130497000000 (keine „Mrd.“); je Aktie z. B. 2,94')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final y = int.tryParse(fy.text.trim());
    final v = parseUserNum(val.text);
    if (y == null || v == null) {
      if (mounted) toast(context, 'Bitte Geschäftsjahr und Wert eintragen.');
      return;
    }
    final man = appStore.companyManualFor(widget.inst.id);
    man.facts.removeWhere((x) => x.fy == y && x.q == q && x.key == key);
    man.facts.add(ManualFact(y, q, key, v));
    await appStore.commit();
  }

  Future<void> _addEstimate() async {
    final fy = TextEditingController(text: '${DateTime.now().year + 1}');
    final val = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('KGV-Schätzung'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: fy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Geschäftsjahr')),
          TextField(
              controller: val,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'KGV', helperText: 'z. B. aus Analystenschätzungen – keine offene Quelle')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true) return;
    final y = int.tryParse(fy.text.trim());
    final v = parseUserNum(val.text);
    if (y == null || v == null) return;
    appStore.companyManualFor(widget.inst.id).peEstimates[y] = v;
    await appStore.commit();
  }

  Future<void> _csv(CompanyFacts f) async {
    const keys = [
      'revenue', 'cogs', 'grossProfit', 'rnd', 'sga', 'sm', 'ga', 'material', 'personnel', 'da', 'opIncome', 'interest', 'tax',
      'netIncome', 'eps', 'ocf', 'capex', 'fcf', 'divPaid', 'buyback', 'debtRepay', 'dps', 'equity', 'assets', 'liabilities',
      'curAssets', 'curLiab', 'goodwill', 'ppe', 'retained', 'cash', 'debt', 'sharesOut', 'shares',
    ];
    final rows = <String>['zeitraum;ende;${keys.join(';')}'];
    for (final p in [...f.years, ...f.quarters]) {
      rows.add([p.label, isoDay(p.end), for (final k in keys) p[k] == null ? '' : '${p[k]}'.replaceAll('.', ',')].join(';'));
    }
    final path = await saveTextFile('geschaeftszahlen-${safeName(widget.inst.name)}.csv', rows.join('\n'));
    if (path != null && mounted) toast(context, 'Gespeichert: $path');
  }
}

String safeName(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

// ---------------------------------------------------------------- Berichte

class _ReportsTab extends StatefulWidget {
  final Instrument inst;
  const _ReportsTab({required this.inst});
  @override
  State<_ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<_ReportsTab> {
  String _filter = 'ALLE'; // ALLE, JAHR, QUARTAL, MELDUNG, EIGEN

  Future<void> _addLink() async {
    final title = TextEditingController();
    final url = TextEditingController();
    final fy = TextEditingController(text: '${DateTime.now().year}');
    var kind = 'GESCHAEFTSBERICHT';
    var savePdf = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Bericht als Link'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: kind,
                decoration: const InputDecoration(labelText: 'Art'),
                items: [for (final e in ownReportKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setD(() => kind = v!),
              ),
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Titel (z. B. Geschäftsbericht 2025)')),
              TextField(controller: fy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Geschäftsjahr')),
              TextField(controller: url, decoration: const InputDecoration(labelText: 'Link (https://…)')),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: savePdf,
                onChanged: (v) => setD(() => savePdf = v ?? false),
                title: const Text('PDF zusätzlich im Datenordner speichern'),
                subtitle: const Text('nur bei einem Link auf eine PDF-Datei; nicht in der Sicherung'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final u = url.text.trim();
    if (!u.startsWith('http')) {
      if (mounted) toast(context, 'Bitte einen http(s)-Link eintragen.');
      return;
    }
    final r = OwnReport(
      id: appStore.newId(),
      kind: kind,
      title: title.text.trim().isEmpty ? (ownReportKinds[kind] ?? 'Bericht') : title.text.trim(),
      fy: int.tryParse(fy.text.trim()) ?? DateTime.now().year,
      date: today(),
      url: u,
    );
    if (savePdf) {
      try {
        r.file = await appStore.downloadReportPdf(widget.inst.id, u, '${r.title} ${r.fy}');
      } catch (e) {
        if (mounted) toast(context, 'PDF nicht gespeichert: $e');
      }
    }
    appStore.companyManualFor(widget.inst.id).reports.add(r);
    await appStore.commit();
  }

  Future<void> _addFile() async {
    try {
      final picked = await pickBinaryFile(['pdf']);
      if (picked == null) return;
      final (bytes, name) = picked;
      final file = await appStore.storeReportPdf(widget.inst.id, name, bytes);
      final base = name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final y = RegExp(r'(20\d\d)').firstMatch(base)?.group(1);
      appStore.companyManualFor(widget.inst.id).reports.add(OwnReport(
            id: appStore.newId(),
            kind: 'GESCHAEFTSBERICHT',
            title: base,
            fy: int.tryParse(y ?? '') ?? DateTime.now().year,
            date: today(),
            file: file,
          ));
      await appStore.commit();
    } catch (e) {
      if (mounted) toast(context, 'Datei nicht übernommen: $e');
    }
  }

  Future<void> _openOwn(OwnReport r) async {
    if (r.file.isNotEmpty) {
      final path = await appStore.reportPath(widget.inst.id, r.file);
      if (!mounted) return;
      if (path == null) {
        toast(context, 'Datei nicht mehr vorhanden.');
      } else if (!await openLocalFile(context, path)) {
        if (!mounted) return;
        // Android: Datei über „Speichern unter“ weitergeben
        final bytes = await File(path).readAsBytes();
        final saved = await saveBytesFile(r.file, bytes);
        if (saved != null && mounted) toast(context, 'Gespeichert: $saved');
      }
      return;
    }
    if (r.url.isNotEmpty) await openUrl(context, r.url);
  }

  Future<void> _settings() async {
    final man = appStore.companyManualFor(widget.inst.id);
    final ir = TextEditingController(text: man.irUrl);
    final lei = TextEditingController(text: man.lei);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Investor Relations und LEI'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: ir, decoration: const InputDecoration(labelText: 'Investor-Relations-Seite (https://…)')),
            TextField(
                controller: lei,
                decoration: InputDecoration(
                    labelText: 'LEI (EU-Firmen, leer = über ISIN suchen)',
                    helperText: appStore.companyLei[widget.inst.id] == null ? null : 'gefunden: ${appStore.companyLei[widget.inst.id]}')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true) return;
    man.irUrl = ir.text.trim();
    man.lei = lei.text.trim().toUpperCase();
    await appStore.commit();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final inst = widget.inst;
        final fs = appStore.companyFilings[inst.id] ?? const <Filing>[];
        final man = appStore.companyManual[inst.id];
        final own = [...?man?.reports]..sort((a, b) => b.date.compareTo(a.date));
        final shownFs = fs.where((f) => switch (_filter) {
              'JAHR' => f.annual,
              'QUARTAL' => f.quarterly,
              'MELDUNG' => f.event,
              'EIGEN' => false,
              _ => !f.event,
            });
        final showOwn = _filter == 'ALLE' || _filter == 'EIGEN';
        return ListView(padding: pagePadding(context, all: 12), children: [
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (k, l) in [
              ('ALLE', 'Berichte'),
              ('JAHR', 'Geschäftsberichte'),
              ('QUARTAL', 'Quartalsberichte'),
              ('MELDUNG', '8-K-Meldungen'),
              ('EIGEN', 'eigene'),
            ])
              ChoiceChip(label: Text(l), selected: _filter == k, onSelected: (_) => setState(() => _filter = k)),
            const SizedBox(width: 6),
            OutlinedButton.icon(icon: const Icon(Icons.link), label: const Text('Link'), onPressed: _addLink),
            OutlinedButton.icon(icon: const Icon(Icons.picture_as_pdf), label: const Text('PDF-Datei'), onPressed: _addFile),
            if (man?.irUrl.isNotEmpty ?? false)
              TextButton.icon(icon: const Icon(Icons.open_in_new), label: const Text('IR-Seite'), onPressed: () => openUrl(context, man!.irUrl)),
            IconButton(tooltip: 'IR-Seite und LEI', icon: const Icon(Icons.settings_outlined), onPressed: _settings),
          ]),
          const SizedBox(height: 8),
          if (fs.isEmpty && own.isEmpty)
            Text('Noch keine Berichte – oben rechts „Laden“ (SEC/ESEF) oder eigene Links und PDF-Dateien hinzufügen.',
                style: theme.textTheme.bodyMedium),
          if (showOwn)
            for (final r in own)
              ListTile(
                dense: true,
                leading: Icon(r.file.isNotEmpty ? Icons.picture_as_pdf : Icons.link, color: Colors.orange.shade400),
                title: Text('${r.title} · FY${r.fy}'),
                subtitle: Text('${ownReportKinds[r.kind] ?? r.kind} · eigener Eintrag ${deDay(r.date)}'
                    '${r.file.isNotEmpty ? ' · PDF gespeichert' : ''}'),
                onTap: () => _openOwn(r),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirm(context, 'Eintrag löschen?', r.title)) return;
                    if (r.file.isNotEmpty) {
                      final p = await appStore.reportPath(inst.id, r.file);
                      if (p != null) {
                        try {
                          File(p).deleteSync();
                        } catch (_) {}
                      }
                    }
                    man!.reports.remove(r);
                    await appStore.commit();
                  },
                ),
              ),
          for (final f in shownFs)
            ListTile(
              dense: true,
              leading: Icon(f.event ? Icons.campaign_outlined : (f.annual ? Icons.menu_book : Icons.description_outlined)),
              title: Text(f.event
                  ? '${f.form}: ${describe8k(f.items)}'
                  : '${f.form}${f.period == null ? '' : ' · Zeitraum bis ${deDay(f.period!)}'}'),
              subtitle: Text('eingereicht ${deDay(f.filed)}${f.description.isEmpty || f.event ? '' : ' · ${f.description}'}'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => openUrl(context, f.url),
            ),
          const SizedBox(height: 8),
          Text(
              'US-Firmen: Liste der SEC (10-K Geschäftsbericht, 10-Q Quartalsbericht, 8-K Meldung) für '
              '${appStore.settings.companyYears == 0 ? 'alle verfügbaren' : 'die letzten ${appStore.settings.companyYears}'} Jahre. '
              'EU-Firmen: ESEF-Jahresberichte, soweit filings.xbrl.org sie führt. Gespeicherte PDF-Dateien liegen im '
              'Datenordner unter „berichte“ und sind nicht Teil der Sicherung.',
              style: theme.textTheme.bodySmall),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- Nachrichten

class _NewsTab extends StatelessWidget {
  final Instrument inst;
  const _NewsTab({required this.inst});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final items = <(DateTime, String, String, String, bool)>[
          for (final n in appStore.news)
            if (n.instrumentIds.contains(inst.id)) (n.published, n.title, n.source, n.link, false),
          for (final f in appStore.companyFilings[inst.id] ?? const <Filing>[])
            if (f.event) (f.filed, 'SEC-Meldung (${f.form}): ${describe8k(f.items)}', 'SEC', f.url, true),
          for (final f in appStore.companyFilings[inst.id] ?? const <Filing>[])
            if ((f.annual || f.quarterly) && DateTime.now().difference(f.filed).inDays <= 120)
              (f.filed, 'Neuer Bericht: ${f.form}${f.period == null ? '' : ' (bis ${deDay(f.period!)})'}', 'HeimTicker', f.url, true),
        ]..sort((a, b) => b.$1.compareTo(a.$1));
        if (items.isEmpty) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Keine Nachrichten – unter „Nachrichten“ aktualisieren bzw. oben „Laden“ für SEC-Meldungen.')));
        }
        return ListView(padding: pagePadding(context, all: 12), children: [
          for (final (d, t, s, l, sec) in items.take(150))
            ListTile(
              dense: true,
              leading: Icon(sec ? Icons.account_balance : Icons.article_outlined, size: 20),
              title: Text(t),
              subtitle: Text('$s · ${deDay(d)}'),
              onTap: () => openUrl(context, l),
            ),
          Text('Nachrichtenquellen wie unter „Nachrichten“, dazu SEC-Meldungen (8-K) und neue Berichte.',
              style: theme.textTheme.bodySmall),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- Bewertung

class _RatingTab extends StatelessWidget {
  final Instrument inst;
  final CompanyView? view;
  const _RatingTab({required this.inst, required this.view});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rs = view?.rating ?? const <RatingItem>[];
    final nG = rs.where((x) => x.level == 'G').length;
    final nY = rs.where((x) => x.level == 'Y').length;
    final nR = rs.where((x) => x.level == 'R').length;
    return ListView(padding: pagePadding(context, all: 12), children: [
      Row(children: [
        Text('Gesamtbewertung', style: theme.textTheme.titleMedium),
        const SizedBox(width: 10),
        Text('$nG grün · $nY gelb · $nR rot', style: theme.textTheme.bodySmall),
        const Spacer(),
        TextButton.icon(
            icon: const Icon(Icons.help_outline, size: 18),
            label: const Text('Regeln'),
            onPressed: () => openWiki(context, 'ampel-firmen')),
      ]),
      const SizedBox(height: 6),
      for (final it in rs)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(
            leading: _dot(context, it.level, size: 16),
            title: Text(it.label),
            subtitle: Text(it.text),
          ),
        ),
      const SizedBox(height: 8),
      Text(
          'Datenbasis: Geschäftszahlen ${view?.facts?.source ?? '–'} (TTM bzw. letztes Geschäftsjahr), Kurs Yahoo; Trend aus '
          '200-Tage-Linie und RSI. Grau = keine Daten. $_disclaimer',
          style: theme.textTheme.bodySmall),
    ]);
  }
}
