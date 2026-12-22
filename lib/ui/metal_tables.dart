// Ab 0.7.0: Tabellenfenster für Edelmetall (und Buchungen allgemein)
// - Buchungen einer Position als bearbeitbare Tabelle mit Summen
// - Bewertung je Kauf einer Position
// - Bestand › Bewertungsdetails: alle Metallkäufe mit Bewertung heute

import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';
import 'wiki_page.dart';

Future<void> openTxnTable(BuildContext context, Instrument inst) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => TxnTablePage(inst)));

Future<void> openLotValuation(BuildContext context, Instrument inst) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => LotValuationPage(inst)));

DateTime? _parseDay(String s) {
  final m = RegExp(r'^\s*(\d{1,2})\.(\d{1,2})\.(\d{4})\s*$').firstMatch(s);
  if (m != null) {
    final d = DateTime.utc(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
    return d.day == int.parse(m.group(1)!) ? d : null;
  }
  final iso = DateTime.tryParse(s.trim());
  return iso == null ? null : day(iso);
}

String _n(double? v) => v == null ? '' : numToField(double.parse(v.toStringAsFixed(4)));

/// Tabellenzelle mit kleinem Rahmen; Breite fest, damit Spalten bündig bleiben.
Widget _cell(TextEditingController c, double w, {bool num = false, ValueChanged<String>? onChanged, String? hint}) =>
    SizedBox(
      width: w,
      child: TextField(
        controller: c,
        onChanged: onChanged,
        textAlign: num ? TextAlign.right : TextAlign.start,
        keyboardType: num ? const TextInputType.numberWithOptions(decimal: true) : null,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          border: const OutlineInputBorder(),
        ),
      ),
    );

