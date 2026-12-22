// Reiter „Berichte“ (ab 0.5.1): Beschaffungsbericht, Portfolio-Entwicklung (Jahr, 10 Jahre, Max, frei),
// Bestandsliste und Verkaufsbericht – mit Vorschau, PDF und CSV.

import 'package:flutter/material.dart';

import '../core/lists.dart';
import '../core/models.dart';
import '../core/report_doc.dart';
import '../core/reports.dart';
import '../core/store.dart';
import 'common.dart';
import 'files.dart';
import 'report_pdf.dart';
import 'wiki_page.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _kind = 'ENTWICKLUNG';
  String _period = 'JAHR';
  int _year = today().year;
  DateTime _from = DateTime.utc(today().year, 1, 1);
  DateTime _to = today();
  String _scope = 'ALLE'; // ALLE, BESTAND, LISTE:<id>, KAT:<name>
  bool _busy = false;

  bool Function(Instrument)? _filter() {
    if (_scope == 'ALLE') return null;
    if (_scope == 'BESTAND') return (i) => appStore.quantityOf(i.id).abs() > 1e-12;
    if (_scope.startsWith('LISTE:')) {
      final ids = {for (final i in listMembers(appStore, _scope.substring(6))) i.id};
      return (i) => ids.contains(i.id);
    }
    if (_scope.startsWith('KAT:')) {
      final k = _scope.substring(4);
      return (i) => assetClassOf(i) == k;
    }
    return null;
  }

  String _scopeLabel() {
    if (_scope == 'ALLE') return 'alle Positionen';
    if (_scope == 'BESTAND') return 'nur aktueller Bestand';
    if (_scope.startsWith('LISTE:')) return 'Liste „${listName(appStore, _scope.substring(6))}“';
    return 'Kategorie „${_scope.substring(4)}“';
  }

  String _basisNote() {
    final b = metalBasisLabels[appStore.settings.metalBasis] ?? appStore.settings.metalBasis;
    return 'Börsenwerte zum Schlusskurs in EUR, Edelmetalle zum $b'
        '${appStore.settings.metalBasis == 'ANKAUF' ? ' des Händlers (was beim Verkauf gezahlt würde)' : ''}.';
  }

  (double?, String) _price(Instrument i, DateTime t) {
    final r = appStore.priceOn(i, t);
    final basis = i.valuation == 'METALL'
        ? (metalBasisLabels[appStore.settings.metalBasis] ?? '')
        : (i.valuation == 'KURS' ? 'Schlusskurs' : (methodLabels[r.method] ?? r.method));
    return (r.price, r.method == 'FEHLT' ? 'kein Kurs' : basis);
  }

  ReportPeriod _periodObj() {
    final txs = appStore.sortedTxns;
    return periodFor(_period, today(),
        year: _year, from: _from, to: _to, firstTxn: txs.isEmpty ? null : txs.first.date);
  }

  ReportDoc _build() {
    final p = _kind == 'BESTAND' ? ReportPeriod('MAX', DateTime.utc(1900), today(), 'Stichtag') : _periodObj();
    final filter = _filter();
    if (_kind == 'BESCHAFFUNG') {
      final r = procurementReport(
          instruments: appStore.instruments, txsSorted: appStore.sortedTxns, period: p, category: assetClassOf, include: filter);
      return procurementDoc(r, appStore.instruments, assetClassOf, _scopeLabel());
    }
    final dev = developmentReport(
      instruments: appStore.instruments,
      txsSorted: appStore.sortedTxns,
      period: p,
      price: _price,
      category: assetClassOf,
      include: filter,
    );
    return switch (_kind) {
      'BESTAND' => holdingsDoc(dev, today(), _scopeLabel(), _basisNote()),
      'VERKAEUFE' => salesDoc(dev, _scopeLabel()),
      _ => developmentDoc(dev, _scopeLabel(), _basisNote()),
    };
  }

  (ReportDoc?, String?) _tryBuild() {
    try {
      return (_build(), null);
    } catch (e) {
      return (null, '$e');
    }
  }

  Future<void> _savePdf(ReportDoc d) async {
    setState(() => _busy = true);
    try {
      final bytes = await reportPdf(d);
      final path = await saveBytesFile('${d.fileStem}.pdf', bytes);
      if (path != null && mounted) toast(context, 'PDF gespeichert: $path');
    } catch (e) {
      if (mounted) toast(context, 'PDF fehlgeschlagen: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveCsv(ReportDoc d) async {
    try {
      final path = await saveTextFile('${d.fileStem}.csv', reportCsv(d));
      if (path != null && mounted) toast(context, 'CSV gespeichert: $path');
    } catch (e) {
      if (mounted) toast(context, 'CSV fehlgeschlagen: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final (doc, error) = _tryBuild();
        return LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1000;
          final controls = _controls(context, doc);
          final preview = doc == null
              ? Padding(padding: const EdgeInsets.all(16), child: Text('Bericht nicht möglich: $error'))
              : ReportView(doc: doc);
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 360, child: ListView(padding: pagePadding(context), children: controls)),
              const VerticalDivider(width: 1),
              Expanded(child: SingleChildScrollView(padding: pagePadding(context), child: preview)),
            ]);
          }
          return ListView(padding: pagePadding(context), children: [...controls, const Divider(height: 32), preview]);
        });
      },
    );
  }

  List<Widget> _controls(BuildContext context, ReportDoc? doc) {
    final theme = Theme.of(context);
    final head = theme.textTheme.titleSmall;
    final years = {
      today().year,
      for (final t in appStore.transactions) t.date.year,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final cats = {for (final i in appStore.instruments.values) assetClassOf(i)}.toList()..sort();
    return [
      for (final e in reportKinds.entries)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          color: _kind == e.key ? theme.colorScheme.primary.withAlpha(40) : null,
          child: ListTile(
            leading: Icon(switch (e.key) {
              'BESCHAFFUNG' => Icons.shopping_bag_outlined,
              'BESTAND' => Icons.inventory_2_outlined,
              'VERKAEUFE' => Icons.sell_outlined,
              _ => Icons.trending_up,
            }),
            title: Text(e.value.$1),
            subtitle: Text(e.value.$2),
            selected: _kind == e.key,
            onTap: () => setState(() => _kind = e.key),
          ),
        ),
      const SizedBox(height: 8),
      if (_kind != 'BESTAND') ...[
        Text('Zeitraum', style: head),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final e in const {'JAHR': 'Jahr', 'ZEHN': '10 Jahre', 'MAX': 'seit Beginn', 'FREI': 'frei'}.entries)
            ChoiceChip(label: Text(e.value), selected: _period == e.key, onSelected: (_) => setState(() => _period = e.key)),
        ]),
        if (_period == 'JAHR') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: years.contains(_year) ? _year : years.first,
            decoration: const InputDecoration(labelText: 'Jahr'),
            items: [
              for (final y in years) DropdownMenuItem(value: y, child: Text(y == today().year ? '$y (bis heute)' : '$y')),
            ],
            onChanged: (v) => setState(() => _year = v!),
          ),
        ],
        if (_period == 'FREI') ...[
          const SizedBox(height: 8),
          DateField(label: 'von', value: _from, onChanged: (d) => setState(() => _from = d)),
          const SizedBox(height: 8),
          DateField(label: 'bis', value: _to, onChanged: (d) => setState(() => _to = d)),
        ],
        const SizedBox(height: 12),
      ],
      DropdownButtonFormField<String>(
        value: _scope,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Umfang'),
        items: [
          const DropdownMenuItem(value: 'ALLE', child: Text('Alle Positionen')),
          const DropdownMenuItem(value: 'BESTAND', child: Text('Nur aktueller Bestand')),
          for (final g in appStore.compareGroups) DropdownMenuItem(value: 'LISTE:${g.id}', child: Text('Liste: ${g.name}')),
          for (final k in cats) DropdownMenuItem(value: 'KAT:$k', child: Text('Kategorie: $k')),
        ],
        onChanged: (v) => setState(() => _scope = v!),
      ),
      const SizedBox(height: 8),
      Text('Bewertung „wenn heute verkauft“: ${_basisNote()} Änderbar unter Einstellungen › Bewertung von Gold- und Silberprodukten.',
          style: theme.textTheme.bodySmall),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('Als PDF speichern'),
          onPressed: doc == null || _busy ? null : () => _savePdf(doc!),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.table_view_outlined),
          label: const Text('Tabelle (CSV)'),
          onPressed: doc == null ? null : () => _saveCsv(doc!),
        ),
      ]),
      const SizedBox(height: 6),
      Text('PDF im Format A4 hoch mit Seitenzahlen und Erstellungsdatum; drucken über den PDF-Betrachter.',
          style: theme.textTheme.bodySmall),
    ];
  }
}

