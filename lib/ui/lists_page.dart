// Reiter „Listen“ (ab 0.5.1, vor „Entwicklung“): Bestand, Favoriten und eigene Listen
// (z. B. Rohstoffe, ETF-Portfolio, KI-Aktien, Krypto) mit Veränderung 1T/1W/1M/1J, Verlauf und Ampel.

import 'package:flutter/material.dart';

import '../core/analysis.dart';
import '../core/lists.dart';
import '../core/models.dart';
import '../core/providers.dart';
import '../core/store.dart';
import 'common.dart';
import 'company_page.dart';
import 'compare_page.dart';
import 'files.dart';
import 'instrument_page.dart';
import 'widget_editor.dart';

class ListsPage extends StatefulWidget {
  const ListsPage({super.key});
  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  String _listId = listFavoriten;
  String _period = '1T';
  bool _busy = false;

  Future<void> _newList() async {
    final res = await showDialog<CompareGroup>(context: context, builder: (_) => const CompareGroupDialog());
    if (res == null) return;
    appStore.compareGroups.add(res);
    setState(() => _listId = res.id);
    await _loadMissing(res.instrumentIds);
    await appStore.commit();
  }

  Future<void> _editList() async {
    final g = appStore.groupById(_listId);
    if (g == null) return;
    final res = await showDialog<CompareGroup>(context: context, builder: (_) => CompareGroupDialog(existing: g));
    if (res == null) return;
    await _loadMissing(res.instrumentIds);
    await appStore.commit();
  }

  Future<void> _deleteList() async {
    final g = appStore.groupById(_listId);
    if (g == null) return;
    if (!await confirm(context, 'Liste löschen?', '„${g.name}“ entfernen? Bestand und Buchungen bleiben unverändert.')) {
      return;
    }
    appStore.compareGroups.remove(g);
    for (final t in appStore.tiles.where((t) => (t.type == 'LISTE' || t.type == 'VERGLEICH') && t.instrumentId == g.id).toList()) {
      appStore.deleteTile(t.id);
    }
    setState(() => _listId = listFavoriten);
    await appStore.commit();
  }