Widget _head(String t, double w, {bool num = false}) => SizedBox(
      width: w,
      child: Text(t,
          textAlign: num ? TextAlign.right : TextAlign.start,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    );

// ------------------------------------------------------------------ Buchungen als Tabelle

class _TxRow {
  final String? id; // null = neu
  String type;
  final TextEditingController date, article, grams, qty, price, total, source, note;
  _TxRow(this.id, this.type, DateTime d, String a, double g, double q, double p, String s, String n)
      : date = TextEditingController(text: deDay(d)),
        article = TextEditingController(text: a),
        grams = TextEditingController(text: g > 0 ? _n(g) : ''),
        qty = TextEditingController(text: _n(q)),
        price = TextEditingController(text: _n(p)),
        total = TextEditingController(text: _n(q * p)),
        source = TextEditingController(text: s),
        note = TextEditingController(text: n);
  double? get q => parseUserNum(qty.text);
  double? get p => parseUserNum(price.text);
  double? get t => parseUserNum(total.text);
  double? get g => parseUserNum(grams.text);
}

class TxnTablePage extends StatefulWidget {
  final Instrument inst;
  const TxnTablePage(this.inst, {super.key});
  @override
  State<TxnTablePage> createState() => _TxnTablePageState();
}

class _TxnTablePageState extends State<TxnTablePage> {
  final rows = <_TxRow>[];
  final removed = <String>{};
  String? error;

  bool get metal => widget.inst.valuation == 'METALL' || widget.inst.metal.isNotEmpty;

  @override
  void initState() {
    super.initState();
    for (final t in appStore.sortedTxns.where((t) => t.instrumentId == widget.inst.id)) {
      rows.add(_TxRow(t.id, t.type, t.date, t.article, t.fineGrams > 0 ? t.fineGrams : (metal ? widget.inst.fineGrams : 0),
          t.quantity, t.price, t.source, t.note));
    }
  }

  /// Gesamtwert = Menge × Stückpreis je Zeile (Summen unten rechnen sich immer neu).
  void _recalc() => setState(() {
        for (final r in rows) {
          if (r.q != null && r.p != null) r.total.text = _n(r.q! * r.p!);
        }
      });

  /// Stückpreis = Gesamtwert ÷ Menge (z. B. wenn nur der Rechnungsbetrag bekannt ist).
  void _priceFromTotal() => setState(() {
        for (final r in rows) {
          if (r.q != null && r.q! > 0 && r.t != null) r.price.text = _n(r.t! / r.q!);
        }
      });

  Future<void> _save() async {
    for (var k = 0; k < rows.length; k++) {
      final r = rows[k];
      if (_parseDay(r.date.text) == null || (r.q ?? 0) <= 0 || r.p == null) {
        setState(() => error = 'Zeile ${k + 1}: Datum (TT.MM.JJJJ), Menge > 0 und Stückpreis prüfen.');
        return;
      }
    }
    final byId = {for (final t in appStore.transactions) t.id: t};
    appStore.transactions.removeWhere((t) => removed.contains(t.id));
    for (final r in rows) {
      final old = r.id == null ? null : byId[r.id];
      appStore.upsertTxn(Txn(
        id: old?.id ?? appStore.newId(),
        date: _parseDay(r.date.text)!,
        type: r.type,
        instrumentId: widget.inst.id,
        quantity: r.q!,
        price: r.p!,
        fees: old?.fees ?? 0,
        note: r.note.text.trim(),
        article: r.article.text.trim(),
        fineGrams: r.g ?? 0,
        source: r.source.text.trim(),
        asQuote: old?.asQuote ?? true,
      ));
    }
    await appStore.commit();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    double sumQ = 0, sumG = 0, sumBuy = 0, sumSell = 0;
    for (final r in rows) {
      final sign = r.type == 'VERKAUF' ? -1 : (r.type == 'KAUF' ? 1 : 0);
      sumQ += sign * (r.q ?? 0);
      sumG += sign * (r.q ?? 0) * (r.g ?? 0);
      if (r.type == 'KAUF') sumBuy += r.t ?? 0;
      if (r.type == 'VERKAUF') sumSell += r.t ?? 0;
    }
    const wD = 104.0, wT = 112.0, wA = 170.0, wG = 78.0, wQ = 70.0, wP = 100.0, wS = 110.0, wN = 150.0;
    void ch(String _) => setState(() {});
    final table = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _head('Datum', wD), _head('Art', wT), _head('Artikel', wA),
        if (metal) _head('Gewicht g', wG, num: true),
        _head('Menge', wQ, num: true), _head('Stückpreis €', wP, num: true), _head('Gesamtwert €', wP, num: true),
        _head('Verkäufer', wS), _head('Notiz', wN),
      ].expand((w) => [w, const SizedBox(width: 6)]).toList()),
      const SizedBox(height: 6),
      for (var k = 0; k < rows.length; k++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            _cell(rows[k].date, wD, hint: 'TT.MM.JJJJ'),
            SizedBox(
              width: wT,
              child: DropdownButtonFormField<String>(
                value: rows[k].type,
                isDense: true,
                isExpanded: true,
                decoration: const InputDecoration(
                    isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8)),
                items: [
                  for (final e in txnLabels.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13))),
                ],
                onChanged: (v) => setState(() => rows[k].type = v!),
              ),
            ),
            _cell(rows[k].article, wA),
            if (metal) _cell(rows[k].grams, wG, num: true, onChanged: ch),
            _cell(rows[k].qty, wQ, num: true, onChanged: ch),
            _cell(rows[k].price, wP, num: true, onChanged: ch),
            _cell(rows[k].total, wP, num: true, onChanged: ch),
            _cell(rows[k].source, wS),
            _cell(rows[k].note, wN),
            IconButton(
              tooltip: 'Zeile löschen',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => setState(() {
                final r = rows.removeAt(k);
                if (r.id != null) removed.add(r.id!);
              }),
            ),
          ].expand((w) => [w, const SizedBox(width: 6)]).toList()),
        ),
      const Divider(),
      Text(
          'Summe: ${numToField(sumQ)} Stück'
          '${metal ? ' · ${fmtWeight(sumG)} fein' : ''} · Käufe ${fmtEur(sumBuy)}'
          '${sumSell > 0 ? ' · Verkäufe ${fmtEur(sumSell)}' : ''}',
          style: theme.textTheme.titleSmall),
      Text('Bestand = Käufe − Verkäufe. Gewicht = Menge × Gewicht je Zeile. Gebühren bleiben unverändert.',
          style: theme.textTheme.bodySmall),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: Text('Buchungen · ${widget.inst.name}'),
        actions: [TextButton(onPressed: _save, child: const Text('Speichern'))],
      ),
      body: ListView(padding: pagePadding(context), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Zeile'),
            onPressed: () => setState(() => rows.add(_TxRow(null, 'KAUF', today(), rows.isEmpty ? '' : rows.last.article.text,
                rows.isEmpty ? widget.inst.fineGrams : (rows.last.g ?? 0), 1, 0, '', ''))),
          ),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.calculate_outlined),
            label: const Text('Summen neu berechnen'),
            onPressed: _recalc,
          ),
          OutlinedButton(onPressed: _priceFromTotal, child: const Text('Stückpreis aus Gesamtwert')),
        ]),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error!, style: TextStyle(color: theme.colorScheme.error)),
          ),
        const SizedBox(height: 12),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: table),
      ]),
    );
  }
}

