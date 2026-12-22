// Firmenseite ab 0.12.0: Reiter „Bestand“ und „Simulation“ (Nachkauf in einer Zone, kompletter Verkauf in einer
// zweiten; B133/B134, U177–U179; Mockup-Zeichenfläche 17). Keine Anlageberatung.

import 'package:flutter/material.dart';

import '../core/company.dart';
import '../core/models.dart';
import '../core/simulation.dart';
import '../core/store.dart';
import 'common.dart';
import 'forms.dart' show editTxn;
import 'instrument_page.dart';

Widget _kpi(BuildContext context, String title, String value, {String sub = '', Color? color}) {
  final t = Theme.of(context).textTheme;
  return Container(
    constraints: const BoxConstraints(minWidth: 150),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, style: t.labelSmall),
      Text(value, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: color)),
      if (sub.isNotEmpty) Text(sub, style: t.bodySmall),
    ]),
  );
}

String _feeText(FeeRule f) =>
    f.pct == 0 ? fmtEur(f.fixed) : '${fmtEur(f.fixed)} + ${fmtNum(f.pct * 100, digits: 2)} %';

// ---------------------------------------------------------------- Bestand

class CompanyHoldingTab extends StatelessWidget {
  final Instrument inst;
  const CompanyHoldingTab({super.key, required this.inst});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final now = today();
        final sorted = appStore.sortedTxns;
        final h = holdingCost(inst.id, sorted, now);
        final position = appStore.resultOf(inst, now);
        final price = position.price;
        final sell = appStore.sellFeeRule;
        final net = position.value;
        final gain = h.quantity > 0 && price != null ? net - h.cost : null;
        final be = SimState(h.quantity, h.cost).breakEven(sell);
        final txs = [
          for (final t in sorted.reversed)
            if (t.instrumentId == inst.id) t
        ];
        final tabs = DefaultTabController.maybeOf(context);
        return ListView(padding: pagePadding(context, all: 12), children: [
          if (h.quantity <= 0)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(txs.isEmpty
                    ? 'Kein Bestand. Käufe erfasst du hier mit „+ Kauf/Verkauf“ oder auf der Positionsseite. '
                        'Die Simulation funktioniert auch ohne Bestand.'
                    : 'Zurzeit kein Bestand (alles verkauft).'),
              ),
            ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _kpi(context, 'Bestand', '${fmtNum(h.quantity, digits: h.quantity % 1 == 0 ? 0 : 3)} Stück'),
            _kpi(context, 'Ø Einstand inkl. Kaufgebühren', fmtEur(h.avgPrice), sub: 'Kosten ${fmtEur(h.cost)}'),
            _kpi(context, 'Wert heute (nach Verkaufsgebühr)', h.quantity > 0 && price != null ? fmtEur(net) : '–',
                sub: price == null ? 'kein Kurs' : 'Kurs ${fmtEur(price)}'),
            _kpi(context, 'Ergebnis bei Verkauf heute', gain == null ? '–' : '${gain >= 0 ? '+' : ''}${fmtEur(gain)}',
                sub: gain == null || h.cost <= 0 ? '' : fmtPct(gain / h.cost),
                color: gain == null ? null : changeColor(context, gain >= 0)),
          ]),
          const SizedBox(height: 8),
          _kpi(context, 'Gewinnschwelle je Stück (alles verkaufen, inkl. Verkaufsgebühr)', fmtEur(be),
              sub: 'Verkaufsgebühr aus Einstellungen › Bewertung: ${_feeText(sell)}', color: theme.colorScheme.primary),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('Buchungen dieser Aktie', style: theme.textTheme.titleSmall)),
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Kauf/Verkauf'),
              onPressed: () async {
                final t = await editTxn(context, instrumentId: inst.id);
                if (t == null) return;
                appStore.upsertTxn(t);
                await appStore.commit();
              },
            ),
          ]),
          if (txs.isEmpty) Text('Noch keine Buchungen.', style: theme.textTheme.bodySmall),
          for (final t in txs)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                  t.type == 'KAUF'
                      ? Icons.south_west
                      : t.type == 'VERKAUF'
                          ? Icons.north_east
                          : Icons.payments_outlined,
                  color: t.type == 'KAUF'
                      ? Colors.green.shade500
                      : t.type == 'VERKAUF'
                          ? Colors.red.shade400
                          : null),
              title: Text('${deDay(t.date)} · ${txnLabels[t.type] ?? t.type} · '
                  '${fmtNum(t.quantity, digits: t.quantity % 1 == 0 ? 0 : 3)} × ${fmtEur(t.price)}'),
              subtitle: Text('Gebühr ${fmtEur(t.fees)}${t.note.isEmpty ? '' : ' · ${t.note}'}'),
              onTap: () async {
                final n = await editTxn(context, existing: t);
                if (n == null) return;
                appStore.upsertTxn(n);
                await appStore.commit();
              },
            ),
          const SizedBox(height: 8),
          Text('Durchschnittsmethode: Verkäufe mindern Stück und Kosten anteilig. Dividenden und Gebühren-Buchungen '
              'zählen nicht zum Einstand.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: () => tabs?.animateTo(1), child: const Text('Im Chart zeigen')),
            OutlinedButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InstrumentPage(id: inst.id))),
              child: const Text('Zur Position'),
            ),
            FilledButton(onPressed: () => tabs?.animateTo(3), child: const Text('Simulation starten →')),
          ]),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- Simulation