  Future<void> _loadMissing(Iterable<String> ids) async {
    final missing = [
      for (final id in ids)
        if (appStore.instruments[id] != null &&
            appStore.instruments[id]!.valuation == 'KURS' &&
            (appStore.series[id]?.isEmpty ?? true))
          appStore.instruments[id]!
    ];
    if (missing.isEmpty) return;
    setState(() => _busy = true);
    final err = await appStore.refreshInstruments(missing);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) toast(context, 'Nicht alle Kurse geladen:\n$err');
  }

  /// Wert suchen (Yahoo) und zur Liste hinzufügen; bei „Favoriten“ als Favorit markieren.
  Future<void> _addValue() async {
    if (_listId == listBestand) {
      toast(context, 'Der Bestand ergibt sich aus den Buchungen – bitte unter „Bestand“ eine Buchung erfassen.');
      return;
    }
    final hit = await showDialog<SymbolHit>(context: context, builder: (_) => const SymbolSearchDialog());
    if (hit == null) return;
    final inst = appStore.instrumentForHit(hit);
    if (inst.kind == 'AKTIE') inst.kind = kindFromQuoteType(hit.type);
    if (_listId == listFavoriten) {
      inst.favorite = true;
    } else {
      final g = appStore.groupById(_listId);
      if (g == null) return;
      if (g.instrumentIds.length >= compareGroupMax) {
        if (mounted) toast(context, 'Höchstens $compareGroupMax Werte je Liste.');
        return;
      }
      if (!g.instrumentIds.contains(inst.id)) g.instrumentIds.add(inst.id);
    }
    await _loadMissing([inst.id]);
    await appStore.commit();
  }

  Future<void> _remove(Instrument i) async {
    if (_listId == listBestand) return;
    if (_listId == listFavoriten) {
      i.favorite = false;
    } else {
      appStore.groupById(_listId)?.instrumentIds.remove(i.id);
    }
    await appStore.commit();
  }

  Future<void> _asWidget() async {
    final t = TileConfig(
      id: appStore.newId(),
      type: 'LISTE',
      instrumentId: _listId,
      range: _period,
      size: 'M',
      cells: '4x2',
      layout: 'ZEILEN',
    );
    await openWidgetEditor(context, preset: t);
  }

  Future<void> _exportCsv() async {
    try {
      final p = await saveTextFile('listen_${isoDay(today())}.csv', appStore.exportListsCsv());
      if (p != null && mounted) toast(context, 'Gespeichert: $p');
    } catch (e) {
      if (mounted) toast(context, 'Export fehlgeschlagen: $e');
    }
  }

  Future<void> _importCsv() async {
    try {
      final text = await pickTextFile(['csv', 'txt']);
      if (text == null) return;
      final msg = appStore.importListsCsv(text);
      await appStore.commit();
      if (mounted) toast(context, msg);
      await _loadMissing(appStore.compareGroups.expand((g) => g.instrumentIds));
    } catch (e) {
      if (mounted) toast(context, 'Import fehlgeschlagen: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final lists = allLists(appStore);
        if (!lists.any((l) => l.$1 == _listId)) _listId = listFavoriten;
        final members = listMembers(appStore, _listId);
        final lines = [for (final i in members) listLine(appStore, i)];
        final own = !isFixedList(_listId);
        final ch = [for (final l in lines) l.change[_period]].whereType<double>().toList();
        final avg = ch.isEmpty ? null : ch.reduce((a, b) => a + b) / ch.length;
        return Scaffold(
          body: ListView(padding: pagePadding(context, all: 12), children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (id, name) in lists)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: Icon(
                          id == listBestand
                              ? Icons.account_balance_wallet_outlined
                              : id == listFavoriten
                                  ? Icons.star_outline
                                  : Icons.list_alt,
                          size: 18),
                      label: Text(name),
                      selected: id == _listId,
                      onSelected: (_) => setState(() => _listId = id),
                    ),
                  ),
                ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Neue Liste'), onPressed: _newList),
              ]),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [for (final p in listPeriods) ButtonSegment(value: p, label: Text(p))],
                selected: {_period},
                onSelectionChanged: (s) => setState(() => _period = s.first),
              ),
              if (_listId != listBestand)
                FilledButton.tonalIcon(icon: const Icon(Icons.search), label: const Text('Wert hinzufügen'), onPressed: _addValue),
              OutlinedButton.icon(
                icon: const Icon(Icons.stacked_line_chart),
                label: const Text('Vergleichen'),
                onPressed: members.isEmpty
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => Scaffold(
                                appBar: AppBar(title: Text('Vergleich: ${listName(appStore, _listId)}')),
                                body: ComparisonAnalysis(listId: _listId)))),
              ),
              OutlinedButton.icon(
                  icon: const Icon(Icons.widgets_outlined), label: const Text('Als Widget'), onPressed: _asWidget),
              // ab 0.10.0: Firmenbewertung für alle Aktien dieser Liste bzw. der Favoriten
              if (own || _listId == listFavoriten)
                FilterChip(
                  avatar: const Icon(Icons.business, size: 18),
                  label: const Text('Firmenbewertung für alle Aktien'),
                  selected: _listId == listFavoriten
                      ? appStore.settings.companyFavorites
                      : (appStore.groupById(_listId)?.companyAll ?? false),
                  onSelected: (on) async {
                    if (_listId == listFavoriten) {
                      appStore.settings.companyFavorites = on;
                    } else {
                      appStore.groupById(_listId)?.companyAll = on;
                    }
                    await appStore.commit();
                  },
                ),
              PopupMenuButton<String>(
                tooltip: 'Weitere',
                onSelected: (v) => switch (v) {
                  'bearbeiten' => _editList(),
                  'loeschen' => _deleteList(),
                  'export' => _exportCsv(),
                  'import' => _importCsv(),
                  _ => null,
                },
                itemBuilder: (_) => [
                  if (own) const PopupMenuItem(value: 'bearbeiten', child: Text('Liste bearbeiten')),
                  if (own) const PopupMenuItem(value: 'loeschen', child: Text('Liste löschen')),
                  const PopupMenuItem(value: 'import', child: Text('Listen importieren (CSV)')),
                  const PopupMenuItem(value: 'export', child: Text('Listen exportieren (CSV)')),
                ],
              ),
              if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 12),
            Text(
                '${listName(appStore, _listId)} · ${members.length} Werte'
                '${avg == null ? '' : ' · Ø ${fmtPct(avg)} (${_period})'}',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            if (members.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_listId == listBestand
                    ? 'Noch kein Bestand – Buchungen unter „Bestand“ erfassen.'
                    : _listId == listFavoriten
                        ? 'Noch keine Favoriten – „Wert hinzufügen“ oder in einer Position „Favorit“ einschalten.'
                        : 'Diese Liste ist leer – „Wert hinzufügen“.'),
              ),
            for (final l in lines) _row(context, l),
            const SizedBox(height: 12),
            Text(
                'Ampel aus fünf technischen Regeln (Trend, gleitende Durchschnitte, RSI, MACD) – mechanische Auswertung, '
                'keine Anlageberatung. Tippen öffnet den Wert${own || _listId == listFavoriten ? ', lange drücken entfernt ihn aus der Liste' : ''}.',
                style: theme.textTheme.bodySmall),
          ]),
        );
      },
    );
  }

  Widget _row(BuildContext context, ListLine l) {
    final theme = Theme.of(context);
    final c = l.change[_period];
    final ampel = switch (l.verdict) {
      'KAUFEN' => changeColor(context, true),
      'VERKAUFEN' => changeColor(context, false),
      '' => Colors.transparent,
      _ => theme.colorScheme.onSurfaceVariant,
    };
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InstrumentPage(id: l.inst.id))),
      onLongPress: () async {
        if (_listId == listBestand) return;
        if (await confirm(context, 'Aus Liste entfernen?', '„${l.inst.name}“ aus „${listName(appStore, _listId)}“ entfernen?')) {
          await _remove(l.inst);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(children: [
          Tooltip(
            message: l.verdict.isEmpty ? 'zu wenig Kurse für die Ampel' : '${verdictLabels[l.verdict] ?? l.verdict} (${l.score >= 0 ? '+' : ''}${l.score})',
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: ampel, shape: BoxShape.circle, border: Border.all(color: theme.dividerColor)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.inst.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
              Text(
                  [
                    if (l.inst.symbol.isNotEmpty) l.inst.symbol,
                    assetClassOf(l.inst),
                    for (final p in listPeriods)
                      if (p != _period) '$p ${fmtPct(l.change[p])}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall),
            ]),
          ),
          // ab 0.10.0: Firmenbewertung je Aktie ein/aus; lange drücken öffnet die Firmenseite
          if (l.inst.kind == 'AKTIE')
            GestureDetector(
              onLongPress: appStore.companyEnabled(l.inst)
                  ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => CompanyPage(instrumentId: l.inst.id)))
                  : null,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: appStore.companyViaList(l.inst)
                    ? 'Firmenbewertung über die Liste/Favoriten eingeschaltet'
                    : (l.inst.companyAnalysis ? 'Firmenbewertung aus' : 'Firmenbewertung ein (Analysen › Firmen)'),
                icon: Icon(appStore.companyEnabled(l.inst) ? Icons.business : Icons.business_outlined,
                    size: 20,
                    color: appStore.companyEnabled(l.inst) ? theme.colorScheme.primary : theme.colorScheme.outline),
                onPressed: appStore.companyViaList(l.inst)
                    ? null
                    : () async {
                        l.inst.companyAnalysis = !l.inst.companyAnalysis;
                        await appStore.commit();
                      },
              ),
            ),
          if (l.spark.length >= 2)
            SizedBox(
                width: 70,
                height: 28,
                child: Sparkline(values: l.spark, color: changeColor(context, l.spark.last >= l.spark.first))),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtEur(l.price), style: theme.textTheme.bodyMedium),
              Text(fmtPct(c),
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: changeColor(context, c == null ? null : c >= 0), fontWeight: FontWeight.w600)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Suche nach Aktien, ETF, Rohstoffen und Krypto (Yahoo) – auch für den Widget-Editor.
class SymbolSearchDialog extends StatefulWidget {
  const SymbolSearchDialog({super.key});
  @override
  State<SymbolSearchDialog> createState() => _SymbolSearchDialogState();
}

