import 'package:flutter/material.dart';

import 'package:fl_chart/fl_chart.dart';

import '../core/models.dart';
import '../core/reports.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import 'common.dart';
import 'benchmark_investment.dart';
import 'dealer_prices.dart';
import 'forms.dart';
import 'history_page.dart';
import 'metal_convert.dart';
import 'metal_tables.dart';
import 'instrument_page.dart';

/// Bestand: oben frei zuschaltbar Zusammenfassung, Entwicklung und Aufteilung (ab 0.9.0, F8),
/// darunter der Einzelbestand mit Verkaufswert und Gewinn/Verlust je Position (F1/F3).
class HoldingsPage extends StatefulWidget {
  const HoldingsPage({super.key});
  @override
  State<HoldingsPage> createState() => _HoldingsPageState();
}

class _HoldingsPageState extends State<HoldingsPage> {
  String range = '1J';

  Future<void> _add(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.add_shopping_cart),
              title: const Text('Buchung erfassen (Kauf, Verkauf, Dividende, Gebühr)'),
              onTap: () => Navigator.pop(c, 'txn')),
          ListTile(
              leading: const Icon(Icons.add_box_outlined),
              title: const Text('Neue Position anlegen'),
              onTap: () => Navigator.pop(c, 'inst')),
          ListTile(
              leading: const Icon(Icons.storefront),
              title: const Text('Händlerpreise Gold/Silber erfassen oder abrufen (Tabelle je Größe)'),
              onTap: () => Navigator.pop(c, 'dealer')),
          ListTile(
              leading: const Icon(Icons.diamond_outlined),
              title: const Text('Einzelnen Händlerpreis erfassen (Artikel, Gramm, Ankauf/Verkauf)'),
              onTap: () => Navigator.pop(c, 'quote')),
          ListTile(
              leading: const Icon(Icons.price_change_outlined),
              title: const Text('Stichtagspreis erfassen (Aktien, manuelle Werte)'),
              onTap: () => Navigator.pop(c, 'price')),
        ]),
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'dealer') {
      final n = await openDealerPrices(context);
      if (n != null && context.mounted) toast(context, '$n Händlerpreise gespeichert.');
      return;
    }
    if (choice == 'quote') {
      final q = await editDealerQuote(context);
      if (q == null) return;
      appStore.upsertDealerQuote(q);
      await appStore.commit();
      return;
    }
    if (choice == 'inst' || (choice == 'price' && appStore.instruments.isEmpty)) {
      final i = await editInstrument(context);
      if (i == null) return;
      appStore.upsertInstrument(i);
      await appStore.commit();
      if (!context.mounted || choice == 'inst') return;
    }
    if (choice == 'txn') {
      final t = await editTxn(context);
      if (t == null) return;
      appStore.upsertTxn(t);
      await appStore.commit();
    } else if (choice == 'price') {
      final p = await editManualPrice(context);
      if (p == null) return;
      appStore.upsertManualPrice(p);
      await appStore.commit();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: appStore,
        builder: (context, _) {
          final st = appStore.settings;
          // Werte, die nur in Vergleichsgruppen stehen, gehören nicht zum Bestand (ab 0.4.0).
          final compareOnly = appStore.compareOnlyIds();
          final insts = appStore.instruments.values.where((i) => !compareOnly.contains(i.id)).toList();
          if (insts.isEmpty) {
            return const Center(
                child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Noch keine Positionen. Mit + eine Position anlegen oder in den Einstellungen '
                  'eine Bestandsveränderungsliste importieren.'),
            ));
          }
          final w = appStore.worthOn();
          final byId = {for (final p in w.positions) p.inst.id: p};
          final rows = [
            for (final i in insts) (inst: i, qty: byId[i.id]?.qty ?? 0.0, worth: byId[i.id]),
          ]..sort((a, b) {
              final ha = a.qty.abs() > 1e-12, hb = b.qty.abs() > 1e-12;
              if (ha != hb) return ha ? -1 : 1;
              if (ha) return (b.worth?.sale ?? 0).compareTo(a.worth?.sale ?? 0);
              return a.inst.name.compareTo(b.inst.name);
            });
          final held = rows.where((r) => r.qty.abs() > 1e-12).length;
          final toConvert = [for (final r in rows) if (r.qty.abs() > 1e-12 && needsMetalConversion(r.inst)) r.inst];
          final top = st.holdingsTop;
          final ff = formFactorOf(context);
          final summary = top.contains('SUMMARY') ? _summary(context, w) : null;
          final graphs = [
            if (top.contains('HISTORY')) _history(context),
            if (top.contains('ALLOCATION')) _allocation(context, w),
          ];
          return ListView(padding: pagePadding(context, all: 0, fab: true), children: [
            for (final i in toConvert) _convertCard(context, i),
            // Zeile „Gesamtwert“ bleibt immer sichtbar
            ListTile(
              title: const Text('Gesamtwert heute (Verkaufswert)'),
              subtitle: Text('Gewinn/Verlust gegenüber Investiert: ${fmtEur(w.saleGain)} (${fmtPct(w.saleGainPct)})',
                  style: TextStyle(color: changeColor(context, w.saleGain >= 0))),
              trailing: Text(fmtEur(w.sale), style: Theme.of(context).textTheme.titleMedium),
            ),
            BenchmarkInvestment(w),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('Oben zeigen:', style: Theme.of(context).textTheme.bodySmall),
                for (final k in holdingsTopKinds)
                  FilterChip(
                    label: Text(holdingsTopLabels[k]!),
                    selected: top.contains(k),
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) async {
                      st.holdingsTop = [for (final x in holdingsTopKinds) if (x == k ? v : top.contains(x)) x];
                      await appStore.commit();
                    },
                  ),
              ]),
            ),
            if (summary != null || graphs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: ff == FormFactor.desktop && summary != null && graphs.isNotEmpty
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: summary),
                        const SizedBox(width: 16),
                        Expanded(child: Column(children: [for (final g in graphs) g])),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (summary != null) summary,
                        for (final g in graphs) Padding(padding: const EdgeInsets.only(top: 8), child: g),
                      ]),
              ),
            const Divider(height: 1),
            ListTile(
              dense: true,
              title: Text('Einzelbestand ($held)', style: Theme.of(context).textTheme.titleSmall),
              trailing: Icon(st.holdingsListCollapsed ? Icons.expand_more : Icons.expand_less),
              onTap: () async {
                st.holdingsListCollapsed = !st.holdingsListCollapsed;
                await appStore.commit();
              },
            ),
            if (!st.holdingsListCollapsed) ...[
              if (compareOnly.isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.compare_arrows),
                  title: Text('${compareOnly.length} Werte nur in Vergleichsgruppen (Analysen › Vergleich)'),
                ),
              for (final r in rows) _row(context, r.inst, r.qty, r.worth),
            ],
          ]);
        },
      ),
      floatingActionButton: Row(mainAxisSize: MainAxisSize.min, children: [
        FloatingActionButton.small(
          heroTag: 'haendlerpreise',
          tooltip: 'Händlerpreise erfassen oder abrufen',
          onPressed: () async {
            final n = await openDealerPrices(context);
            if (n != null && context.mounted) toast(context, '$n Händlerpreise gespeichert.');
          },
          child: const Icon(Icons.storefront),
        ),
        const SizedBox(width: 12),
        FloatingActionButton(
          heroTag: 'erfassen',
          tooltip: 'Erfassen',
          onPressed: () => _add(context),
          child: const Icon(Icons.add),
        ),
      ]),
    );
  }

  Widget _convertCard(BuildContext context, Instrument i) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      color: cs.errorContainer,
      child: ListTile(
        leading: Icon(Icons.warning_amber, color: cs.onErrorContainer),
        title: Text('${i.name}: Bewertung nach Börsenkurs statt nach Gewicht', style: TextStyle(color: cs.onErrorContainer)),
        subtitle: Text('Wert vermutlich zu hoch – auf Metallbewertung umstellen', style: TextStyle(color: cs.onErrorContainer)),
        trailing: TextButton(
          onPressed: () async {
            if (await convertToMetal(context, i)) {
              if ((appStore.spot[i.metal] ?? const []).isEmpty) appStore.refreshPrices();
            }
          },
          child: const Text('Umstellen'),
        ),
      ),
    );
  }

  /// F1: Investiert, Verkaufswert, Wiederbeschaffungswert, Edelmetall fein, realisiert.
  Widget _summary(BuildContext context, PortfolioWorth w) {
    final grams = <String, double>{};
    for (final p in w.held) {
      if (p.grams > 0) grams[p.inst.metal] = (grams[p.inst.metal] ?? 0) + p.grams;
    }
    final metals = <String, ({double sale, double repl})>{};
    for (final p in w.held) {
      if (p.grams <= 0) continue;
      final o = metals[p.inst.metal] ?? (sale: 0.0, repl: 0.0);
      metals[p.inst.metal] = (sale: o.sale + p.sale, repl: o.repl + p.replacement);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KpiGrid([
        KpiBox('Investiert (gehaltene Stücke)', fmtEur(w.invested), sub: 'Einstand nach Durchschnittskosten'),
        KpiBox('Verkaufswert', fmtEur(w.sale),
            sub: '${fmtEur(w.saleGain)} · ${fmtPct(w.saleGainPct)}', subColor: changeColor(context, w.saleGain >= 0), big: true),
        KpiBox('Wiederbeschaffungswert', fmtEur(w.replacement),
            sub: '${fmtEur(w.replacementGain)} · ${fmtPct(w.replacementGainPct)}',
            subColor: changeColor(context, w.replacementGain >= 0)),
        if (grams.isNotEmpty)
          KpiBox('Edelmetall fein', grams.entries.map((e) => '${metalShort[e.key] ?? e.key} ${fmtWeight(e.value)}').join(' · ')),
        if (w.realized.abs() > 0.005)
          KpiBox('Realisiert (Verkäufe)', fmtEur(w.realized), subColor: changeColor(context, w.realized >= 0)),
      ]),
      for (final e in metals.entries)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: InfoRow('${metalLabels[e.key] ?? e.key}: Händler kauft · verkauft', '${fmtEur(e.value.sale)} · ${fmtEur(e.value.repl)}',
              extra: 'Spanne ${fmtEur(e.value.repl - e.value.sale)}'),
        ),
      if (metals.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.table_chart_outlined),
            label: const Text('Bewertungsdetails Edelmetall'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MetalDetailsPage())),
          ),
        ),
    ]);
  }

  /// F8: kompakte Entwicklung; Tippen öffnet die große Ansicht.
  Widget _history(BuildContext context) {
    final st = appStore.settings;
    final pts = appStore.portfolioSeries(range);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Entwicklung', style: Theme.of(context).textTheme.titleSmall)),
            SegmentedButton<String>(
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: '1M', label: Text('1M')),
                ButtonSegment(value: '1J', label: Text('1J')),
                ButtonSegment(value: '5J', label: Text('5J')),
                ButtonSegment(value: 'MAX', label: Text('Max')),
              ],
              selected: {range},
              onSelectionChanged: (s) => setState(() => range = s.first),
            ),
            IconButton(
              tooltip: 'Groß öffnen',
              icon: const Icon(Icons.open_in_full),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Entwicklung')), body: const HistoryPage()))),
            ),
          ]),
          SnapshotChart(
              chart: portfolioChart(pts, max: 120, replacement: st.historyReplacement, invested: st.historyInvested),
              height: isPhone(context) ? 140 : 180),
        ]),
      ),
    );
  }

  /// F8: Anteile nach Assetklasse (Basis Verkaufswert).
  Widget _allocation(BuildContext context, PortfolioWorth w) {
    final sh = w.shares(assetClassOf);
    const palette = [Color(0xFF4FA3E0), Color(0xFFF2B35B), Color(0xFF8E6CC9), Color(0xFF00897B), Color(0xFFE57373),
      Color(0xFF9E9D24), Color(0xFF6D8BA8), Color(0xFFBA68C8)];
    final style = Theme.of(context).textTheme.bodySmall;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Aufteilung nach Assetklasse', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          if (sh.isEmpty) const Text('Kein Bestand.'),
          if (sh.isNotEmpty)
            Row(children: [
              SizedBox(
                width: 120,
                height: 120,
                child: PieChart(PieChartData(sectionsSpace: 2, centerSpaceRadius: 34, sections: [
                  for (var k = 0; k < sh.length; k++)
                    PieChartSectionData(value: sh[k].$2, color: palette[k % palette.length], radius: 22, showTitle: false),
                ])),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var k = 0; k < sh.length; k++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [
                        Container(width: 10, height: 10, color: palette[k % palette.length]),
                        const SizedBox(width: 6),
                        Expanded(child: Text(sh[k].$1, style: style)),
                        Text(fmtPct(sh[k].$2), style: style),
                      ]),
                    ),
                ]),
              ),
            ]),
        ]),
      ),
    );
  }

  /// F3: Name volle Breite (2 Zeilen), rechts Wert, G/V €, G/V %.
  Widget _row(BuildContext context, Instrument inst, double qty, PositionWorth? pw) {
    final t = Theme.of(context).textTheme;
    final muted = t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final heldNow = qty.abs() > 1e-12;
    final warn = appStore.warningsOf(inst);
    final grams = pw?.grams ?? 0;
    final info = [
      kindLabels[inst.kind] ?? inst.kind,
      '${fmtNum(qty, digits: qty == qty.roundToDouble() ? 0 : 4)} Stück',
      if (grams > 0) '${fmtWeight(grams)} fein',
      if (heldNow && pw != null && pw.method.isNotEmpty) methodLabels[pw.method] ?? pw.method,
      if (heldNow && pw != null) 'Investiert ${fmtEur(pw.invested)}',
      if (!heldNow && pw != null && pw.realized.abs() > 0.005) 'realisiert ${fmtEur(pw.realized)}',
    ].join(' · ');
    final g = pw?.saleGain ?? 0;
    final gc = changeColor(context, g >= 0);
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InstrumentPage(id: inst.id))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconButton(
            tooltip: 'Favorit',
            visualDensity: VisualDensity.compact,
            icon: Icon(inst.favorite ? Icons.star : Icons.star_border, size: 20),
            onPressed: () async {
              inst.favorite = !inst.favorite;
              await appStore.commit();
            },
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  if (warn.isNotEmpty)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Tooltip(
                          message: warn.join('\n'),
                          child: Icon(Icons.warning_amber, size: 16, color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    ),
                  TextSpan(text: inst.name),
                ]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(info, style: muted, maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 10),
          if (heldNow && pw != null)
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtEur(pw.sale), style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(fmtEur(g), style: t.bodySmall?.copyWith(color: gc)),
              Text(fmtPct(pw.saleGainPct), style: t.bodySmall?.copyWith(color: gc)),
            ])
          else
            Text(heldNow ? '–' : 'verkauft', style: muted),
        ]),
      ),
    );
  }
}