class CompanySimulationTab extends StatefulWidget {
  final Instrument inst;
  final String initialScenario;
  final ValueChanged<String?>? onScenario;
  const CompanySimulationTab({super.key, required this.inst, this.initialScenario = '', this.onScenario});
  @override
  State<CompanySimulationTab> createState() => _CompanySimulationTabState();
}

class _CompanySimulationTabState extends State<CompanySimulationTab> {
  static const _own = '#';
  late SimScenario _s;
  String? _savedId; // geladenes, gespeichertes Szenario
  bool _ownSellFee = false;
  final _qty = TextEditingController();
  final _ownPrice = TextEditingController();
  final _ownSell = TextEditingController();
  final _feeFix = TextEditingController();
  final _feePct = TextEditingController();
  final _sellFix = TextEditingController();
  final _sellPct = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load(appStore.scenariosOf(widget.inst.id).where((s) => s.id == widget.initialScenario).firstOrNull);
  }

  @override
  void dispose() {
    for (final c in [_qty, _ownPrice, _ownSell, _feeFix, _feePct, _sellFix, _sellPct]) {
      c.dispose();
    }
    super.dispose();
  }

  List<ChartMark> get _zones => [for (final m in appStore.marksOf(widget.inst.id)) if (m.kind == 'ZONE') m];

  ChartMark? _zone(String id) {
    for (final z in _zones) {
      if (z.id == id) return z;
    }
    return null;
  }

  String _zoneLabel(ChartMark z) {
    final lo = z.v2 == null ? z.v1 : (z.v1 < z.v2! ? z.v1 : z.v2!);
    final hi = z.v2 == null ? z.v1 : (z.v1 < z.v2! ? z.v2! : z.v1);
    return '${z.text.isEmpty ? 'Zone' : z.text} ${fmtNum(lo)}–${fmtNum(hi)} €';
  }

  void _load(SimScenario? x) {
    final zones = _zones;
    final p = appStore.priceOn(widget.inst, today()).price ?? 0.0;
    _s = x?.copy() ??
        SimScenario(
          id: appStore.newId(),
          instrumentId: widget.inst.id,
          name: 'Szenario ${appStore.scenariosOf(widget.inst.id).length + 1}',
          buyZoneId: zones.isNotEmpty ? zones.first.id : _own,
          ownPrice: snapPrice(p),
          sellZoneId: zones.length > 1 ? zones[1].id : _own,
          ownSellPrice: snapPrice(p * 1.2),
        );
    _savedId = x?.id;
    widget.onScenario?.call(_savedId);
    _qty.text = _s.qty == 0 ? '' : numToField(_s.qty);
    _ownPrice.text = numToField(_s.ownPrice);
    _ownSell.text = _s.ownSellPrice == null ? '' : numToField(_s.ownSellPrice!);
    _feeFix.text = numToField(_s.ownBuyFee.fixed);
    _feePct.text = numToField(_s.ownBuyFee.pct * 100);
    final sf = _s.sellFee ?? appStore.sellFeeRule;
    _ownSellFee = _s.sellFee != null;
    _sellFix.text = numToField(sf.fixed);
    _sellPct.text = numToField(sf.pct * 100);
  }

  double? _number(TextEditingController field) {
    final value = parseUserNum(field.text);
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  bool _invalid(TextEditingController field) => field.text.trim().isNotEmpty && _number(field) == null;

  /// Felder in das Szenario übernehmen.
  void _read() {
    _s.qty = _number(_qty) ?? 0;
    _s.ownPrice = _number(_ownPrice) ?? 0;
    _s.ownSellPrice = _number(_ownSell);
    _s.ownBuyFee = FeeRule(_number(_feeFix) ?? 0, (_number(_feePct) ?? 0) / 100);
    _s.sellFee = _ownSellFee
        ? FeeRule(_number(_sellFix) ?? 0, (_number(_sellPct) ?? 0) / 100)
        : null;
  }

  SimResult _run(HoldingCost h) {
    _read();
    double? lo, hi;
    var mode = _s.priceMode;
    if (_s.buyZoneId == _own) {
      lo = hi = _s.ownPrice;
      mode = 'MID';
    } else {
      final z = _zone(_s.buyZoneId);
      if (z != null) {
        lo = z.v1;
        hi = z.v2 ?? z.v1;
      }
    }
    List<double> sellPrices;
    if (_s.sellZoneId == _own) {
      sellPrices = [if ((_s.ownSellPrice ?? 0) > 0) _s.ownSellPrice!];
    } else {
      final z = _zone(_s.sellZoneId);
      sellPrices = z == null ? [] : zonePrices(z.v1, z.v2 ?? z.v1);
    }
    return simulate(
      holding: h,
      buyLo: lo,
      buyHi: hi,
      priceMode: mode,
      ownPrice: _s.ownPrice,
      qtyMode: _s.qtyMode,
      qty: _s.qty,
      tranches: _s.buyZoneId == _own ? 1 : _s.tranches,
      buyFee: buyFeeFor(_s.feeMode, h, _s.ownBuyFee),
      sellFee: _s.sellFee ?? appStore.sellFeeRule,
      sellPrices: sellPrices,
      wholeShares: _s.qtyMode == 'BETRAG' && _s.wholeShares,
    );
  }

  Future<void> _save() async {
    final name = TextEditingController(text: _s.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Szenario speichern'),
        content: TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true) return;
    _read();
    _s.name = name.text.trim().isEmpty ? _s.name : name.text.trim();
    appStore.simScenarios
      ..removeWhere((x) => x.id == _s.id)
      ..add(_s.copy());
    _savedId = _s.id;
    widget.onScenario?.call(_savedId);
    await appStore.commit();
    if (mounted) toast(context, 'Szenario „${_s.name}“ gespeichert');
  }

  Future<void> _delete() async {
    final id = _savedId;
    if (id == null) return;
    if (!await confirm(context, 'Szenario löschen?', '„${_s.name}“ wird entfernt.')) return;
    appStore.simScenarios.removeWhere((x) => x.id == id);
    setState(() => _load(null));
    await appStore.commit();
  }

  Widget _num(TextEditingController c, String label, {String? suffix, double width = 150}) => SizedBox(
        width: width,
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label, suffixText: suffix, isDense: true,
            errorText: _invalid(c) ? 'Zahl ≥ 0 eingeben' : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
      );

  Widget _dd<T>(String label, T value, Map<T, String> items, void Function(T) on, {double width = 260}) => SizedBox(
        width: width,
        child: DropdownButtonFormField<T>(
          value: items.containsKey(value) ? value : items.keys.first,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) setState(() => on(v));
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final inst = widget.inst;
        final h = holdingCost(inst.id, appStore.sortedTxns, today());
        final r = _run(h);
        final zones = _zones;
        final zoneItems = {for (final z in zones) z.id: _zoneLabel(z)};
        final saved = appStore.scenariosOf(inst.id);
        final sell = r.sellFee;
        final beB = r.before.breakEven(sell), beA = r.after.breakEven(sell);
        final hasBuy = r.buys.isNotEmpty;
        String gainText(SimState st, double p) {
          if (st.quantity <= 0) return '–';
          final (g, pct) = st.sellAt(p, sell);
          return '${g >= 0 ? '+' : ''}${fmtEur(g)}\n${fmtPct(pct)}';
        }

        final rows = <(String, String, String, bool)>[
          ('Stück', fmtNum(r.before.quantity, digits: 2), fmtNum(r.after.quantity, digits: 2), false),
          ('Kosten inkl. Kaufgebühren', fmtEur(r.before.cost), fmtEur(r.after.cost), false),
          ('Ø Einstand inkl. Kaufgebühren', fmtEur(r.before.avgPrice), fmtEur(r.after.avgPrice), false),
          ('Gewinnschwelle je Stück\n(Verkauf inkl. Gebühr ±0)', fmtEur(beB), fmtEur(beA), true),
          for (var k = 0; k < r.sellPrices.length; k++)
            (
              'Ergebnis bei ${fmtEur(r.sellPrices[k])}${r.sellPrices.length == 3 ? ' (${const ['Unterkante', 'Mitte', 'Oberkante'][k]})' : ''}',
              gainText(r.before, r.sellPrices[k]),
              gainText(r.after, r.sellPrices[k]),
              false
            ),
        ];
        Widget cell(String t, {bool bold = false, Color? color}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(t, style: TextStyle(fontWeight: bold ? FontWeight.w600 : null, color: color)));
        Color? gc(String t) => t.startsWith('+') ? Colors.green.shade600 : t.startsWith('-') ? Colors.red.shade400 : null;

        final buyCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('1 · Nachkauf', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 12, runSpacing: 8, children: [
                _dd<String>('Zone', _s.buyZoneId, {'': 'ohne Nachkauf', ...zoneItems, _own: 'eigener Kurs'},
                    (v) => _s.buyZoneId = v),
                if (_s.buyZoneId == _own) _num(_ownPrice, 'Kaufkurs', suffix: '€'),
                if (_s.buyZoneId != _own && _s.buyZoneId.isNotEmpty) ...[
                  _dd<String>('Kaufpreis', _s.priceMode,
                      {'LOW': 'Unterkante', 'MID': 'Zonenmitte', 'HIGH': 'Oberkante'}, (v) => _s.priceMode = v,
                      width: 160),
                  _dd<int>('in Teilkäufen', _s.tranches,
                      {1: '1 (alles auf einmal)', 2: '2', 3: '3', 4: '4', 5: '5'}, (v) => _s.tranches = v,
                      width: 170),
                ],
                if (_s.buyZoneId.isNotEmpty) ...[
                  _dd<String>('Menge als', _s.qtyMode, {'STUECK': 'Stück', 'BETRAG': 'Betrag in €'}, (v) => _s.qtyMode = v,
                      width: 140),
                  _num(_qty, _s.qtyMode == 'BETRAG' ? 'Betrag inkl. Gebühren' : 'Stück',
                      suffix: _s.qtyMode == 'BETRAG' ? '€' : null),
                  if (_s.qtyMode == 'BETRAG')
                    FilterChip(
                      label: const Text('nur ganze Stück'),
                      selected: _s.wholeShares,
                      onSelected: (v) => setState(() => _s.wholeShares = v),
                    ),
                  _dd<String>(
                      'Kaufgebühr je Kauf',
                      _s.feeMode,
                      {
                        'AVG': 'Ø der Käufe: ${fmtEur(h.avgBuyFee)}',
                        'LAST': 'letzter Kauf: ${fmtEur(h.lastBuyFee ?? 0)}',
                        'OWN': 'eigener Wert',
                      },
                      (v) => _s.feeMode = v),
                  if (_s.feeMode == 'OWN') ...[
                    _num(_feeFix, 'fest', suffix: '€', width: 110),
                    _num(_feePct, 'Anteil', suffix: '%', width: 110),
                  ],
                ],
              ]),
              if (hasBuy) ...[
                const SizedBox(height: 6),
                Text(
                    'Kauf: ${[for (final b in r.buys) '${fmtNum(b.quantity, digits: b.quantity % 1 == 0 ? 0 : 3)} × ${fmtEur(b.price)} + ${fmtEur(b.fee)}'].join(' · ')} '
                    '= ${fmtEur(r.buyCost)}',
                    style: theme.textTheme.bodySmall),
              ],
              if (h.buys == 0 && _s.feeMode != 'OWN' && _s.buyZoneId.isNotEmpty)
                Text('Keine Kaufbuchung vorhanden – Gebühr 0 €. Unter „eigener Wert“ eintragen.', style: theme.textTheme.bodySmall),
              if (zones.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Noch keine Zonen – im Reiter Chart unter „Einfügen ▾ › Zone“ anlegen.', style: theme.textTheme.bodySmall),
                ),
            ]),
          ),
        );
        final sellCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('2 · Verkauf (komplett)', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _dd<String>('Zone', _s.sellZoneId, {...zoneItems, _own: 'eigener Kurs'}, (v) => _s.sellZoneId = v),
                if (_s.sellZoneId == _own || !zoneItems.containsKey(_s.sellZoneId)) _num(_ownSell, 'Verkaufskurs', suffix: '€'),
                FilterChip(
                  label: Text(_ownSellFee ? 'Verkaufsgebühr eigene' : 'Verkaufsgebühr aus Einstellungen: ${_feeText(appStore.sellFeeRule)}'),
                  selected: _ownSellFee,
                  onSelected: (v) => setState(() => _ownSellFee = v),
                ),
                if (_ownSellFee) ...[
                  _num(_sellFix, 'fest', suffix: '€', width: 110),
                  _num(_sellPct, 'Anteil', suffix: '%', width: 110),
                ],
              ]),
              const SizedBox(height: 4),
              Text('Menge: alles (${fmtNum(r.after.quantity, digits: 2)} Stück). Steuern sind nicht berücksichtigt.',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        );
        final resultCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('3 · Ergebnis', style: theme.textTheme.titleSmall)),
                if (beA != null)
                  OutlinedButton(
                    onPressed: () => appStore.setSimBreakEven(
                        inst.id, appStore.simBreakEven[inst.id] == beA ? null : beA),
                    child: Text(appStore.simBreakEven[inst.id] == beA ? 'Aus dem Chart nehmen' : 'Gewinnschwelle im Chart zeigen'),
                  ),
              ]),
              Table(
                columnWidths: const {0: FlexColumnWidth(1.5), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1)},
                children: [
                  TableRow(children: [
                    cell(''),
                    cell('ohne Nachkauf', color: theme.colorScheme.outline),
                    cell('mit Nachkauf', color: theme.colorScheme.outline),
                  ]),
                  for (final (a, b, c, strong) in rows)
                    TableRow(
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant))),
                      children: [
                        cell(a, bold: strong),
                        cell(b, bold: strong, color: gc(b)),
                        cell(hasBuy ? c : '–', bold: strong, color: strong ? theme.colorScheme.primary : gc(c)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                  'Gewinnschwelle = (Kosten inkl. aller Kaufgebühren + feste Verkaufsgebühr) ÷ ((1 − Verkaufsgebühr %) × Stück). '
                  'Ab diesem Verkaufskurs ist man nach allen Gebühren im Plus. Die Zonen kommen aus den eigenen Chartmarken.',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        );
        final invalid = [
          if (_s.buyZoneId.isNotEmpty) ...[
            _qty,
            if (_s.buyZoneId == _own) _ownPrice,
            if (_s.feeMode == 'OWN') ...[_feeFix, _feePct],
          ],
          if (!zoneItems.containsKey(_s.sellZoneId)) _ownSell,
          if (_ownSellFee) ...[_sellFix, _sellPct],
        ].any(_invalid);
        final scenarioCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Szenario', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _dd<String>('Gespeichert', _savedId ?? '', {'': 'neu (${_s.name})', for (final x in saved) x.id: x.name}, (v) {
                  final x = saved.where((e) => e.id == v);
                  _load(x.isEmpty ? null : x.first);
                }),
                FilledButton(onPressed: invalid ? null : _save, child: const Text('Speichern')),
                OutlinedButton(onPressed: () => setState(() => _load(null)), child: const Text('Zurücksetzen')),
                if (_savedId != null) OutlinedButton(onPressed: _delete, child: const Text('Löschen')),
              ]),
              const SizedBox(height: 4),
              Text('Szenarien werden je Firma gespeichert und sind in der Sicherung enthalten. Eine Simulation ändert keinen Bestand.',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        );
        final wide = MediaQuery.sizeOf(context).width >= 900;
        final disclaimer = Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.orange.withAlpha(28),
            border: Border(left: BorderSide(color: Colors.orange.shade700, width: 3)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text('Rechenbeispiel, keine Anlageberatung. Steuern, Teilausführungen und Kursspannen beim Handel sind nicht enthalten.',
              style: theme.textTheme.bodySmall),
        );
        if (!wide) {
          // Handy: Ergebnis oben
          return ListView(padding: pagePadding(context, all: 12), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Gewinnschwelle', style: theme.textTheme.labelMedium),
                  Text(fmtEur(hasBuy ? beA : beB),
                      style: theme.textTheme.headlineSmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
                  if (hasBuy) Text('vorher ${fmtEur(beB)}', style: theme.textTheme.bodySmall),
                ]),
              ),
            ),
            buyCard,
            sellCard,
            resultCard,
            scenarioCard,
            disclaimer,
          ]);
        }
        return ListView(padding: pagePadding(context, all: 12), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(children: [buyCard, sellCard])),
            const SizedBox(width: 12),
            Expanded(child: Column(children: [resultCard, scenarioCard])),
          ]),
          disclaimer,
        ]);
      },
    );
  }
}