class _SymbolSearchDialogState extends State<SymbolSearchDialog> {
  final _q = TextEditingController();
  List<SymbolHit> _hits = [];
  bool _busy = false;
  String? _error;

  Future<void> _search() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final hits = await appStore.searchSymbols(_q.text);
      if (mounted) setState(() => _hits = hits);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Wert suchen'),
      content: SizedBox(
        width: 460,
        height: 380,
        child: Column(children: [
          TextField(
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Name, ISIN oder Kürzel',
              hintText: 'z. B. Nvidia, AMD, IE00B4L5Y983, BTC-EUR',
              suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
            ),
          ),
          const SizedBox(height: 8),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text('Suche fehlgeschlagen: $_error'),
          if (!_busy && _hits.isEmpty && _error == null)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Nicht börsennotierte Firmen (z. B. OpenAI) haben keinen Kurs und lassen sich nicht vergleichen.'),
            ),
          Expanded(
            child: ListView(children: [
              for (final h in _hits)
                ListTile(
                  dense: true,
                  title: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${h.symbol}${h.providerSymbol.isNotEmpty && h.providerSymbol != h.symbol ? ' (${h.providerSymbol})' : ''}'
                      ' · ${h.exchange} · ${h.type}'),
                  onTap: () => Navigator.pop(context, h),
                ),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen'))],
    );
  }
}