// ------------------------------------------------------------------ Bewertung je Kauf

class _Col {
  final String label;
  final bool num;
  const _Col(this.label, {this.num = false});
}

/// Schlichte Tabelle mit Kopf, Zeilen und Summenzeile (waagerecht scrollbar).
Widget _lotTable(BuildContext context, List<_Col> cols, List<List<String>> rows, List<String>? foot) {
  final b = Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700);
  DataCell cell(String t, bool num, {bool bold = false}) =>
      DataCell(Align(alignment: num ? Alignment.centerRight : Alignment.centerLeft, child: Text(t, style: bold ? b : null)));
  final table = SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      columnSpacing: 18,
      headingRowHeight: 40,
      dataRowMinHeight: 34,
      dataRowMaxHeight: 40,
      columns: [for (final c in cols) DataColumn(label: Text(c.label), numeric: c.num)],
      rows: [
        for (final r in rows) DataRow(cells: [for (var i = 0; i < cols.length; i++) cell(r[i], cols[i].num)]),
        if (foot != null)
          DataRow(cells: [for (var i = 0; i < cols.length; i++) cell(foot[i], cols[i].num, bold: true)]),
      ],
    ),
  );
  // ab 0.9.0 (Z4): am Handy Karten statt Tabelle
  return CardTable(
    header: [for (final c in cols) c.label],
    rows: [for (final r in rows) [for (var i = 0; i < cols.length; i++) Text(r[i])]],
    foot: foot == null ? null : [for (var i = 0; i < cols.length; i++) Text(foot[i], style: b)],
    table: table,
  );
}

const _lotCols = [
  _Col('Kauf am'), _Col('Artikel'), _Col('Gewicht', num: true), _Col('Menge', num: true),
  _Col('Kaufpreis/Stück', num: true), _Col('Kaufwert', num: true), _Col('Händler kauft/Stück', num: true),
  _Col('Wert', num: true), _Col('Wiederbeschaffung/Stück', num: true), _Col('Wiederbeschaffungswert', num: true),
];

List<String> _lotRow(LotValue x, Instrument inst) => [
      deDay(x.lot.date),
      x.lot.article.isEmpty ? inst.name : x.lot.article,
      fmtWeight(x.lot.grams * x.lot.qty),
      numToField(x.lot.qty),
      fmtEur(x.lot.txn.price),
      fmtEur(x.cost),
      fmtEur(x.buyPerPiece),
      fmtEur(x.value),
      fmtEur(x.sellPerPiece),
      fmtEur(x.replacement),
    ];

({double g, double q, double cost, double value, double repl}) _sum(Iterable<LotValue> xs) => (
      g: xs.fold(0.0, (a, x) => a + x.lot.qty * x.lot.grams),
      q: xs.fold(0.0, (a, x) => a + x.lot.qty),
      cost: xs.fold(0.0, (a, x) => a + x.cost),
      value: xs.fold(0.0, (a, x) => a + x.value),
      repl: xs.fold(0.0, (a, x) => a + x.replacement),
    );

