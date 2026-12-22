import 'package:flutter/material.dart';

import '../core/engine.dart';
import '../core/market_data.dart';
import '../core/models.dart';
import '../core/security.dart' show redactSecrets;
import '../core/providers.dart';
import '../core/reports.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import 'common.dart';
import 'widget_editor.dart';
import 'chart_period.dart';
import 'analysis_page.dart';
import 'dealer_prices.dart';
import 'forms.dart';
import 'metal_convert.dart';
import 'metal_tables.dart';
import 'wiki_page.dart';
import 'links.dart';
import 'news_page.dart';

/// Einzelwert: Chart (Tag bis 10 Jahre), Bewertung, Buchungen und Stichtagspreise.
class InstrumentPage extends StatefulWidget {
  final String id;
  final String initialRange;
  const InstrumentPage({super.key, required this.id, this.initialRange = '1J'});
  @override
  State<InstrumentPage> createState() => _InstrumentPageState();
}

class _InstrumentPageState extends State<InstrumentPage> {
  late String range = widgetRangeLabels.containsKey(widget.initialRange) ? widget.initialRange : '1J';
  String unit = 'G'; // Edelmetall-Grafik: G (je Gramm), STUECK, GESAMT
  bool allQuotes = false;
  final _kTx = GlobalKey(), _kQuotes = GlobalKey(), _kPrices = GlobalKey(), _kMetal = GlobalKey();

