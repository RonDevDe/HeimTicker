// Analysen › Vergleich (ab 0.4.0): Vergleichsgruppen wie „KI-Aktien“ mit 2–8 Werten,
// verglichen untereinander, als gleichgewichtete Gruppe und mit dem Vergleichsindex.

import 'package:flutter/material.dart';


import '../core/analysis.dart';
import '../core/lists.dart';
import '../core/models.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import 'analysis_charts.dart';
import 'analysis_page.dart';
import 'common.dart';
import 'widget_editor.dart';
import 'chart_period.dart';
import 'files.dart';
import 'themes.dart';

/// Vergleichsarten (ab 0.5.1).
const compareModes = {
  'START100': 'Start = 100',
  'PROZENT': 'Prozent',
  'LOG': 'Log',
  'PREIS': 'Preis',
  'EINZELN': 'Einzeln',
};
const compareMaxLines = 8; // mehr Linien → automatisch „Einzeln“

class ComparisonAnalysis extends StatefulWidget {
  final String? listId; // ab 0.5.1: auch Bestand/Favoriten vergleichen
  final String initialRange;
  const ComparisonAnalysis({super.key, this.listId, this.initialRange = '1J'});
  @override
  State<ComparisonAnalysis> createState() => _ComparisonAnalysisState();
}

class _ComparisonAnalysisState extends State<ComparisonAnalysis> {

  String? _groupId;
  late String _range = widgetRangeLabels.containsKey(widget.initialRange) ? widget.initialRange : '1J';
  bool _loading = false;
  String? _mode; // null = automatisch
  int? _highlight;

  @override
  void initState() {
    super.initState();
    _groupId = widget.listId;
  }

  /// Liste als Vergleichsgruppe (feste Listen nur mit Kursreihe).
  CompareGroup? _resolve(String? id) {
    if (id != null && isFixedList(id)) {
      final ms = listMembers(appStore, id).where((i) => appStore.analysisSeries(i).length >= 2);
      return CompareGroup(id: id, name: listName(appStore, id), instrumentIds: [for (final i in ms) i.id]);
    }
    return appStore.groupById(id ?? '') ?? (appStore.compareGroups.isEmpty ? null : appStore.compareGroups.first);
  }

  Future<void> _edit({CompareGroup? existing, bool kiTemplate = false}) async {
    final res = await showDialog<CompareGroup>(
      context: context,
      builder: (_) => CompareGroupDialog(existing: existing, kiTemplate: kiTemplate),
    );
    if (res == null) return;
    if (existing == null) appStore.compareGroups.add(res);
    setState(() {
      _groupId = res.id;
      _loading = true;
    });
    final missing = [
      for (final id in res.instrumentIds)
        if (appStore.instruments[id] != null && (appStore.series[id]?.isEmpty ?? true)) appStore.instruments[id]!
    ];
    final err = await appStore.refreshInstruments(missing);
    if (!mounted) return;
    setState(() => _loading = false);
    if (err != null) toast(context, 'Nicht alle Kurse geladen:\n$err');
  }