class LotValuationPage extends StatelessWidget {
  final Instrument inst;
  const LotValuationPage(this.inst, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lv = appStore.lotValuesOf(inst);
    final s = _sum(lv);
    final online = appStore.spotPerGram(inst.metal, today());
    return Scaffold(
      appBar: AppBar(
        title: Text('Bewertung je Kauf · ${inst.name}'),
        actions: [IconButton(tooltip: 'Erklärung', icon: const Icon(Icons.help_outline), onPressed: () => openWiki(context, 'je-kauf'))],
      ),
      body: ListView(padding: pagePadding(context), children: [
        Text(
            'Jeder Kauf wird mit seinem eigenen Gewicht und der Händlerspanne seiner Größe bewertet '
            '(Händlerpreise derselben Größe ±5 %, sonst Stichtage der Position, sonst Pauschale). '
            'Verkäufe bauen den ältesten Kauf gleichen Gewichts ab.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        if (lv.isEmpty) const Text('Kein Bestand oder Metallpreis noch nicht geladen.'),
        if (lv.isNotEmpty)
          _lotTable(context, _lotCols, [for (final x in lv) _lotRow(x, inst)], [
            'Summe', '', fmtWeight(s.g), numToField(s.q), '', fmtEur(s.cost), '', fmtEur(s.value), '', fmtEur(s.repl),
          ]),
        const SizedBox(height: 12),
        if (lv.isNotEmpty)
          Text(
              'Online heute ${online == null ? '–' : '${fmtEur(online)}/g'} · Wert je Gramm ${fmtEur(s.value / s.g)}/g · '
              'Wiederbeschaffung je Gramm ${fmtEur(s.repl / s.g)}/g · Gewinn offen ${fmtEur(s.value - s.cost)} '
              '(${fmtPct(s.cost > 0 ? s.value / s.cost - 1 : null)}) · Grundlage: '
              '${{for (final x in lv) methodLabels[x.method] ?? x.method}.join(', ')}',
              style: theme.textTheme.bodyMedium),
      ]),
    );
  }
}

// ------------------------------------------------------------------ Bestand › Bewertungsdetails

class MetalDetailsPage extends StatelessWidget {
  const MetalDetailsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final insts = appStore.instruments.values.where((i) => i.valuation == 'METALL').toList()
      ..sort((a, b) => (a.metal + a.name).compareTo(b.metal + b.name));
    final byMetal = <String, List<(Instrument, LotValue)>>{};
    for (final i in insts) {
      for (final x in appStore.lotValuesOf(i)) {
        byMetal.putIfAbsent(i.metal, () => []).add((i, x));
      }
    }
    const cols = [
      _Col('Datum'), _Col('Position / Artikel'), _Col('Menge', num: true), _Col('Gewicht', num: true),
      _Col('Kaufpreis', num: true), _Col('Gesamtkaufwert', num: true), _Col('Bewertung (kauft)', num: true),
      _Col('Verkaufswert', num: true), _Col('Wiederbeschaffungspreis', num: true), _Col('Wiederbeschaffungswert', num: true),
    ];
    final all = [for (final l in byMetal.values) for (final (_, x) in l) x];
    final total = _sum(all);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bewertungsdetails Edelmetall'),
        actions: [IconButton(tooltip: 'Erklärung', icon: const Icon(Icons.help_outline), onPressed: () => openWiki(context, 'je-kauf'))],
      ),
      body: ListView(padding: pagePadding(context), children: [
        Text('Alle Bestandskäufe der Metallpositionen mit Bewertung heute (${deDay(today())}). '
            'Bewertung = Händler kauft, Wiederbeschaffung = Händler verkauft – je Kauf mit eigenem Gewicht.',
            style: theme.textTheme.bodySmall),
        if (byMetal.isEmpty) const Padding(padding: EdgeInsets.only(top: 12), child: Text('Kein Edelmetall im Bestand.')),
        for (final e in byMetal.entries) ...[
          const SizedBox(height: 16),
          Text(metalLabels[e.key] ?? e.key, style: theme.textTheme.titleMedium),
          () {
            final s = _sum(e.value.map((p) => p.$2));
            return _lotTable(context, cols, [
              for (final (i, x) in e.value)
                [
                  deDay(x.lot.date),
                  '${i.name}${x.lot.article.isNotEmpty && x.lot.article != i.name ? ' · ${x.lot.article}' : ''}',
                  numToField(x.lot.qty),
                  fmtWeight(x.lot.qty * x.lot.grams),
                  fmtEur(x.lot.txn.price),
                  fmtEur(x.cost),
                  fmtEur(x.buyPerPiece),
                  fmtEur(x.value),
                  fmtEur(x.sellPerPiece),
                  fmtEur(x.replacement),
                ],
            ], [
              'Summe ${metalLabels[e.key]}', '', numToField(s.q), fmtWeight(s.g), '', fmtEur(s.cost), '', fmtEur(s.value), '',
              fmtEur(s.repl),
            ]);
          }(),
        ],
        if (byMetal.isNotEmpty) ...[
          const Divider(height: 32),
          Text(
              'Gesamt: Kaufwert ${fmtEur(total.cost)} · Verkaufswert ${fmtEur(total.value)} · '
              'Wiederbeschaffungswert ${fmtEur(total.repl)} · Gewinn offen ${fmtEur(total.value - total.cost)} '
              '(${fmtPct(total.cost > 0 ? total.value / total.cost - 1 : null)})',
              style: theme.textTheme.titleSmall),
        ],
      ]),
    );
  }
}