  void _jump(GlobalKey k) {
    final c = k.currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.02);
  }

  Future<void> _reload(Instrument inst) async {
    try {
      final added = await appStore.reloadYahooHistory(inst);
      if (mounted) toast(context, '$added Tageskurse ergänzt. Nicht verfügbare Kurse bleiben offen.');
    } catch (e) {
      if (mounted) toast(context, redactSecrets('$e'));
    }
  }

  Future<void> _dealerPrices(Instrument inst) async {
    final n = await openDealerPrices(context, metal: inst.metal, instrumentId: null, forInstrument: inst.id);
    if (n != null && mounted) toast(context, '$n Händlerpreise gespeichert.');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final inst = appStore.instruments[widget.id];
        if (inst == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('Position gelöscht.')));
        }
        final now = today();
        final ser = appStore.chartSeries(inst, rangeStart(range, now));
        final price = appStore.priceOn(inst, now);
        final qty = appStore.quantityOf(inst.id);
        final txs = appStore.transactions.where((t) => t.instrumentId == inst.id).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        final mps = appStore.manualPrices.where((p) => p.instrumentId == inst.id).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        final metalPos = inst.valuation == 'METALL';
        // ab 0.7.0: alle Größen des Bestands (je Kauf eigenes Gewicht)
        final sizes = {inst.fineGrams, for (final l in metalLots(inst, appStore.sortedTxns, today())) l.grams};
        final quotes = appStore.dealerQuotes
            .where((q) =>
                q.instrumentId == inst.id ||
                (q.instrumentId.isEmpty && q.metal == inst.metal && sizes.any((g) => sameWeightClass(q.fineGrams, g))))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        final otherQuotes = appStore.dealerQuotes
            .where((q) => q.instrumentId.isEmpty && q.metal == inst.metal)
            .length - quotes.where((q) => q.instrumentId.isEmpty).length;
        final shownQuotes = allQuotes ? quotes : quotes.take(8).toList();
        double? change;
        if (ser.length >= 2 && ser.first.value != 0) change = ser.last.value / ser.first.value - 1;
        final theme = Theme.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(inst.name),
            actions: [
              IconButton(
                tooltip: 'Analyse',
                icon: const Icon(Icons.insights),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => AnalysisPage(instrumentId: inst.id, standalone: true))),
              ),
              IconButton(
                tooltip: 'Nachrichten',
                icon: const Icon(Icons.newspaper),
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => NewsPage(instrumentId: inst.id, standalone: true))),
              ),
              if (tradingViewEnabled)
                IconButton(
                  tooltip: 'Online-Chart',
                  icon: const Icon(Icons.candlestick_chart),
                  onPressed: () => openTradingView(context, inst),
                ),
              IconButton(
                tooltip: 'Bearbeiten',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final i = await editInstrument(context, inst);
                  if (i == null) return;
                  appStore.upsertInstrument(i);
                  await appStore.commit();
                },
              ),
              IconButton(
                tooltip: 'Löschen',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (!await confirm(context, 'Position löschen?',
                      '„${inst.name}“ mit allen Buchungen und Stichtagspreisen löschen?')) {
                    return;
                  }
                  appStore.deleteInstrument(inst.id);
                  await appStore.commit();
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: pagePadding(context),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
                '${fmtEur(price.price)}${inst.valuation == 'KURS' && isOunceFuture(inst.symbol) ? ' je ${futureUnitLabel(inst.symbol)}'
                    '${price.price == null ? '' : ' = ${fmtEur(price.price! / metalUnitG(metalOfFuture(inst.symbol)))}/g'}' : ''}'
                '${metalPos && inst.fineGrams > 0 && price.price != null ? ' je Stück = ${fmtEur(price.price! / inst.fineGrams)}/g' : ''}',
                style: theme.textTheme.headlineSmall),
            Text(
              '${widgetRangeLabels[range]}: ${fmtPct(change)} · Bewertung: ${methodLabels[price.method] ?? price.method}'
              '${inst.valuation == 'METALL' ? ' (${metalBasisLabels[appStore.settings.metalBasis]})' : ''}',
              style: theme.textTheme.bodyMedium?.copyWith(color: changeColor(context, change == null ? null : change >= 0)),
            ),
            // ab 0.11.0: Quelle und Stand des Kurses
            if (inst.valuation == 'KURS' && appStore.seriesInfo[inst.id] != null)
              Text('Quelle: ${appStore.seriesInfo[inst.id]!.label}', style: theme.textTheme.bodySmall),
            if (inst.valuation == 'KURS') ...[
              Text(historyCoverage(appStore.series[inst.id] ?? const [],
                  txs.where((t) => t.type == 'KAUF').lastOrNull?.date), style: theme.textTheme.bodySmall),
              if (inst.symbol.trim().isNotEmpty && appStore.settings.srcQuotes == providerYahoo && appStore.yahooActive)
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                  onPressed: appStore.busy ? null : () => _reload(inst),
                  icon: const Icon(Icons.history),
                  label: const Text('Yahoo-Historie nachladen'),
                )),
            ],
            if (inst.valuation == 'KURS' && isOunceFuture(inst.symbol))
              Text('COMEX-Terminkurs, notiert in USD je Feinunze und mit EZB-Kurs in € umgerechnet; '
                  'kein Ankaufspreis für Münzen oder Barren.',
                  style: theme.textTheme.bodySmall),
            if (needsMetalConversion(inst))
              Card(
                color: theme.colorScheme.errorContainer,
                child: ListTile(
                  leading: Icon(Icons.warning_amber, color: theme.colorScheme.onErrorContainer),
                  title: Text('Bewertung nach Börsenkurs statt nach Gewicht',
                      style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                  subtitle: Text(
                      'Münzen und Barren werden je Gramm mit Händlerpreisen bewertet. '
                      '${isOunceFuture(inst.symbol) ? 'Der Kurs ${inst.symbol} gilt je ${futureUnitLabel(inst.symbol)} und wird bisher je Stück angesetzt.' : ''}',
                      style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                  trailing: FilledButton(
                    onPressed: () async {
                      if (await convertToMetal(context, inst)) {
                        if ((appStore.spot[inst.metal] ?? const []).isEmpty) appStore.refreshPrices();
                        if (context.mounted) toast(context, '${inst.name} wird jetzt nach Gewicht bewertet.');
                      }
                    },
                    child: const Text('Umstellen'),
                  ),
                  isThreeLine: true,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              // ab 0.7.0: Knöpfe öffnen Fenster (Buchungen, Händlerpreise, Bewertung); Stichtage springt zur Liste
              ActionChip(
                  avatar: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('Buchungen'),
                  onPressed: () => openTxnTable(context, inst)),
              if (metalPos)
                ActionChip(
                    avatar: const Icon(Icons.storefront, size: 18),
                    label: const Text('Händlerpreise'),
                    onPressed: () => _dealerPrices(inst)),
              ActionChip(avatar: const Icon(Icons.event, size: 18), label: const Text('Stichtage'), onPressed: () => _jump(_kPrices)),
              if (metalPos)
                ActionChip(
                    avatar: const Icon(Icons.balance, size: 18),
                    label: const Text('Bewertung'),
                    onPressed: () => openLotValuation(context, inst)),
            ]),
            const SizedBox(height: 12),
            _resultCard(context, appStore.resultOf(inst), qty),
            const SizedBox(height: 8),
            _costCard(context, inst, qty),
            Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
              icon: const Icon(Icons.widgets_outlined),
              label: const Text('Als Widget übernehmen'),
              onPressed: () => openWidgetEditor(context, preset: TileConfig(
                  id: appStore.newId(), type: 'KURSCHART', instrumentId: inst.id,
                  range: range, cells: '4x3', size: 'L')),
            )),
            const SizedBox(height: 12),
            ChartPeriod(value: range, onChanged: (v) => setState(() => range = v)),
            const SizedBox(height: 12),
            if (metalPos && appStore.curveOf(inst) != null)
              _metalChart(context, inst, appStore.curveOf(inst)!)
            else
              DateLineChart(lines: [ChartLine(inst.name, theme.colorScheme.primary, ser)], events: [
                for (final t in appStore.tradesOf(inst))
                  if (!t.date.isBefore(rangeStart(range, now)))
                    ChartMarker(t.date, appStore.tradeUnitPrice(inst, t), tradeColor(t.buy, t.gain)),
              ]),
            const SizedBox(height: 8),
            Text(_info(inst), style: theme.textTheme.bodySmall),
            if (inst.valuation == 'KURS' && (txs.isNotEmpty || mps.isNotEmpty))
              Text('Stichtagspreise haben Vorrang. Wo Onlinekurse fehlen, zeigt die Linie auch Buchungspreise. '
                  'Die Verbindung zwischen Punkten ist kein Kursnachweis.', style: theme.textTheme.bodySmall),
            if (metalPos) ...[
              const SizedBox(height: 12),
              KeyedSubtree(key: _kMetal, child: _metalCard(context, inst, qty)),
            ],
            const Divider(height: 32),
            Row(key: _kTx, children: [
              Expanded(child: Text('Buchungen', style: theme.textTheme.titleMedium)),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Buchung'),
                onPressed: () async {
                  final t = await editTxn(context, instrumentId: inst.id);
                  if (t == null) return;
                  appStore.upsertTxn(t);
                  await appStore.commit();
                },
              ),
            ]),
            if (txs.isEmpty) const Text('Keine Buchungen.'),
            for (final t in txs)
              ListTile(
                dense: true,
                title: Text('${deDay(t.date)} · ${txnLabels[t.type] ?? t.type}'),
                subtitle: Text('${numToField(t.quantity)} × ${fmtEur(t.price)} = ${fmtEur(t.quantity * t.price)}'
                    '${metalPos && (t.fineGrams > 0 ? t.fineGrams : inst.fineGrams) > 0 && (t.type == 'KAUF' || t.type == 'VERKAUF') ? ' · ${fmtWeight(t.quantity * (t.fineGrams > 0 ? t.fineGrams : inst.fineGrams))} fein · ${fmtEur(t.price / (t.fineGrams > 0 ? t.fineGrams : inst.fineGrams))}/g' : ''}'
                    '${metalPos && (t.type == 'KAUF' || t.type == 'VERKAUF') && !t.asQuote ? ' · kein Stichtag' : ''}'
                    '${t.article.isNotEmpty ? ' · ${t.article}' : ''}'
                    '${t.fineGrams > 0 ? ' · ${numToField(t.fineGrams)} g fein/Stück' : ''}'
                    '${t.fees != 0 ? ' · Gebühren ${fmtEur(t.fees)}' : ''}${t.note.isEmpty ? '' : ' · ${t.note}'}'),
                onTap: () async {
                  final n = await editTxn(context, existing: t);
                  if (n == null) return;
                  appStore.upsertTxn(n);
                  await appStore.commit();
                },
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirm(context, 'Buchung löschen?', '${deDay(t.date)} ${txnLabels[t.type]}')) return;
                    appStore.transactions.removeWhere((x) => x.id == t.id);
                    await appStore.commit();
                  },
                ),
              ),
            if (metalPos) ...[
              const Divider(height: 32),
              Row(key: _kQuotes, children: [
                Expanded(child: Text('Händlerpreise ${metalLabels[inst.metal] ?? ''}', style: theme.textTheme.titleMedium)),
                TextButton.icon(
                  icon: const Icon(Icons.storefront),
                  label: const Text('Abrufen'),
                  onPressed: () => _dealerPrices(inst),
                ),
                IconButton(
                  tooltip: 'Einzelnen Händlerpreis erfassen',
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    final q = await editDealerQuote(context, instrumentId: inst.id, metal: inst.metal);
                    if (q == null) return;
                    appStore.upsertDealerQuote(q);
                    await appStore.commit();
                  },
                ),
              ]),
              Text(
                  'Eigene Preise dieser Position und Preise je Metall in derselben Gewichtsklasse '
                  '(${sizes.where((g) => g > 0).map((g) => '${numToField(g)} g').join(', ')} ±5 %).'
                  '${otherQuotes > 0 ? ' $otherQuotes weitere Preise anderer Größen fließen nur in die Spanne ein.' : ''}',
                  style: theme.textTheme.bodySmall),
              if (quotes.isEmpty) const Text('Keine Händlerpreise in dieser Gewichtsklasse.'),
              for (final q in shownQuotes)
                ListTile(
                  dense: true,
                  title: Text('${deDay(q.date)} · ${q.article.isEmpty ? '–' : q.article} · ${numToField(q.fineGrams)} g'
                      '${q.instrumentId.isEmpty ? ' · je Metall' : ' · nur diese Position'}'),
                  subtitle: Text(_quoteLine(q)),
                  onTap: () async {
                    final n = await editDealerQuote(context, existing: q);
                    if (n == null) return;
                    appStore.upsertDealerQuote(n);
                    await appStore.commit();
                  },
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await confirm(context, 'Händlerpreis löschen?', '${deDay(q.date)} ${q.article}')) return;
                      appStore.dealerQuotes.removeWhere((x) => x.id == q.id);
                      await appStore.commit();
                    },
                  ),
                ),
              if (quotes.length > shownQuotes.length || allQuotes && quotes.length > 8)
                TextButton(
                  onPressed: () => setState(() => allQuotes = !allQuotes),
                  child: Text(allQuotes ? 'Weniger anzeigen' : 'Alle ${quotes.length} anzeigen'),
                ),
            ],
            const Divider(height: 32),
            Row(key: _kPrices, children: [
              Expanded(child: Text('Stichtagspreise', style: theme.textTheme.titleMedium)),
              if (metalPos)
                TextButton.icon(
                  icon: const Icon(Icons.storefront),
                  label: const Text('Händlerpreise'),
                  onPressed: () => _dealerPrices(inst),
                ),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Preis'),
                onPressed: () async {
                  final p = await editManualPrice(context, instrumentId: inst.id);
                  if (p == null) return;
                  appStore.upsertManualPrice(p);
                  await appStore.commit();
                },
              ),
            ]),
            if (mps.isEmpty) const Text('Keine Stichtagspreise.'),
            for (final p in mps)
              ListTile(
                dense: true,
                title: Text('${deDay(p.date)} · ${priceKindLabels[p.kind] ?? p.kind}'
                    '${p.article.isNotEmpty && p.article != inst.name ? ' · ${p.article}' : ''}'),
                subtitle: Text(_mpLine(inst, p)),
                onTap: () async {
                  final n = await editManualPrice(context, existing: p);
                  if (n == null) return;
                  appStore.upsertManualPrice(n);
                  await appStore.commit();
                },
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirm(context, 'Stichtagspreis löschen?', deDay(p.date))) return;
                    appStore.manualPrices.removeWhere((x) => x.id == p.id);
                    await appStore.commit();
                  },
                ),
              ),
          ]),
          ),
        );
      },
    );
  }

  Widget _resultCard(BuildContext context, PositionResult r, double qty) {
    // ab 0.9.0 (F5): am Handy Bezeichnung oben, Wert darunter (InfoRow)
    Widget line(String a, String b, {Color? color, bool bold = false}) => InfoRow(a, b, color: color, bold: bold);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          line('Bestand', fmtNum(qty, digits: qty == qty.roundToDouble() ? 0 : 4)),
          line('Invest ohne Gebühren', fmtEur(r.buyNet)),
          line('Invest mit Gebühren', fmtEur(r.buyGross)),
          line('Verkäufe ohne Gebühren (Erlös brutto)', fmtEur(r.saleGross)),
          line('Verkäufe nach Gebühren', fmtEur(r.saleNet)),
          if (r.income != 0) line('Erträge (Dividenden − Gebühren)', fmtEur(r.income)),
          line('Wert heute, wenn alles verkauft würde', fmtEur(r.value)),
          const Divider(),
          line('Gewinn/Verlust gesamt', '${fmtEur(r.gain)} (${fmtPct(r.gainPct)})',
              color: changeColor(context, r.gain >= 0), bold: true),
        ]),
      ),
    );
  }

  /// Einstand nach Durchschnittskosten: Restbestand, realisiert, offen (ab 0.6.0).
  Widget _costCard(BuildContext context, Instrument inst, double qty) {
    final (holdings, sales) = avgCostLedger(appStore.instruments, appStore.sortedTxns, today());
    final h = holdings[inst.id];
    final mySales = sales.where((x) => x.inst.id == inst.id).toList();
    if (h == null && mySales.isEmpty) return const SizedBox.shrink();
    final value = appStore.resultOf(inst).value;
    final cost = h?.cost ?? 0;
    final realised = mySales.fold<double>(0, (a, x) => a + x.gain);
    final grams = appStore.gramsOf(inst); // ab 0.7.0: Summe je Kauf
    Widget line(String a, String b, {Color? color}) => InfoRow(a, b, color: color);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          withWikiHelp(Text('Einstand (Durchschnittskosten)', style: Theme.of(context).textTheme.titleSmall), '',
              id: 'einstand'),
          const SizedBox(height: 4),
          line('Einstand Restbestand inkl. Gebühren', fmtEur(cost)),
          if (inst.valuation == 'METALL' && grams > 0) ...[
            line('Bestand fein', fmtWeight(grams)),
            line('Ø Einstand je Gramm fein', '${fmtEur(cost / grams)}/g'),
          ] else if (qty.abs() > 1e-12)
            line('Ø Einstand je Stück', fmtEur(cost / qty)),
          if (mySales.isNotEmpty)
            line('Realisiert aus ${mySales.length} Verkäufen', fmtEur(realised),
                color: changeColor(context, realised >= 0)),
          if (qty.abs() > 1e-12)
            line('Offen (Wert heute − Einstand)', '${fmtEur(value - cost)} (${fmtPct(cost > 0 ? value / cost - 1 : null)})',
                color: changeColor(context, value >= cost)),
        ]),
      ),
    );
  }

  /// Bewertung Edelmetall heute: Online-Preis, Händler verkauft/kauft, Spanne, Hinweise (ab 0.6.0).
  Widget _metalCard(BuildContext context, Instrument inst, double qty) {
    final theme = Theme.of(context);
    final c = appStore.curveOf(inst);
    final sp = appStore.spot[inst.metal];
    final warnings = appStore.warningsOf(inst);
    if (c == null || sp == null) {
      return Text('Metallpreis noch nicht geladen – oben rechts „Kurse aktualisieren“.', style: theme.textTheme.bodySmall);
    }
    final md = metalDayAt(c, today(), sp)!;
    // ab 0.7.0: Werte je Kauf mit eigenem Gewicht summiert
    final lv = appStore.lotValuesOf(inst);
    final grams = lv.fold(0.0, (a, x) => a + x.lot.qty * x.lot.grams);
    final valueBuy = lv.fold(0.0, (a, x) => a + x.value);
    final valueSell = lv.fold(0.0, (a, x) => a + x.replacement);
    final sizes = <double, double>{};
    for (final x in lv) {
      sizes[x.lot.grams] = (sizes[x.lot.grams] ?? 0) + x.lot.qty;
    }
    final sizeText = sizes.entries.map((e) => '${numToField(e.value)} × ${numToField(e.key)} g').join(' + ');
    // ab 0.9.0 (F5): Wert und Zusatz getrennt; am Handy gestapelt statt gequetscht
    Widget line(String a, String b, {String extra = '', bool bold = false}) => InfoRow(a, b, extra: extra, bold: bold);
    const ratioLabels = {
      'STICHTAGE': 'aus deinen Stichtagen',
      'METALL': 'aus Händlerpreisen anderer Größen',
      'PAUSCHAL': 'Pauschalwert (Einstellungen)',
    };
    final basis = appStore.settings.metalBasis;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          withWikiHelp(
              Text('Bewertung ${metalLabels[inst.metal] ?? ''} · ${c.online ? 'Online-Beschaffung' : 'lokale Beschaffung'}',
                  style: theme.textTheme.titleSmall),
              '',
              id: 'haendlerpreise'),
          const SizedBox(height: 4),
          line('Bestand fein', fmtWeight(grams), extra: sizeText),
          // ab 0.8.1: Stand und Quelle des Online-Kurses, Warnung wenn älter als 4 Tage
          line(
              'Online-Preis',
              '${fmtEur(md.online)}/g',
              extra: [
                '${fmtEur(md.online * metalUnitG(inst.metal))}/${metalUnitLabel(inst.metal)}',
                if (sp.isNotEmpty) 'Stand ${deDay(sp.last.date)}',
                if (sp.isNotEmpty) appStore.spotSource[inst.metal] ?? metalSymbols[inst.metal] ?? '',
                if (sp.isNotEmpty && DateTime.now().toUtc().difference(sp.last.date).inDays > 4) 'veraltet',
              ].where((x) => x.isNotEmpty).join(' · ')),
          if (!c.online) ...[
            line('Händler verkauft · kauft${sizes.length > 1 ? ' (${numToField(appStore.mainGramsOf(inst))} g)' : ''}',
                '${fmtEur(md.sell)} · ${fmtEur(md.buy)} je g',
                extra: '${fmtPct(md.sell / md.online - 1)} · ${fmtPct(md.buy / md.online - 1)} zum Online-Preis'),
            line('Spanne Ankauf/Verkauf', '${fmtNum(c.spread * 100, digits: 1)} %', extra: ratioLabels[c.ratioSource] ?? ''),
            line('Grundlage heute', methodLabels[md.method] ?? md.method,
                extra: '${c.anchors.length} Stichtag${c.anchors.length == 1 ? '' : 'e'} · Erklärung: Wissen › Stichtage'),
            const Divider(),
            line('Verkaufswert (Händler kauft, Summe je Kauf)', fmtEur(valueBuy), bold: basis == 'ANKAUF'),
            line('Wiederbeschaffungswert (Händler verkauft)', fmtEur(valueSell),
                extra: 'Spanne gesamt ${fmtEur(valueSell - valueBuy)}', bold: basis == 'VERKAUF'),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.table_chart_outlined),
                label: const Text('Bewertung je Kauf'),
                onPressed: () => openLotValuation(context, inst),
              ),
            ),
          ],
          for (final w in warnings)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.warning_amber, size: 18, color: theme.colorScheme.error),
                const SizedBox(width: 6),
                Expanded(child: Text(w, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))),
              ]),
            ),
        ]),
      ),
    );
  }

  /// Drei Linien: Online, Händler verkauft, Händler kauft; gestrichelt = Pauschale oder fortgeschrieben.
  Widget _metalChart(BuildContext context, Instrument inst, MetalCurve c) {
    final theme = Theme.of(context);
    final sp = appStore.spot[inst.metal]!;
    final now = today();
    final txsAsc = appStore.sortedTxns.where((t) => t.instrumentId == inst.id).toList();
    var from = rangeStart(range, now);
    if (range == 'MAX') from = txsAsc.firstOrNull?.date ?? sp.first.date;
    final days = metalLines(c, sp, from, now, chartPointsPerYear(range, appStore.settings.pointsPerYear));
    double mult(DateTime d) => switch (unit) {
          'STUECK' => appStore.mainGramsOf(inst),
          'GESAMT' => metalGrams(inst, txsAsc, d),
          _ => 1.0,
        };
    // ab 0.9.1: drei Arten – echt (durchgezogen), geschätzt (gestrichelt), übertragen (gepunktet)
    int kind(MetalDay m) => switch (m.method) {
          'PAUSCHAL' || 'FORTGESCHRIEBEN' => 1,
          'UEBERTRAGEN' => 2,
          _ => 0,
        };
    List<List<PricePoint>> split(double Function(MetalDay) v) {
      final out = [<PricePoint>[], <PricePoint>[], <PricePoint>[]];
      for (var i = 0; i < days.length; i++) {
        final m = days[i];
        final val = v(m) * mult(m.date);
        final k = kind(m);
        final kp = i > 0 ? kind(days[i - 1]) : -1, kn = i + 1 < days.length ? kind(days[i + 1]) : -1;
        for (var j = 0; j < 3; j++) {
          // Übergänge verbinden: ein Punkt gehört auch zur Nachbarart, damit keine Lücke entsteht
          final on = k == j || (j > 0 && (kp == j || kn == j));
          out[j].add(PricePoint(m.date, on ? val : double.nan));
        }
      }
      return out;
    }

    final cOnline = theme.colorScheme.outline;
    final cSell = Colors.orange.shade700;
    final cBuy = Colors.teal.shade600;
    final sell = split((m) => m.sell);
    final buy = split((m) => m.buy);
    final lines = <ChartLine>[
      ChartLine('Online-Preis', cOnline, [for (final m in days) PricePoint(m.date, m.online * mult(m.date))], width: 1.5),
      if (!c.online) ...[
        ChartLine('Händler verkauft', cSell, sell[0]),
        ChartLine('', cSell, sell[1], dash: const [6, 4], legend: false),
        ChartLine('', cSell, sell[2], dash: const [2, 3], legend: false),
        ChartLine('Händler kauft', cBuy, buy[0], width: 2.5),
        ChartLine('', cBuy, buy[1], dash: const [6, 4], legend: false, width: 2.5),
        ChartLine('', cBuy, buy[2], dash: const [2, 3], legend: false, width: 2.5),
      ],
    ];
    final markers = <ChartMarker>[];
    // ab 0.7.3: alle Käufe und Verkäufe der Position (vorher nur Stichtage der Hauptgröße – daher fehlten Käufe
    // anderer Größen). Preis je Gramm × Einheit des Charts (je g, je Stück der Hauptgröße, Gesamtbestand).
    final events = <ChartMarker>[
      for (final t in appStore.tradesOf(inst))
        if (t.grams > 0 && !t.date.isBefore(from))
          ChartMarker(t.date, t.price / t.grams * mult(t.buy ? t.date : t.date.subtract(const Duration(days: 1))),
              tradeColor(t.buy, t.gain)),
    ];
    if (!c.online) {
      for (final a in c.anchors) {
        if (a.date.isBefore(from) || a.date.isAfter(now)) continue;
        final o = spotAt(sp, a.date);
        if (o == null) continue;
        final k = mult(a.date);
        final shape = a.kinds.contains('MANUELL') ? 'RAUTE' : (a.kinds.contains('HAENDLER') ? 'DREIECK' : null);
        if (shape != null) {
          if (a.filled != 'SELL') markers.add(ChartMarker(a.date, a.sell! * o * k, cSell, shape: shape));
          if (a.filled != 'BUY') markers.add(ChartMarker(a.date, a.buy! * o * k, cBuy, shape: shape));
        }
      }
    }
    final small = theme.textTheme.labelSmall;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'G', label: Text('je g')),
          ButtonSegment(value: 'STUECK', label: Text('je Stück')),
          ButtonSegment(value: 'GESAMT', label: Text('Gesamt')),
        ],
        selected: {unit},
        onSelectionChanged: (s) => setState(() => unit = s.first),
      ),
      const SizedBox(height: 8),
      DateLineChart(lines: lines, markers: markers, events: events, yLabel: (v) => compactNum(v)),
      if (!c.online) ...[
        Text('◆ Stichtag manuell · ▲ Händlerpreis · gestrichelt = Pauschale bzw. letzter Stichtag fortgeschrieben · '
            'gepunktet = Entwicklung anderer Größen übertragen',
            style: small),
        if (_curveHint(inst, c) case final h?) Text(h, style: small),
      ],
    ]);
  }

  /// Ab 0.9.1: woher die Händlerlinien heute kommen und welche Preise nicht in die Kurve gehen.
  String? _curveHint(Instrument inst, MetalCurve c) {
    final g = appStore.mainGramsOf(inst);
    final size = '${numToField(g)} g';
    final parts = <String>[];
    if (c.anchors.isEmpty) {
      parts.add('Für die Gewichtsklasse $size (±5 %) gibt es noch keinen Stichtag – es gelten die Pauschalwerte.');
    } else {
      final last = c.anchors.last;
      final now = today();
      if (now.isAfter(last.date)) {
        final until = c.trendUntil;
        parts.add(until != null
            ? 'Letzter Stichtag Gewichtsklasse $size: ${deDay(last.date)}; danach Entwicklung anderer Größen '
                'übertragen (bis ${deDay(until)}).'
            : 'Letzter Stichtag Gewichtsklasse $size: ${deDay(last.date)} – danach fortgeschrieben '
                '(Aufschlag × Online-Preis).');
      }
      if (c.fromOtherSizes) parts.add('Stichtage stammen aus anderen Größen der Position.');
    }
    final sizes = metalSizesOf(inst, appStore.sortedTxns);
    final ignored = appStore.dealerQuotes
        .where((q) =>
            q.instrumentId.isEmpty && q.metal == inst.metal && !sizes.any((s) => sameWeightClass(q.fineGrams, s)))
        .length;
    if (ignored > 0) parts.add('$ignored Händlerpreise für Größen, die nicht im Bestand sind, zählen nur für die Spanne.');
    return parts.isEmpty ? null : parts.join(' ');
  }

  String _mpLine(Instrument inst, ManualPrice p) {
    final parts = <String>[fmtEur(p.price), if (p.source.isNotEmpty) p.source];
    if (inst.valuation == 'METALL') {
      final g = p.fineGrams > 0 ? p.fineGrams : inst.fineGrams;
      final o = p.onlineEurPerGram ?? appStore.spotPerGram(inst.metal, p.date);
      if (g > 0) parts.insert(1, '${numToField(g)} g · ${fmtEur(p.price / g)}/g');
      if (g > 0 && o != null) parts.insert(2, '${fmtPct(p.price / g / o - 1)} zum Online-Preis');
    }
    return parts.join(' · ');
  }

  String _quoteLine(DealerQuote q) {
    final g = q.fineGrams;
    final spot = q.onlineEurPerGram ?? appStore.spotPerGram(q.metal, q.date);
    final parts = <String>[
      if (q.sell != null) 'verkauft ${fmtEur(q.sell)} (${fmtEur(q.sell! / g)}/g${spot == null ? '' : ', ${fmtPct(q.sell! / g / spot - 1)}'})',
      if (q.buy != null) 'kauft ${fmtEur(q.buy)} (${fmtEur(q.buy! / g)}/g${spot == null ? '' : ', ${fmtPct(q.buy! / g / spot - 1)}'})',
      if (q.buy != null && q.sell != null) 'Spanne ${fmtNum((1 - q.buy! / q.sell!) * 100, digits: 1)} %',
      if (spot != null) 'Online ${fmtEur(spot)}/g',
      if (q.dealer.isNotEmpty) q.dealer,
    ];
    return parts.join(' · ');
  }

  String _info(Instrument i) {
    final parts = <String>[
      kindLabels[i.kind] ?? i.kind,
      valuationLabels[i.valuation] ?? i.valuation,
      if (i.isin.isNotEmpty) 'ISIN ${i.isin}',
      if (i.symbol.isNotEmpty) 'Symbol ${i.symbol}',
      if (i.metal.isNotEmpty) '${metalLabels[i.metal]} ${numToField(i.fineGrams)} g fein',
      if (i.valuation == 'KURS' && i.currency != 'EUR') 'Kurse in ${i.currency}, umgerechnet mit EZB-Kurs',
    ];
    return parts.join(' · ');
  }
}