  Future<void> _delete(CompareGroup g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Liste „${g.name}“ löschen?'),
        content: const Text('Die Positionen selbst bleiben erhalten.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    appStore.compareGroups.remove(g);
    appStore.tiles.removeWhere((t) => t.type == 'VERGLEICH' && t.instrumentId == g.id);
    _groupId = null;
    await appStore.commit();
  }

  Future<void> _importCsv() async {
    try {
      final text = await pickTextFile(['csv', 'txt']);
      if (text == null) return;
      final msg = appStore.importListsCsv(text);
      await appStore.commit();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Listen importiert'),
          content: SingleChildScrollView(child: Text(msg)),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    } catch (e) {
      if (mounted) toast(context, 'Import fehlgeschlagen: $e');
    }
  }

  Future<void> _exportCsv() async {
    try {
      final p = await saveTextFile('listen_${isoDay(today())}.csv', appStore.exportListsCsv());
      if (mounted && p != null) toast(context, 'Gespeichert: $p');
    } catch (e) {
      if (mounted) toast(context, 'Export fehlgeschlagen: $e');
    }
  }

  Future<void> _addTile(CompareGroup g) => openWidgetEditor(context, preset: TileConfig(
      id: appStore.newId(), type: 'VERGLEICH', instrumentId: g.id,
      range: _range, size: 'L', cells: '4x3'));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final groups = appStore.compareGroups;
        final toolbar = Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          DropdownButton<String>(
            value: _resolve(_groupId)?.id ?? listFavoriten,
            items: [for (final (id, name) in allLists(appStore)) DropdownMenuItem(value: id, child: Text(name))],
            onChanged: (v) => setState(() {
              _groupId = v;
              _highlight = null;
            }),
          ),
          FilledButton.tonalIcon(
              icon: const Icon(Icons.add), label: const Text('Neue Liste'), onPressed: () => _edit()),
          OutlinedButton.icon(
            icon: const Icon(Icons.memory),
            label: const Text('Vorlage KI-Aktien'),
            onPressed: () => _edit(kiTemplate: true),
          ),
          IconButton(tooltip: 'Listen importieren (CSV)', icon: const Icon(Icons.file_download_outlined), onPressed: _importCsv),
          if (groups.isNotEmpty)
            IconButton(tooltip: 'Listen exportieren (CSV)', icon: const Icon(Icons.file_upload_outlined), onPressed: _exportCsv),
        ]);
        if (groups.isEmpty && !isFixedList(_groupId ?? '')) {
          return ListView(padding: pagePadding(context), children: [
            toolbar,
            const SizedBox(height: 24),
            const Text('Eine Liste fasst Werte zusammen, z. B. „KI-Aktien“. '
                'Sie werden auf 100 normiert verglichen – einzeln, als gleichgewichtete Gruppe und gegen den '
                'Vergleichsindex. Die Werte müssen nicht im Bestand sein.'),
          ]);
        }
        final g = _resolve(_groupId)!;
        final own = !isFixedList(g.id);
        final now = today();
        final from = rangeStart(_range, now);
        final cd = compareData(appStore, g, from);
        final bench = benchmarkLabels[appStore.benchmarkSymbol] ?? appStore.benchmarkSymbol;
        final colors = [for (var i = 0; i < cd.members.length; i++) hexColor(compareColors[i % compareColors.length], Colors.grey)];
        final yearAgo = DateTime.utc(now.year - 1, now.month, now.day);

        // Kennzahlen je Zeile (Mitglieder, Gruppe, Index).
        // ab 0.9.0: unvollständige Reihen (kürzere Kurshistorie als der Zeitraum) ohne Rendite/p. a./Rückgang
        DataRow row(String name, List<PricePoint> norm, List<PricePoint>? raw,
            {Color? color, Instrument? inst, bool complete = true}) {
          final perf = !complete || norm.length < 2 ? null : norm.last.value / 100 - 1;
          final vals = norm.map((p) => p.value).toList();
          final vol = raw == null
              ? volatility(norm.where((p) => !p.date.isBefore(yearAgo)).map((p) => p.value).toList())
              : volatility(raw.where((p) => !p.date.isBefore(yearAgo)).map((p) => p.value).toList());
          double? b, c;
          final src = raw ?? norm;
          if (appStore.benchmark.isNotEmpty && src.isNotEmpty) {
            final wr = weeklyReturns([src, appStore.benchmark], yearAgo, now);
            if (wr[0].length >= 8) {
              b = beta(wr[0], wr[1]);
              c = correlation(wr[0], wr[1]);
            }
          }
          TechSignal? sig;
          double? r, d200;
          if (raw != null && raw.length >= 60) {
            final closes = raw.map((p) => p.value).toList();
            sig = technicalSignal(closes);
            r = rsi(closes).last;
            final s200 = sma(closes, 200).last;
            if (s200 != null && s200 != 0) d200 = closes.last / s200 - 1;
          }
          Text numText(double? v, {int digits = 2}) => Text(v == null ? '–' : fmtNum(v, digits: digits));
          return DataRow(cells: [
            DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, color: color ?? Colors.transparent),
              const SizedBox(width: 6),
              Text(complete ? name : '$name ¹'),
            ])),
            DataCell(Text(fmtPct(perf), style: TextStyle(color: changeColor(context, perf == null ? null : perf >= 0)))),
            DataCell(Text(complete ? fmtPct(annualized(norm)) : '–')),
            DataCell(Text(vol == null ? '–' : '${fmtNum(vol * 100, digits: 1)} %')),
            DataCell(Text(!complete || vals.isEmpty ? '–' : fmtPct(maxDrawdown(vals).max))),
            DataCell(numText(b)),
            DataCell(numText(c)),
            DataCell(numText(r, digits: 0)),
            DataCell(Text(fmtPct(d200))),
            DataCell(Text(sig == null ? '–' : verdictLabels[sig.verdict]!,
                style: TextStyle(
                    color: changeColor(
                        context, sig == null || sig.verdict == 'NEUTRAL' || sig.verdict == 'ZU_WENIG_DATEN' ? null : sig.verdict == 'KAUFEN')))),
            DataCell(inst == null
                ? const SizedBox()
                : IconButton(
                    tooltip: 'Einzelwert-Analyse',
                    icon: const Icon(Icons.insights, size: 18),
                    onPressed: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => AnalysisPage(instrumentId: inst.id, standalone: true))),
                  )),
          ]);
        }

        final members = cd.members;
        final mode = _mode ?? (members.length > compareMaxLines ? 'EINZELN' : 'START100');
        List<PricePoint> conv(List<PricePoint> norm) => switch (mode) {
              'PROZENT' => [for (final p in norm) PricePoint(p.date, p.value - 100)],
              _ => norm,
            };
        List<PricePoint> rawSeries(Instrument m) =>
            appStore.analysisSeries(m).where((p) => cd.start == null || !p.date.isBefore(cd.start!)).toList();
        // ab 0.9.0: jüngere Werte beginnen später (Start = 100 bzw. 0 % am ersten eigenen Kurs, Preis mit echtem Wert)
        String lineName(int i) => cd.isComplete(i) || cd.normalized[i].isEmpty
            ? members[i].name
            : '${members[i].name} (ab ${deDay(cd.normalized[i].first.date)})';
        String hover(int i) {
          final m = members[i];
          return compactSeriesName(m.name, m.symbol.trim().isNotEmpty ? m.symbol : m.isin.isNotEmpty ? m.isin : m.id);
        }
        final chartLines = mode == 'PREIS'
            ? [for (var i = 0; i < members.length; i++) ChartLine(lineName(i), colors[i], rawSeries(members[i]), hoverLabel: hover(i))]
            : [
                for (var i = 0; i < members.length; i++)
                  if (cd.normalized[i].isNotEmpty) ChartLine(lineName(i), colors[i], conv(cd.normalized[i]), hoverLabel: hover(i)),
                if (cd.group.isNotEmpty) ChartLine('${g.name} (gleichgewichtet)', hexColor(colorGroup, Colors.blue), conv(cd.group)),
                if (cd.bench.isNotEmpty) ChartLine(bench, hexColor(colorBench, Colors.orange), conv(cd.bench)),
              ];
        final corrSeries = [...members.map(appStore.analysisSeries), if (appStore.benchmark.isNotEmpty) appStore.benchmark];
        final corrLabels = [...members.map((m) => m.name), if (appStore.benchmark.isNotEmpty) bench];

        return ListView(padding: pagePadding(context), children: [
          toolbar,
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ChartPeriod(value: _range, onChanged: (v) => setState(() => _range = v)),
            if (own) IconButton(tooltip: 'Liste bearbeiten', icon: const Icon(Icons.edit), onPressed: () => _edit(existing: g)),
            if (own) IconButton(tooltip: 'Liste löschen', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(g)),
            if (own) IconButton(
                tooltip: 'Als Kachel anlegen',
                icon: const Icon(Icons.dashboard_customize_outlined),
                onPressed: () => _addTile(g)),
            if (_loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [for (final e in compareModes.entries) ButtonSegment(value: e.key, label: Text(e.value))],
              selected: {mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            if (_mode == null && members.length > compareMaxLines)
              Text('mehr als $compareMaxLines Werte → automatisch „Einzeln“', style: theme.textTheme.bodySmall),
          ]),
          const SizedBox(height: 8),
          Text(
              '${g.name} gegen $bench – ${switch (mode) {
                'PROZENT' => 'Veränderung in %',
                'LOG' => 'Start = 100, logarithmisch',
                'PREIS' => 'Kurs in € (nur zur Kontrolle, verschiedene Größenordnungen)',
                'EINZELN' => 'je Wert ein eigener Chart, Start = 100',
                _ => 'Start = 100',
              }}'
              '${cd.start == null ? '' : ' ab ${deDay(cd.start!)}'}',
              style: theme.textTheme.titleMedium),
          if (cd.start != null && cd.start!.isAfter(from.add(const Duration(days: 7))))
            Text('Späterer Start, weil für keinen Wert so lange Kurse vorliegen.', style: theme.textTheme.bodySmall),
          if (cd.incomplete.isNotEmpty)
            Text(
                '¹ Vollständige Daten nicht verfügbar: '
                '${cd.incomplete.map((i) => '${members[i].name} (Kurse ab ${deDay(cd.normalized[i].first.date)})').join(', ')}. '
                'Die Linie beginnt später – bei 100 bzw. 0 % am ersten eigenen Kurs, als Kurs mit dem echten Wert. '
                'Nicht in der gleichgewichteten Gruppe enthalten; Rendite und p. a. für den Zeitraum entfallen.',
                style: theme.textTheme.bodySmall?.copyWith(color: htColors(context)?.warn)),
          const SizedBox(height: 8),
          if (mode == 'EINZELN')
            LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth >= 900 ? (c.maxWidth - 24) / 3 : (c.maxWidth >= 560 ? (c.maxWidth - 12) / 2 : c.maxWidth);
              return Wrap(spacing: 12, runSpacing: 12, children: [
                for (var i = 0; i < members.length; i++)
                  SizedBox(
                    width: w,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                          cd.isComplete(i)
                              ? '${members[i].name}  ${fmtPct(cd.normalized[i].length < 2 ? null : cd.normalized[i].last.value / 100 - 1)}'
                              : '${members[i].name} ¹ – vollständige Daten nicht verfügbar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall),
                      DateLineChart(showLegend: false, height: 140, hoverUnit: ' Pkt.', lines: [
                        if (cd.bench.isNotEmpty) ChartLine(bench, hexColor(colorBench, Colors.orange).withAlpha(140), cd.bench),
                        if (cd.normalized[i].isNotEmpty) ChartLine(members[i].name, colors[i], cd.normalized[i], hoverLabel: hover(i)),
                      ]),
                    ]),
                  ),
              ]);
            })
          else
            DateLineChart(
              lines: chartLines,
              height: 300,
              log: mode == 'LOG',
              hoverUnit: mode == 'PROZENT' ? ' %' : mode == 'PREIS' ? ' €' : ' Pkt.',
              yLabel: mode == 'PROZENT' ? (v) => '${v >= 0 ? '+' : ''}${fmtNum(v, digits: 0)} %' : null,
              highlight: _highlight,
              onLegendTap: (k) => setState(() => _highlight = k),
            ),
          if (mode != 'EINZELN')
            Text('Tipp: Legende antippen hebt eine Linie hervor.', style: theme.textTheme.bodySmall),
          if (appStore.benchmark.isEmpty)
            Text('Vergleichsindex noch nicht geladen – „Kurse aktualisieren“.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          Text('Kennzahlen $_range (Volatilität, Beta, Korrelation: 1 Jahr)', style: theme.textTheme.titleMedium),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 18,
              headingRowHeight: 40,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 44,
              columns: const [
                DataColumn(label: Text('Wert')),
                DataColumn(label: Text('Rendite'), numeric: true),
                DataColumn(label: Text('p. a.'), numeric: true),
                DataColumn(label: Text('Volatilität'), numeric: true),
                DataColumn(label: Text('Max. Rückgang'), numeric: true),
                DataColumn(label: Text('Beta'), numeric: true),
                DataColumn(label: Text('Korr. Index'), numeric: true),
                DataColumn(label: Text('RSI'), numeric: true),
                DataColumn(label: Text('Abst. 200 T.'), numeric: true),
                DataColumn(label: Text('Ampel')),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (var i = 0; i < members.length; i++)
                  row(members[i].name, cd.normalized[i], appStore.analysisSeries(members[i]),
                      color: colors[i], inst: members[i], complete: cd.isComplete(i)),
                row('${g.name} (gleichgewichtet)', cd.group, null, color: hexColor(colorGroup, Colors.blue)),
                if (cd.bench.isNotEmpty) row(bench, cd.bench, appStore.benchmark, color: hexColor(colorBench, Colors.orange)),
              ],
            ),
          ),
          if (members.length >= 2) ...[
            const SizedBox(height: 16),
            Text('Korrelation (Wochenrenditen, 1 Jahr)', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            CorrelationTable(labels: corrLabels, m: correlationMatrix(corrSeries, yearAgo, now)),
          ],
          const SizedBox(height: 12),
          Text('Gleichgewichtet: zu Beginn jeder Wert mit gleichem Betrag, danach gehalten (kein Umschichten). '
              'Kurse in EUR umgerechnet. Mechanische Auswertung – keine Anlageberatung.',
              style: theme.textTheme.bodySmall),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------------- Gruppe bearbeiten

class CompareGroupDialog extends StatefulWidget {
  final CompareGroup? existing;
  final bool kiTemplate;
  const CompareGroupDialog({super.key, this.existing, this.kiTemplate = false});
  @override
  State<CompareGroupDialog> createState() => _CompareGroupDialogState();
}

class _CompareGroupDialogState extends State<CompareGroupDialog> {
  late final TextEditingController _name;
  final _symbol = TextEditingController(), _symName = TextEditingController();
  late final List<String> _selected;
  final List<(String, String)> _newSymbols = []; // (Name, Symbol), werden beim Speichern angelegt
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? (widget.kiTemplate ? 'KI-Aktien' : ''));
    _selected = [...?e?.instrumentIds];
    if (widget.kiTemplate) {
      for (final (name, sym) in compareTemplateKi) {
        final existing = appStore.instruments.values
            .where((i) => i.symbol.trim().toUpperCase() == sym)
            .map((i) => i.id)
            .firstOrNull;
        if (existing != null) {
          _selected.add(existing);
        } else {
          _newSymbols.add((name, sym));
        }
      }
    }
  }

  int get _count => _selected.length + _newSymbols.length;

  void _addSymbol() {
    final sym = _symbol.text.trim().toUpperCase();
    if (sym.isEmpty) return;
    final existing = appStore.instruments.values.where((i) => i.symbol.trim().toUpperCase() == sym).firstOrNull;
    setState(() {
      if (existing != null) {
        if (!_selected.contains(existing.id)) _selected.add(existing.id);
      } else if (!_newSymbols.any((e) => e.$2 == sym)) {
        _newSymbols.add((_symName.text.trim().isEmpty ? sym : _symName.text.trim(), sym));
      }
      _symbol.clear();
      _symName.clear();
    });
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Bitte einen Namen eingeben.');
      return;
    }
    if (_count < compareGroupMin || _count > compareGroupMax) {
      setState(() => _error = 'Bitte $compareGroupMin bis $compareGroupMax Werte wählen.');
      return;
    }
    final ids = [..._selected];
    for (final (name, sym) in _newSymbols) {
      ids.add(appStore.instrumentForSymbol(sym, name).id);
    }
    final g = widget.existing ?? CompareGroup(id: appStore.newId(), name: '');
    g.name = _name.text.trim();
    g.instrumentIds = ids;
    Navigator.pop(context, g);
  }

  @override
  Widget build(BuildContext context) {
    final candidates = appStore.instruments.values
        .where((i) => (i.valuation == 'KURS' && i.symbol.isNotEmpty) || i.valuation == 'METALL')
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return AlertDialog(
      title: Text(widget.existing == null ? 'Liste anlegen' : 'Liste bearbeiten'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name, z. B. KI-Aktien')),
            const SizedBox(height: 12),
            Text('Werte ($_count, höchstens $compareGroupMax)', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final i in candidates)
                FilterChip(
                  label: Text(i.name),
                  selected: _selected.contains(i.id),
                  onSelected: (v) => setState(() => v ? _selected.add(i.id) : _selected.remove(i.id)),
                ),
              for (final e in _newSymbols)
                InputChip(
                  label: Text('${e.$1} (${e.$2}) – neu'),
                  selected: true,
                  onDeleted: () => setState(() => _newSymbols.remove(e)),
                ),
            ]),
            const SizedBox(height: 12),
            Text('Weiteren Wert über das Yahoo-Symbol hinzufügen', style: Theme.of(context).textTheme.titleSmall),
            Row(children: [
              Expanded(
                  flex: 2,
                  child: TextField(
                      controller: _symbol,
                      decoration: const InputDecoration(labelText: 'Symbol', hintText: 'z. B. NVDA, SAP.DE'),
                      onSubmitted: (_) => _addSymbol())),
              const SizedBox(width: 8),
              Expanded(
                  flex: 3,
                  child: TextField(controller: _symName, decoration: const InputDecoration(labelText: 'Name (optional)'))),
              IconButton(tooltip: 'Hinzufügen', icon: const Icon(Icons.add_circle_outline), onPressed: _addSymbol),
            ]),
            const SizedBox(height: 8),
            Text(
                'Neue Werte werden als Position ohne Bestand angelegt und unter „Bestand“ nicht mitgezählt. '
                '${widget.kiTemplate ? 'Die Vorlage ist ein Beispiel verbreiteter KI-Werte, keine Empfehlung.' : ''}',
                style: Theme.of(context).textTheme.bodySmall),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