/// Bildschirmvorschau eines Berichts.
class ReportView extends StatelessWidget {
  final ReportDoc doc;
  const ReportView({super.key, required this.doc});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Color tone(bool? up, bool muted) =>
        muted ? theme.colorScheme.onSurfaceVariant.withAlpha(150) : (up == null ? theme.colorScheme.onSurface : changeColor(context, up));
    Widget kpi(Kpi k) => Container(
          width: 168,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurface.withAlpha(12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            withWikiHelp(Text(k.label, style: theme.textTheme.labelSmall), k.label),
            Text(k.value, style: theme.textTheme.titleLarge?.copyWith(color: tone(k.up, false))),
            if (k.hint.isNotEmpty) Text(k.hint, style: theme.textTheme.bodySmall),
          ]),
        );
    Widget cellW(Cell c, bool right, {bool bold = false}) => Column(
          crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.text,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: tone(c.up, c.muted), fontWeight: bold ? FontWeight.bold : null)),
            if (c.sub.isNotEmpty)
              Text(c.sub, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        );
    final children = <Widget>[
      Text(doc.title, style: theme.textTheme.headlineSmall),
      Text(doc.subtitle, style: theme.textTheme.bodySmall),
      const SizedBox(height: 8),
    ];
    for (final s in doc.sections) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(s.heading, style: theme.textTheme.titleMedium),
      ));
      if (s.kpis.isNotEmpty) children.add(Wrap(spacing: 8, runSpacing: 8, children: [for (final k in s.kpis) kpi(k)]));
      final t = s.table;
      if (t != null) {
        if (t.rows.isEmpty) {
          children.add(Text('keine Einträge', style: theme.textTheme.bodySmall));
        } else {
          // ab 0.9.0 (Z4): am Handy Karten statt Tabelle
          children.add(CardTable(
            header: t.headers,
            rows: [for (final r in t.rows) [for (var i = 0; i < r.length; i++) cellW(r[i], t.numeric.contains(i))]],
            foot: t.footer == null
                ? null
                : [for (var i = 0; i < t.footer!.length; i++) cellW(t.footer![i], t.numeric.contains(i), bold: true)],
            table: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 16,
              headingRowHeight: 34,
              dataRowMinHeight: 30,
              dataRowMaxHeight: 46,
              columns: [
                for (var i = 0; i < t.headers.length; i++)
                  DataColumn(label: Text(t.headers[i]), numeric: t.numeric.contains(i)),
              ],
              rows: [
                for (final r in t.rows)
                  DataRow(cells: [for (var i = 0; i < r.length; i++) DataCell(cellW(r[i], t.numeric.contains(i)))]),
                if (t.footer != null)
                  DataRow(
                    color: WidgetStatePropertyAll(theme.colorScheme.onSurface.withAlpha(14)),
                    cells: [for (var i = 0; i < t.footer!.length; i++) DataCell(cellW(t.footer![i], t.numeric.contains(i), bold: true))],
                  ),
              ],
            ),
            ),
          ));
        }
      }
      if (s.bars.length >= 2) {
        final maxAbs = s.bars.map((b) => b.value.abs()).fold<double>(1, (a, b) => b > a ? b : a);
        children.add(const SizedBox(height: 8));
        for (final b in s.bars) {
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(width: 140, child: Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall)),
              Expanded(
                child: LayoutBuilder(builder: (context, c) {
                  final w = (b.value.abs() / maxAbs * c.maxWidth * 0.8).clamp(1.0, c.maxWidth);
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Container(width: w, height: 10, color: changeColor(context, b.value >= 0)),
                  );
                }),
              ),
              SizedBox(
                width: 100,
                child: Text('${b.value < 0 ? '−' : '+'}${fmtNum(b.value.abs(), digits: 0)} €',
                    textAlign: TextAlign.right, style: theme.textTheme.bodySmall?.copyWith(color: changeColor(context, b.value >= 0))),
              ),
            ]),
          ));
        }
      }
      for (final n in s.notes) {
        children.add(Padding(padding: const EdgeInsets.only(top: 4), child: Text(n, style: theme.textTheme.bodySmall)));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}
