import 'dart:math';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/providers.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import 'common.dart';
import 'company_page.dart';
import 'compare_page.dart';
import 'forms.dart';
import 'history_page.dart';
import 'analysis_page.dart';
import 'instrument_page.dart';
import 'lists_page.dart';
import 'metal_tables.dart';
import 'reports_page.dart';
import 'wiki_page.dart';
import 'news_page.dart';
import 'themes.dart';

/// Übersicht: mehrere Dashboards, jedes mit frei gewählten Kacheln.
/// Dieselben Kacheln sind einzeln als Android- und KDE-Widget wählbar.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  String? _dashId;
  bool _editing = false; // ab 0.8.0: Bearbeiten-Modus (sortieren, Größe, entfernen)

  Dashboard? get _dash {
    if (appStore.dashboards.isEmpty) return null;
    return appStore.dashboards.firstWhere((d) => d.id == _dashId, orElse: () => appStore.dashboards.first);
  }

  Future<void> _newDashboard() async {
    final name = await askText(context, 'Neues Dashboard', 'Name', '');
    if (name == null || name.isEmpty) return;
    final d = Dashboard(id: appStore.newId(), name: name);
    appStore.dashboards.add(d);
    setState(() => _dashId = d.id);
    await appStore.commit();
  }

  Future<void> _menu(String action) async {
    final d = _dash;
    if (d == null) return;
    switch (action) {
      case 'neu':
        await _newDashboard();
      case 'umbenennen':
        final name = await askText(context, 'Dashboard umbenennen', 'Name', d.name);
        if (name == null || name.isEmpty) return;
        d.name = name;
        await appStore.commit();
      case 'vorhandene':
        await _addExisting(d);
      case 'loeschen':
        if (appStore.dashboards.length <= 1) {
          toast(context, 'Das letzte Dashboard kann nicht gelöscht werden.');
          return;
        }
        if (!await confirm(context, 'Dashboard löschen?',
            '„${d.name}“ entfernen? Die Kacheln bleiben erhalten und sind weiter als Widget wählbar.')) {
          return;
        }
        appStore.dashboards.remove(d);
        setState(() => _dashId = null);
        await appStore.commit();
    }
  }

  Future<void> _addExisting(Dashboard d) async {
    final candidates = appStore.tiles.where((t) => !d.tileIds.contains(t.id)).toList();
    if (candidates.isEmpty) {
      toast(context, 'Alle Kacheln sind bereits in diesem Dashboard.');
      return;
    }
    final snap = appStore.snapshot;
    String label(TileConfig t) {
      final tiles = (snap?['tiles'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final m = tiles.where((x) => x['id'] == t.id);
      return m.isEmpty ? (tileTypeLabels[t.type] ?? t.type) : '${m.first['title']} – ${tileTypeLabels[t.type]}';
    }

    final picked = await showDialog<TileConfig>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Vorhandene Kachel hinzufügen'),
        children: [
          for (final t in candidates) SimpleDialogOption(onPressed: () => Navigator.pop(c, t), child: Text(label(t))),
        ],
      ),
    );
    if (picked == null) return;
    d.tileIds.add(picked.id);
    await appStore.commit();
  }

  Future<void> _edit(TileConfig? existing) async {
    final r = await editTile(context, existing, _dash?.id);
    if (r == null) return;
    await applyTileResult(r, existing);
  }

  void _open(TileConfig cfg) {
    if (cfg.type == 'FIRMA') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => CompanyPage(
          instrumentId: cfg.instrumentId, initialModule: cfg.module,
          initialRange: cfg.range, scenarioId: cfg.scenarioId)));
      return;
    }
    if ((cfg.type == 'EINZELWERT' || cfg.type == 'KURSCHART' || cfg.type == 'KURS_BENCH') && appStore.instruments.containsKey(cfg.instrumentId)) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => InstrumentPage(id: cfg.instrumentId, initialRange: cfg.range)));
    } else if ((cfg.type == 'ANALYSE' || cfg.type == 'AMPEL' || cfg.type == 'SPEZIAL') && appStore.instruments.containsKey(cfg.instrumentId)) {
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => AnalysisPage(instrumentId: cfg.instrumentId, standalone: true, preset: cfg)));
    } else if (cfg.type == 'VERGLEICH' && appStore.groupById(cfg.instrumentId) != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Vergleich')),
          body: ComparisonAnalysis(listId: cfg.instrumentId, initialRange: cfg.range))));
    } else if (cfg.type == 'NACHRICHTEN') {
      Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => cfg.instrumentId.isEmpty
                  ? Scaffold(appBar: AppBar(title: const Text('Nachrichten')), body: const NewsPage())
                  : NewsPage(instrumentId: cfg.instrumentId, standalone: true)));
    } else if (cfg.type == 'FUNDAMENTAL' && appStore.instruments.containsKey(cfg.instrumentId)) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => InstrumentPage(id: cfg.instrumentId)));
    } else if (cfg.type == 'ONLINE') {
      _online(cfg);
    } else if (cfg.type == 'EDELMETALL') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const MetalDetailsPage()));
    } else if (cfg.type == 'BERICHTE') {
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Berichte')), body: const ReportsPage())));
    } else if (cfg.type == 'WISSEN') {
      final id = appStore.wikiById(cfg.instrumentId) != null
          ? cfg.instrumentId
          : (appStore.snapshot?['tiles'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .where((t) => t['id'] == cfg.id)
              .map((t) => appStore.wiki.where((a) => a.title == t['headline']).map((a) => a.id).firstOrNull)
              .firstOrNull;
      openWiki(context, id);
    } else if (cfg.type.startsWith('PORTFOLIO') || cfg.type == 'POSITIONEN') {
      Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => Scaffold(appBar: AppBar(title: const Text('Entwicklung')), body: HistoryPage(initialRange: cfg.range))));
    }
  }

  /// Online-Abfrage (ab 0.9.0, Z9): neues Symbol suchen oder mit dem abgefragten Wert weiterarbeiten.
  Future<void> _online(TileConfig cfg) async {
    final inst = appStore.instruments[cfg.instrumentId];
    final choice = inst == null
        ? 'neu'
        : await showModalBottomSheet<String>(
            context: context,
            builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(title: Text(inst.name), subtitle: Text('${inst.symbol} · Quelle Yahoo Finance')),
                ListTile(
                    leading: const Icon(Icons.search), title: const Text('Neue Abfrage'), onTap: () => Navigator.pop(c, 'neu')),
                ListTile(
                    leading: const Icon(Icons.analytics_outlined),
                    title: const Text('Analyse öffnen'),
                    onTap: () => Navigator.pop(c, 'analyse')),
                ListTile(
                    leading: Icon(inst.favorite ? Icons.star : Icons.star_border),
                    title: Text(inst.favorite ? 'Aus Favoriten entfernen' : 'Zu Favoriten'),
                    onTap: () => Navigator.pop(c, 'fav')),
                ListTile(
                    leading: const Icon(Icons.push_pin_outlined),
                    title: const Text('Als Kachel anheften (Einzelwert)'),
                    onTap: () => Navigator.pop(c, 'pin')),
              ]),
            ),
          );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'neu':
        final hit = await showDialog<SymbolHit>(context: context, builder: (_) => const SymbolSearchDialog());
        if (hit == null || !mounted) return;
        final i = appStore.instrumentForHit(hit);
        if (i.kind == 'AKTIE') i.kind = kindFromQuoteType(hit.type);
        cfg.instrumentId = i.id;
        await appStore.commit();
        final err = await appStore.refreshInstruments([i]);
        if (err != null && mounted) toast(context, 'Kurse nicht geladen:\n$err');
      case 'analyse':
        Navigator.push(context, MaterialPageRoute(builder: (_) => AnalysisPage(instrumentId: inst!.id, standalone: true)));
      case 'fav':
        inst!.favorite = !inst.favorite;
        await appStore.commit();
      case 'pin':
        final t = TileConfig(id: appStore.newId(), type: 'EINZELWERT', instrumentId: inst!.id, cells: '2x2');
        appStore.tiles.add(t);
        _dash?.tileIds.add(t.id);
        await appStore.commit();
        if (mounted) toast(context, '${inst.name} als Kachel angeheftet.');
    }
  }

  // ------------------------------------------------------------------ Bearbeiten-Modus (ab 0.8.0)

  Future<void> _move(Dashboard d, String id, int delta) async {
    final i = d.tileIds.indexOf(id);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= d.tileIds.length) return;
    d.tileIds.removeAt(i);
    d.tileIds.insert(j, id);
    await appStore.commit();
  }

  /// Gezogene Kachel vor die Zielkachel setzen.
  Future<void> _dropBefore(Dashboard d, String dragged, String target) async {
    if (dragged == target) return;
    d.tileIds.remove(dragged);
    final j = d.tileIds.indexOf(target);
    d.tileIds.insert(j < 0 ? d.tileIds.length : j, dragged);
    await appStore.commit();
  }

  Future<void> _dropAtEnd(Dashboard d, String dragged) async {
    d.tileIds.remove(dragged);
    d.tileIds.add(dragged);
    await appStore.commit();
  }

  Future<void> _resize(TileConfig t, String cells) async {
    t.cells = fitCells(t.type, cells);
    t.size = sizeForCells(t.cells);
    await appStore.commit();
  }

  Future<void> _removeFromDash(Dashboard d, String id) async {
    d.tileIds.remove(id);
    await appStore.commit();
    if (mounted) toast(context, 'Aus „${d.name}“ entfernt. Die Kachel bleibt als Widget und über „Vorhandene Kachel hinzufügen“ verfügbar.');
  }

  /// Raster: Zellbreite höchstens 190 px, auf dem Handy 4 Spalten über die ganze Breite.


  Widget _tileGrid(Dashboard d, Map<String, Map<String, dynamic>> byId, bool hasImage, double maxW) {
    final g = dashboardGrid(maxW);
    final ids = [for (final id in d.tileIds) if (appStore.tileById(id) != null && byId[id] != null) id];
    final placed = packTiles([for (final id in ids) parseCells(appStore.tileById(id)!.cellsOrDefault)], g.cols);
    var height = 0.0;
    final children = <Widget>[];
    for (var k = 0; k < ids.length; k++) {
      final id = ids[k];
      final t = appStore.tileById(id)!;
      final p = placed[k];
      final w = p.w * g.cw, h = p.h * g.ch;
      height = max(height, (p.y + p.h) * g.ch);
      Widget card = TileCard(
        overImage: hasImage,
        tile: byId[id]!,
        height: h,
        onTap: _editing ? null : () => _open(t),
        onLongPress: _editing ? null : () => setState(() => _editing = true),
      );
      if (_editing) card = _editFrame(d, t, k, ids.length, card, w, h);
      children.add(Positioned(left: p.x * g.cw, top: p.y * g.ch, width: w, height: h, child: card));
    }
    if (_editing) {
      // Ablage am Ende (unter dem Raster)
      children.add(Positioned(
        left: 0,
        top: height + 4,
        width: min(maxW, 2 * g.cw),
        height: g.ch - 8,
        child: DragTarget<String>(
          onAcceptWithDetails: (e) => _dropAtEnd(d, e.data),
          builder: (context, cand, _) => _dropHint(context, cand.isNotEmpty, 'ans Ende'),
        ),
      ));
      height += g.ch;
    }
    return SizedBox(height: height, child: Stack(children: children));
  }

  Widget _dropHint(BuildContext context, bool active, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.all(4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? scheme.tertiary : scheme.outline, width: 2),
        color: active ? scheme.tertiary.withAlpha(30) : null,
      ),
      child: Text('hier ablegen ($text)', style: Theme.of(context).textTheme.labelMedium),
    );
  }

  Widget _editFrame(Dashboard d, TileConfig t, int index, int count, Widget card, double w, double h) {
    final scheme = Theme.of(context).colorScheme;
    Widget iconBtn(IconData icon, String tip, VoidCallback? onPressed) => IconButton.filledTonal(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          onPressed: onPressed,
          icon: Icon(icon),
        );
    final handle = Semantics(
      label: 'Kachel ziehen',
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
          child: Icon(Icons.drag_indicator, size: 20, color: scheme.onPrimaryContainer),
        ),
      ),
    );
    final tools = Wrap(spacing: 2, runSpacing: 2, children: [
      iconBtn(Icons.chevron_left, 'Nach vorne', index > 0 ? () => _move(d, t.id, -1) : null),
      iconBtn(Icons.chevron_right, 'Nach hinten', index < count - 1 ? () => _move(d, t.id, 1) : null),
      PopupMenuButton<String>(
        tooltip: 'Größe',
        onSelected: (c) => _resize(t, c),
        itemBuilder: (_) => [
          for (final c in allCells)
            CheckedPopupMenuItem(
              value: c,
              checked: t.cellsOrDefault == c,
              enabled: cellsFit(t.type, c),
              child: Text(cellsFit(t.type, c) ? cellLabel(c) : '${cellLabel(c)} (zu klein)'),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Chip(label: Text(cellLabel(t.cellsOrDefault)), visualDensity: VisualDensity.compact),
        ),
      ),
      iconBtn(Icons.tune, 'Bearbeiten', () => _edit(t)),
      iconBtn(Icons.close, 'Aus diesem Dashboard entfernen', () => _removeFromDash(d, t.id)),
    ]);
    return DragTarget<String>(
      onWillAcceptWithDetails: (e) => e.data != t.id,
      onAcceptWithDetails: (e) => _dropBefore(d, e.data, t.id),
      builder: (context, cand, _) => Stack(children: [
        Positioned.fill(child: IgnorePointer(child: Opacity(opacity: 0.55, child: card))),
        Positioned.fill(
          child: Container(
            margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cand.isNotEmpty ? scheme.tertiary : scheme.primary, width: 2),
            ),
          ),
        ),
        Positioned(
          left: 10,
          top: 10,
          child: Draggable<String>(
            data: t.id,
            feedback: Material(
              color: Colors.transparent,
              child: Opacity(opacity: 0.85, child: SizedBox(width: w, height: h, child: card)),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: handle),
            child: handle,
          ),
        ),
        Positioned(left: 8, right: 8, bottom: 8, child: tools),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final hasImage = backgroundImage(appStore.settings) != null;
        return Scaffold(
      backgroundColor: hasImage ? Colors.transparent : null,
      body: ListenableBuilder(
        listenable: appStore,
        builder: (context, _) {
          final d = _dash;
          final snap = appStore.snapshot;
          final byId = {
            for (final t in (snap?['tiles'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) t['id'] as String: t
          };
          return LayoutBuilder(builder: (context, c) {
            final maxW = c.maxWidth - 24;
            return ListView(padding: pagePadding(context, all: 12, fab: true), children: [
              Row(children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final x in appStore.dashboards)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(x.name),
                            selected: x.id == d?.id,
                            onSelected: (_) => setState(() => _dashId = x.id),
                          ),
                        ),
                    ]),
                  ),
                ),
                IconButton(
                  tooltip: _editing ? 'Fertig' : 'Bearbeiten: sortieren, Größe ändern',
                  icon: Icon(_editing ? Icons.check : Icons.edit_outlined),
                  onPressed: () => setState(() => _editing = !_editing),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Dashboard',
                  onSelected: _menu,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'neu', child: Text('Neues Dashboard')),
                    PopupMenuItem(value: 'umbenennen', child: Text('Umbenennen')),
                    PopupMenuItem(value: 'vorhandene', child: Text('Vorhandene Kachel hinzufügen')),
                    PopupMenuItem(value: 'loeschen', child: Text('Dashboard löschen')),
                  ],
                ),
              ]),
              const SizedBox(height: 8),
              if (d == null || d.tileIds.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Dieses Dashboard ist leer. Mit + eine Kachel anlegen oder über das Menü '
                      'eine vorhandene Kachel hinzufügen.'),
                ),
              if (_editing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Bearbeiten: Kachel am Griff ziehen oder mit ‹ › verschieben, Größe über das Feld „2 × 2“ wählen '
                    '(zu kleine Größen sind gesperrt), ✕ nimmt sie aus diesem Dashboard. Fertig mit ✓ oben.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (d != null) _tileGrid(d, byId, hasImage, maxW),
              const SizedBox(height: 12),
              Text(
                'Tippen öffnet, lange drücken startet das Bearbeiten (sortieren, Größe). '
                '${appStore.pricesUpdatedAt == null ? 'Noch keine Kurse geladen.' : 'Kurse vom ${_stamp(appStore.pricesUpdatedAt!)}.'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (appStore.lastError != null) ...[
                const SizedBox(height: 8),
                Text(appStore.lastError!,
                    style:
                        Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              ],
            ]);
          });
        },
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Kachel anlegen',
        onPressed: () => _edit(null),
        child: const Icon(Icons.add),
      ),
    );
      },
    );
  }
}

String _stamp(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Einfacher Texteingabe-Dialog.
Future<String?> askText(BuildContext context, String title, String label, String initial) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: label)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}
