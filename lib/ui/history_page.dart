import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../core/models.dart';
import '../core/reports.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import 'common.dart';
import 'benchmark_investment.dart';
import 'widget_editor.dart';
import 'chart_period.dart';
import 'forms.dart';

/// Mein Portfolio: Wert, Invest und Verkäufe als Linien, darunter Gewinn/Verlust als Balken.
class HistoryPage extends StatefulWidget {
  final String initialRange;
  const HistoryPage({super.key, this.initialRange = '5J'});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late String range = widgetRangeLabels.containsKey(widget.initialRange) ? widget.initialRange : '5J';

  Future<void> _calc() async {
    await appStore.commit(); // rechnet neu (Funktion "Portfolioentwicklung berechnen")
    if (mounted) toast(context, '${appStore.history.length} Messpunkte berechnet');
  }

  Future<void> _capture(BuildContext c, HistoryPoint h, PositionValue p) async {
    final inst = appStore.instruments[p.instrumentId];
    if (inst != null && inst.valuation == 'METALL') {
      final q = await editDealerQuote(c, instrumentId: inst.id, metal: inst.metal, date: h.date);
      if (q == null) return;
      appStore.upsertDealerQuote(q);
    } else {
      final mp = await editManualPrice(c, instrumentId: p.instrumentId, date: h.date, kind: 'KURS');
      if (mp == null) return;
      appStore.upsertManualPrice(mp);
    }
    await appStore.commit();
    if (c.mounted) Navigator.pop(c);
  }

