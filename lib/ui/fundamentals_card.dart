// Geschäftszahlen einer US-Firma aus den SEC-Berichten (ab 0.5.1) – Abschnitt der Einzelwert-Analyse.

import 'package:flutter/material.dart';

import '../core/fundamentals.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';

class FundamentalsCard extends StatefulWidget {
  final Instrument inst;
  const FundamentalsCard({super.key, required this.inst});
  @override
  State<FundamentalsCard> createState() => _FundamentalsCardState();
}

class _FundamentalsCardState extends State<FundamentalsCard> {
  late final TextEditingController _ticker;
  Fundamentals? _data;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ticker = TextEditingController(text: appStore.secTickerOf(widget.inst) ?? '');
    final t = _ticker.text.toUpperCase();
    _data = appStore.fundamentals[t];
  }

  @override
  void didUpdateWidget(FundamentalsCard old) {
    super.didUpdateWidget(old);
    if (old.inst.id != widget.inst.id) {
      _ticker.text = appStore.secTickerOf(widget.inst) ?? '';
      _data = appStore.fundamentals[_ticker.text.toUpperCase()];
      _error = null;
    }
  }

  Future<void> _load({bool force = false}) async {
    final t = _ticker.text.trim().toUpperCase();
    if (t.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await appStore.loadFundamentals(t, force: force);
      if (widget.inst.secTicker.toUpperCase() != t && usTickerGuess(widget.inst.symbol) != t) {
        widget.inst.secTicker = t; // abweichendes Kürzel merken
        await appStore.commit();
      }
      if (mounted) setState(() => _data = f);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = _data;
    final cur = d?.currency == 'USD' || d == null ? r'$' : d.currency;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 150,
          child: TextField(
            controller: _ticker,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'US-Kürzel', hintText: 'z. B. NVDA', isDense: true),
            onSubmitted: (_) => _load(),
          ),
        ),
        FilledButton.tonalIcon(
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.download_outlined),
          label: Text(d == null ? 'Geschäftszahlen laden' : 'Neu laden'),
          onPressed: _busy ? null : () => _load(force: d != null),
        ),
      ]),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
      if (d == null && _error == null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
              'Umsatz, Ergebnis, Gewinn je Aktie und Bilanz aus den Jahresberichten (10-K) bei der US-Börsenaufsicht SEC – '
              'kostenlos, ohne Schlüssel. Nur US-Firmen; für deutsche Kürzel wie NVD.DE das US-Kürzel eintragen.',
              style: theme.textTheme.bodySmall),
        ),
      if (d != null && d.years.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('${d.name} · CIK ${d.cik} · Stand ${deDay(d.fetchedAt)}', style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Wrap(spacing: 16, runSpacing: 8, children: [
          _kpi(context, 'Umsatz ${d.years.last.year}', fmtBig(d.years.last.values['revenue'], unit: cur),
              'Wachstum ${fmtPct(d.growth('revenue'))}', d.growth('revenue')),
          _kpi(context, 'Nettomarge', fmtPct(d.years.last.netMargin), 'operativ ${fmtPct(d.years.last.opMargin)}', d.years.last.netMargin),
          _kpi(context, 'Gewinn je Aktie', d.years.last.values['eps'] == null ? '–' : '${fmtNum(d.years.last.values['eps']!)} $cur',
              'Veränderung ${fmtPct(d.growth('eps'))}', d.growth('eps')),
          _kpi(context, 'Eigenkapitalquote', fmtPct(d.years.last.equityRatio), 'Bilanzsumme ${fmtBig(d.years.last.values['assets'], unit: cur)}', null),
        ]),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 18,
            headingRowHeight: 34,
            dataRowMinHeight: 28,
            dataRowMaxHeight: 34,
            columns: [
              const DataColumn(label: Text('Geschäftsjahr')),
              for (final y in d.years) DataColumn(label: Text('${y.year}'), numeric: true),
            ],
            rows: [
              for (final k in factLabels.keys)
                DataRow(cells: [
                  DataCell(Text(factLabels[k]!)),
                  for (final y in d.years)
                    DataCell(Text(k == 'eps'
                        ? (y.values[k] == null ? '–' : fmtNum(y.values[k]!))
                        : fmtBig(y.values[k], unit: ''))),
                ]),
              DataRow(cells: [
                const DataCell(Text('Nettomarge')),
                for (final y in d.years) DataCell(Text(fmtPct(y.netMargin))),
              ]),
            ],
          ),
        ),
        Text('Beträge in $cur laut Bericht (nicht in EUR umgerechnet). Quelle: SEC EDGAR, XBRL „companyfacts“. '
            'EU-Firmen (ESEF-Berichte) sind noch nicht angebunden.',
            style: theme.textTheme.bodySmall),
      ],
    ]);
  }

  Widget _kpi(BuildContext context, String label, String value, String hint, double? tone) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: theme.textTheme.labelSmall),
      Text(value, style: theme.textTheme.titleMedium?.copyWith(color: tone == null ? null : changeColor(context, tone >= 0))),
      Text(hint, style: theme.textTheme.bodySmall),
    ]);
  }
}