  Future<void> _point(HistoryPoint h) async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Stand ${deDay(h.date)}'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Wert ${fmtEur(h.value)} · Invest ${fmtEur(h.bought)} · Verkäufe ${fmtEur(h.sold)} · '
                  'Gewinn/Verlust ${fmtEur(h.gain)}'),
              const SizedBox(height: 8),
              for (final p in h.positions)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(appStore.instruments[p.instrumentId]?.name ?? p.instrumentId),
                  subtitle: Text('${numToField(p.quantity)} × ${fmtEur(p.price)}'
                      '${_metalInfo(p, h.date)} · ${methodLabels[p.method] ?? p.method}'),
                  trailing: TextButton(
                    child: Text(appStore.instruments[p.instrumentId]?.valuation == 'METALL'
                        ? 'Händlerpreis erfassen'
                        : 'Wert erfassen'),
                    onPressed: () => _capture(c, h, p),
                  ),
                ),
              if (h.positions.isEmpty) const Text('Keine Positionen zu diesem Stichtag.'),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: appStore,
        builder: (context, _) {
          final theme = Theme.of(context);
          final st = appStore.settings;
          final pts = appStore.portfolioSeries(range);
          final purchases = appStore.sortedTxns.where((t) => t.type == 'KAUF');
          final firstBuy = purchases.firstOrNull?.date;
          final starts = <String, DateTime>{for (final t in purchases.toList().reversed) t.instrumentId: t.date};
          final lateQuotes = starts.entries.where((e) {
            if (appStore.instruments[e.key]?.valuation != 'KURS') return false;
            final first = appStore.series[e.key]?.firstOrNull?.date;
            return first == null || first.isAfter(e.value);
          }).length;
          final w = appStore.worthOn();
          final cur = appStore.valueOn(today());
          final byYear = realizedByYear(appStore.instruments, appStore.sortedTxns, today());
          final h = appStore.history;
          final gainColor = changeColor(context, w.saleGain >= 0);
          return ListView(padding: pagePadding(context), children: [
            Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              FilledButton.icon(
                icon: const Icon(Icons.calculate_outlined),
                label: const Text('Portfolioentwicklung berechnen'),
                onPressed: _calc,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.widgets_outlined),
                label: const Text('Als Widget übernehmen'),
                onPressed: () => openWidgetEditor(context, preset: TileConfig(
                    id: appStore.newId(), type: 'PORTFOLIO_CHART', range: range,
                    cells: '4x3', size: 'L')),
              ),
              ChartPeriod(value: range, onChanged: (v) => setState(() => range = v)),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 24, runSpacing: 8, children: [
              _kpi(context, 'Verkaufswert', fmtEur(w.sale),
                  sub: '${fmtEur(w.saleGain)} (${fmtPct(w.saleGainPct)})', color: gainColor),
              _kpi(context, 'Wiederbeschaffungswert', fmtEur(w.replacement),
                  sub: '${fmtEur(w.replacementGain)} (${fmtPct(w.replacementGainPct)})',
                  color: changeColor(context, w.replacementGain >= 0)),
              _kpi(context, 'Investiert (gehaltene Stücke)', fmtEur(w.invested)),
              for (final e in _weights(cur).entries)
                _kpi(context, '${metalLabels[e.key] ?? e.key} fein', fmtWeight(e.value)),
              _kpi(context, 'Realisiert (Verkäufe)', fmtEur(w.realized), color: changeColor(context, w.realized >= 0)),
              _kpi(context, 'Erträge', fmtEur(w.income)),
              _kpi(context, 'Käufe gesamt / Verkäufe gesamt', '${fmtEur(cur.bought)} / ${fmtEur(cur.sold)}'),
            ]),
            BenchmarkInvestment(w),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Linien:', style: theme.textTheme.bodySmall),
              FilterChip(
                label: const Text('Wiederbeschaffungswert'),
                selected: st.historyReplacement,
                onSelected: (v) async {
                  st.historyReplacement = v;
                  await appStore.commit();
                },
              ),
              FilterChip(
                label: const Text('Investiert'),
                selected: st.historyInvested,
                onSelected: (v) async {
                  st.historyInvested = v;
                  await appStore.commit();
                },
              ),
            ]),
            const SizedBox(height: 8),
            if (firstBuy != null)
              Text('Erste Beschaffung: ${deDay(firstBuy)} · Onlinekurse können später beginnen. '
                  '${lateQuotes == 0 ? '' : 'Positionen ohne Onlinekurs zum Erstkauf: $lateQuotes. '}'
                  'Bei Lücken gilt der letzte bekannte Preis. Historie beim Einzelwert nachladen.',
                  style: theme.textTheme.bodySmall),
            SnapshotChart(
                chart: portfolioChart(pts, max: 200, replacement: st.historyReplacement, invested: st.historyInvested),
                height: 260),
            const SizedBox(height: 8),
            Text(
              'Messpunkte: ${widgetRangeLabels[range]} mit ${pointsPerYearLabels[chartPointsPerYear(range, st.pointsPerYear)] ?? ''} · '
              'Verkaufswert: Edelmetalle ${metalBasisLabels[st.metalBasis]}, Börsenwerte zum Kurs'
              '${st.saleFeeFixed > 0 || st.saleFeePct > 0 ? ' abzüglich Verkaufsgebühr' : ''}. '
              'Senkrechte Balken in der Linie: Käufe (blau) und Verkäufe (grün mit Gewinn, rot mit Verlust) '
              'überbrücken den Sprung der Linie – der Rest der Veränderung ist Kursbewegung. '
              'Balken unten: Gewinn/Verlust = Wert + Verkäufe + Erträge − Käufe je Messpunkt.',
              style: theme.textTheme.bodySmall,
            ),
            if (byYear.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Realisierte Gewinne je Jahr (Durchschnittskosten, nach Gebühren)', style: theme.textTheme.titleSmall),
              Wrap(spacing: 16, runSpacing: 4, children: [
                for (final e in (byYear.entries.toList()..sort((a, b) => b.key.compareTo(a.key))))
                  Text('${e.key}: ${fmtEur(e.value)}',
                      style: theme.textTheme.bodyMedium?.copyWith(color: changeColor(context, e.value >= 0))),
              ]),
            ],
            const Divider(height: 32),
            Text('Messpunkte laut Einstellung (antippen für Details und manuelle Werte)',
                style: theme.textTheme.titleSmall),
            for (final p in h.reversed)
              ListTile(
                dense: true,
                title: Text(deDay(p.date)),
                subtitle: Text('Invest ${fmtEur(p.bought)} · Verkäufe ${fmtEur(p.sold)} · Gewinn ${fmtEur(p.gain)}'
                    '${_weights(p).entries.map((e) => ' · ${metalLabels[e.key]} ${fmtWeight(e.value)}').join()}'
                    '${p.positions.any((x) => x.method == 'GESCHAETZT' || x.method == 'FEHLT') ? ' · enthält Schätzungen' : ''}'),
                trailing: Text(fmtEur(p.value)),
                onTap: () => _point(p),
              ),
            if (h.isEmpty) const Text('Noch keine Buchungen erfasst.'),
          ]);
        },
      ),
    );
  }

  /// Gesamtgewicht fein je Metall am Messpunkt (ab 0.7.0: je Kauf mit eigenem Gewicht).
  Map<String, double> _weights(HistoryPoint hp) {
    final out = <String, double>{};
    for (final p in hp.positions) {
      final i = appStore.instruments[p.instrumentId];
      if (i == null || i.valuation != 'METALL' || p.quantity.abs() < 1e-12) continue;
      final g = appStore.gramsOf(i, hp.date);
      if (g > 0) out[i.metal] = (out[i.metal] ?? 0) + g;
    }
    return out;
  }

  String _metalInfo(PositionValue p, DateTime d) {
    final i = appStore.instruments[p.instrumentId];
    if (i == null || i.valuation != 'METALL') return '';
    final g = appStore.gramsOf(i, d);
    if (g <= 0) return '';
    return ' · ${fmtWeight(g)} fein · Wert ${fmtEur(p.value)} = ${fmtEur(p.value / g)}/g';
  }

  Widget _kpi(BuildContext context, String label, String value, {Color? color, String? sub}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: sub == null ? color : null)),
          if (sub != null) Text(sub, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
        ],
      );
}
