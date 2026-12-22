// Widget-Editor: Inhalt → Umfang → Darstellung → Format.
import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../core/lists.dart';
import '../core/models.dart';
import '../core/providers.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import '../core/style.dart';
import '../core/tile_kinds.dart';
import 'common.dart';
import 'forms.dart';
import 'lists_page.dart';
import 'themes.dart';

/// Öffnet den Editor und übernimmt das Ergebnis (Kachel speichern/löschen, Dashboards).
Future<void> openWidgetEditor(BuildContext context, {TileConfig? existing, TileConfig? preset, String? dashboardId}) async {
  final r = await Navigator.push<TileResult>(
    context,
    MaterialPageRoute(
        builder: (_) => WidgetEditorPage(existing: existing, preset: preset, dashboardId: dashboardId)),
  );
  if (r == null) return;
  await applyTileResult(r, existing);
}

const _swatches = [
  '#0B1A2E', '#132741', '#0E1F17', '#1E1E1E', '#000000',
  '#FFFFFF', '#F3F2F1', '#E8F1FB', '#FFF4E0', '#2E6DB4', '#7B5BB6', '#B4442E',
];
const _accents = ['#7CC4FF', '#0F6CBD', '#8FD19E', '#F0A35E', '#FFD400', '#FF8A80', '#C792EA'];

/// Eigene Startbildschirm-Konfigurationen. Der Launcher merkt sich ihre ID,
/// nicht die Position in dieser Liste oder die ID einer Dashboard-Kachel.
class AndroidWidgetSection extends StatelessWidget {
  const AndroidWidgetSection({super.key, required this.onChanged});
  final Future<void> Function() onChanged;

  Future<void> _edit(BuildContext context, [TileConfig? existing]) async {
    final result = await Navigator.push<TileResult>(
      context,
      MaterialPageRoute(builder: (_) => WidgetEditorPage(existing: existing, androidOnly: true)),
    );
    if (result == null) return;
    final tiles = appStore.androidTiles;
    if (existing == null) {
      if (result.tile == null) return;
      tiles.add(result.tile!);
    } else {
      final index = tiles.indexWhere((t) => t.id == existing.id);
      if (index < 0) return;
      if (result.delete) {
        tiles.removeAt(index);
      } else if (result.tile != null) {
        tiles[index] = result.tile!;
      }
    }
    await onChanged();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Android-Widgets', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        const Text('Unabhängig vom Dashboard. Zum Platzieren den Startbildschirm lange drücken › Widgets › HeimTicker. '
            'Die gewünschte Konfiguration auswählen. Änderungen gelten für alle Instanzen dieser Konfiguration.'),
        for (final t in appStore.androidTiles)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.phone_android),
            title: Text(t.title.isNotEmpty ? t.title : appStore.instruments[t.instrumentId]?.name ??
                appStore.groupById(t.instrumentId)?.name ?? tileTypeLabels[t.type] ?? t.type),
            subtitle: Text([
              tileTypeLabels[t.type] ?? t.type,
              if (rangedTileTypes.contains(t.type)) widgetRangeLabels[t.range] ?? t.range,
              cellLabels[t.cellsOrDefault] ?? t.size,
            ].join(' · ')),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _edit(context, t),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Android-Widget anlegen'),
          onPressed: () => _edit(context),
        ),
      ]);
}

class WidgetEditorPage extends StatefulWidget {
  final TileConfig? existing;
  final TileConfig? preset;
  final String? dashboardId;
  final bool androidOnly;
  const WidgetEditorPage({super.key, this.existing, this.preset, this.dashboardId, this.androidOnly = false});
  @override
  State<WidgetEditorPage> createState() => _WidgetEditorPageState();
}

final _contents = {
  ...tileContents,
  'PORTFOLIO': 'Portfolio / Bestand',
  'LISTE': 'Listen',
  'ENTWICKLUNG': 'Entwicklung',
  'SPEZIAL': 'Analysen',
  'FIRMA': 'Firmenbewertung',
};
const _company = {
  'UEBERSICHT': 'Übersicht', 'CHART': 'Chart', 'BESTAND': 'Bestand',
  'SIMULATION': 'Simulation', 'KENNZAHLEN': 'Kennzahlen', 'BERICHTE': 'Berichte',
  'NACHRICHTEN': 'Nachrichten', 'BEWERTUNG': 'Bewertung',
};
const _analyses = {
  'RSI': 'RSI', 'MACD': 'MACD', 'BOLLINGER': 'Bollinger-Bänder',
  'SAISON': 'Saisonalität', 'SMA': 'Gleitende Durchschnitte (SMA)',
  'FIB': 'Fibonacci', 'DRAWDOWN': 'Drawdowns',
};

enum _TitleMode { auto, custom, off }

class _WidgetEditorPageState extends State<WidgetEditorPage> {
  late TileConfig t;
  late Set<String> dashboards;
  late String source; // WERTE, SUCHE (bei Einzelwert)
  late String content;
  late String display;
  late _TitleMode titleMode;
  bool development = false;
  bool singleNews = false;
  bool get needsValue => const {'WERT', 'SPEZIAL', 'FIRMA'}.contains(content) || (content == 'NACHRICHTEN' && singleNews);
  Map<String, String> get displays => switch (content) {
    'FIRMA' => _company,
    'SPEZIAL' => _analyses,
    _ => tileDisplays,
  };
  String wallpaper = 'BILD'; // Vorschau-Hintergrund: HELL, DUNKEL, BILD
  final title = TextEditingController();
  final hex = TextEditingController();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? widget.preset;
    t = e == null
        ? TileConfig(
            id: appStore.newId(),
            type: 'EINZELWERT',
            instrumentId: _firstValue() ?? '',
            cells: '2x2',
          )
        : TileConfig.fromJson(e.toJson());
    if (widget.existing == null && widget.preset != null) t.id = appStore.newId();
    if (t.cells.isEmpty) t.cells = t.cellsOrDefault;
    title.text = t.title;
    hex.text = t.bgColor;
    titleMode = !t.showTitle ? _TitleMode.off : t.title.isEmpty ? _TitleMode.auto : _TitleMode.custom;
    if (!widget.androidOnly) wallpaper = 'APP';
    final kind = switch (t.type) {
      'FIRMA' => (t.type, t.module.isEmpty ? 'UEBERSICHT' : t.module),
      'SPEZIAL' => (t.type, t.module.isEmpty ? 'RSI' : t.module),
      _ => tileKindOf(t),
    };
    singleNews = t.type == 'NACHRICHTEN' && t.instrumentId.isNotEmpty;
    content = kind.$1;
    display = kind.$2;
    source = 'WERTE';
    dashboards = widget.androidOnly ? <String>{} : widget.existing == null
        ? {if (widget.dashboardId != null) widget.dashboardId! else if (appStore.dashboards.isNotEmpty) appStore.dashboards.first.id}
        : {for (final d in appStore.dashboards) if (d.tileIds.contains(widget.existing!.id)) d.id};
  }

  @override
  void dispose() {
    title.dispose();
    hex.dispose();
    super.dispose();
  }

  String? _firstValue() {
    final b = listMembers(appStore, listBestand);
    if (b.isNotEmpty) return b.first.id;
    final f = listMembers(appStore, listFavoriten);
    if (f.isNotEmpty) return f.first.id;
    return appStore.instruments.isEmpty ? null : appStore.instruments.keys.first;
  }

  /// Jede Änderung hält die Größe über der Mindestgröße des Typs (ab 0.8.0).
  void _set(VoidCallback f) => setState(() {
        f();
        t.cells = fitCells(t.type, t.cells);
        t.size = sizeForCells(t.cells);
      });

  Future<void> _search() async {
    final hit = await showDialog<SymbolHit>(context: context, builder: (_) => const SymbolSearchDialog());
    if (!mounted || hit == null) return;
    final inst = appStore.instrumentForHit(hit);
    if (inst.kind == 'AKTIE') inst.kind = kindFromQuoteType(hit.type);
    _kind(content, display, valueId: inst.id);
    _set(() => _loading = true);
    final err = await appStore.refreshInstruments([inst]);
    if (!mounted) return;
    _set(() => _loading = false);
    if (err != null) toast(context, 'Kurse nicht geladen:\n$err');
  }

  void _save() {
    if (needsValue && appStore.instruments[t.instrumentId] == null) {
      toast(context, 'Bitte einen Wert auswählen.');
      return;
    }
    t.title = titleMode == _TitleMode.auto ? '' : title.text.trim();
    t.size = sizeForCells(t.cells);
    Navigator.pop(context, TileResult(t, dashboards: dashboards));
  }

  void _enableChart() {
    t.showChart = true;
    if (t.layout == 'ZEILEN' || t.layout == 'RASTER') t.layout = 'STANDARD';
  }

  void _selectContent(String key) {
    development = key == 'ENTWICKLUNG';
    if (development) {
      _kind(content == 'WERT' || content == 'FIRMA' || content == 'SPEZIAL' ? 'WERT' : 'PORTFOLIO', 'CHART');
    } else {
      _kind(key, display);
    }
  }

  void _kind(String c, String d, {String? valueId, String? listId}) => _set(() {
    final previous = content;
    final oldId = t.instrumentId;
    final instrument = valueId ?? (appStore.instruments.containsKey(oldId) ? oldId : null);
    content = c;
    if (c == 'FIRMA' || c == 'SPEZIAL') {
      if (c == 'SPEZIAL' && d != display && (d == 'SMA' || d == 'BOLLINGER')) {
        t.indicators = ''; // Beim Modulwechsel dessen Standardlinien verwenden.
      }
      display = displays.containsKey(d) ? d : displays.keys.first;
      t.type = c;
      t.module = display;
      t.instrumentId = instrument ?? _firstValue() ?? '';
    } else {
      final lid = c == 'LISTE' ? listId ?? (previous == 'LISTE' ? oldId : listBestand) : null;
      display = tileTypeFor(c, d, listId: lid ?? '') == null ? 'UEBERSICHT' : d;
      t.module = '';
      applyTileKind(t, c, display, listId: lid, valueId: switch (c) {
        'WERT' => instrument ?? _firstValue() ?? '',
        'ONLINE' || 'NACHRICHTEN' => instrument ?? '',
        'WISSEN' => previous == c ? oldId : '',
        _ => valueId,
      });
      singleNews = c == 'NACHRICHTEN' && t.instrumentId.isNotEmpty;
    }
    if (oldId != t.instrumentId || c != 'FIRMA') t.scenarioId = '';
    if (display == 'BENCHMARK' && t.benchmark == '-') t.benchmark = '';
    if (c == 'SPEZIAL' || const {'CHART', 'BENCHMARK', 'ANALYSE'}.contains(display)) _enableChart();
  });

  Future<void> _delete() async {
    final message = widget.androidOnly
        ? 'Auf dem Startbildschirm muss anschließend eine andere Konfiguration ausgewählt werden.'
        : 'Die Kachel verschwindet aus allen Dashboards und Widgets.';
    if (!await confirm(context, 'Widget löschen?', message)) return;
    if (mounted) Navigator.pop(context, const TileResult(null, delete: true));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.existing == null ? 'Widget anlegen' : 'Widget bearbeiten'),
          actions: [
            if (widget.existing != null)
              IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: _delete),
            TextButton(onPressed: _save, child: const Text('Speichern')),
          ],
          bottom: TabBar(isScrollable: MediaQuery.sizeOf(context).width < 620, tabs: const [
            Tab(icon: Icon(Icons.dataset_outlined), text: '1 · Inhalt'),
            Tab(icon: Icon(Icons.filter_list), text: '2 · Umfang'),
            Tab(icon: Icon(Icons.insights_outlined), text: '3 · Darstellung'),
            Tab(icon: Icon(Icons.aspect_ratio), text: '4 · Format'),
          ]),
        ),
        body: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final tabs = TabBarView(children: [_content(context), _scope(context), _display(context), _look(context)]);
          if (wide) {
            return Row(children: [
              SizedBox(width: 440, child: _preview(context, c.maxWidth)),
              const VerticalDivider(width: 1),
              Expanded(child: tabs),
            ]);
          }
          return Column(children: [
            SizedBox(height: min(300.0, c.maxHeight * .42), child: _preview(context, c.maxWidth)),
            const Divider(height: 1),
            Expanded(child: tabs),
          ]);
        }),
      ),
    );
  }

  // ------------------------------------------------------------------ Vorschau

  Widget _preview(BuildContext context, double availableWidth) {
    t.title = titleMode == _TitleMode.auto ? '' : title.text.trim();
    t.size = sizeForCells(t.cells);
    Map<String, dynamic> tile;
    try {
      tile = buildTile(appStore, t);
    } catch (e) {
      tile = {'title': 'Vorschau nicht möglich', 'headline': '–', 'sub': '$e', 'rows': [], 'spark': []};
    }
    final dashboard = wallpaper == 'APP';
    final grid = dashboardGrid(availableWidth - 24);
    final (cw, ch) = parseCells(t.cells);
    final w = cw * grid.cw, h = ch * grid.ch;
    final inst = appStore.instruments[t.instrumentId];
    final bg = switch (wallpaper) {
      'APP' => BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor),
      'HELL' => const BoxDecoration(color: Color(0xFFE9E7E4)),
      'DUNKEL' => const BoxDecoration(color: Color(0xFF15181D)),
      _ => const BoxDecoration(
          image: DecorationImage(image: AssetImage('assets/backgrounds/berge.jpg'), fit: BoxFit.cover)),
    };
    final style = (tile['style'] as Map<String, dynamic>?) ?? {};
    final card = SizedBox(width: w, height: h, child: TileCard(
      tile: tile, height: h, widgetLook: !dashboard,
      overImage: dashboard && backgroundImage(appStore.settings) != null,
    ));
    final controls = Column(children: [
        Row(children: [
          Text(dashboard ? 'Dashboard' : 'Widget', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: dashboard ? null : wallpaper == 'HELL' ? Colors.black87 : Colors.white)),
          const SizedBox(width: 8),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [
                    if (!widget.androidOnly) const ButtonSegment(value: 'APP', label: Text('App')),
                    ButtonSegment(value: 'HELL', label: Text('hell')),
                    ButtonSegment(value: 'DUNKEL', label: Text('dunkel')),
                    ButtonSegment(value: 'BILD', label: Text('Bild')),
                  ],
                  selected: {wallpaper},
                  onSelectionChanged: (s) => _set(() => wallpaper = s.first),
                ),
            ),
          ),
        ]),
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: card,
            ),
          ),
        ),
        _chip(context, [
          _contents[content]!,
          if (inst != null) inst.name,
          if (content == 'PORTFOLIO' && t.scope.isNotEmpty) t.scope,
          displays[display] ?? display,
        ].join(' · ')),
        const SizedBox(height: 4),
        _chip(context, '${cellLabel(t.cells)} · ${w.round()} × ${h.round()} dp'
            '${dashboard ? '' : ' · Kontrast ${fmtNum((style['contrast'] as num?)?.toDouble() ?? 0, digits: 1)} : 1'}'),
      ]);
    final body = Padding(padding: const EdgeInsets.all(10), child: LayoutBuilder(builder: (_, c) =>
      c.maxHeight < 155 ? FittedBox(fit: BoxFit.scaleDown, child: card) : controls));
    return DecoratedBox(decoration: bg, child: dashboard ? DashboardBackground(child: body) : body);
  }

  /// Größenwahl 3 Spalten (2, 3, 4) × 4 Zeilen (1–4); zu kleine Größen gesperrt.
  Widget _sizeGrid(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget cell(String c) {
      final (w, h) = parseCells(c);
      final ok = cellsFit(t.type, c);
      final sel = t.cells == c;
      final fg = sel ? scheme.onPrimary : (ok ? scheme.onSurface : scheme.onSurface.withAlpha(90));
      return Semantics(
        button: true,
        selected: sel,
        enabled: ok,
        label: ok ? 'Größe ${cellLabel(c)}' : 'Größe ${cellLabel(c)}, zu klein',
        child: Material(
          color: sel ? scheme.primary : (ok ? scheme.surfaceContainerHighest : scheme.onSurface.withAlpha(18)),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: ok ? () => _set(() => t.cells = c) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: w * 9.0,
                  height: h * 9.0,
                  decoration: BoxDecoration(border: Border.all(color: fg), borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(height: 4),
                Text(cellLabel(c), style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                if (!ok) Text('zu klein', style: TextStyle(color: fg, fontSize: 10)),
              ]),
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      mainAxisExtent: 64 + MediaQuery.textScalerOf(context).scale(40),
      children: [
        for (var h = 1; h <= 4; h++)
          for (var w = 2; w <= 4; w++) cell('${w}x$h'),
      ],
    );
  }

  Widget _chip(BuildContext context, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(12)),
        child: Text(text,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
      );

  // ------------------------------------------------------------------ 1. Inhalt

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.titleSmall;
    return ListView(padding: pagePadding(context), children: [
      Text('Schritt 1: Was soll das Widget zeigen?', style: head),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final e in _contents.entries)
          ChoiceChip(label: Text(e.value), selected: (development ? 'ENTWICKLUNG' : content) == e.key,
            onSelected: (_) => _selectContent(e.key)),
      ]),
      if (!widget.androidOnly && appStore.dashboards.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('In der App anzeigen auf', style: head),
        for (final d in appStore.dashboards)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(d.name),
            value: dashboards.contains(d.id),
            onChanged: (v) => _set(() => v == true ? dashboards.add(d.id) : dashboards.remove(d.id)),
          ),
        Text('Unabhängig davon ist jedes Widget auf dem Android-Startbildschirm und im KDE-Plasmoid wählbar.',
            style: theme.textTheme.bodySmall),
      ],
    ]);
  }

  Widget _scope(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.titleSmall;
    final bestand = listMembers(appStore, listBestand);
    final favs = listMembers(appStore, listFavoriten).where((i) => !bestand.contains(i)).toList();
    final others = appStore.instruments.values.where((i) => !bestand.contains(i) && !favs.contains(i)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    Widget valueTile(Instrument i) => RadioListTile<String>(
          dense: true,
          value: i.id,
          groupValue: t.instrumentId,
          title: Text(i.name),
          subtitle: Text([if (i.symbol.isNotEmpty) i.symbol, assetClassOf(i)].join(' · ')),
          onChanged: (v) => _kind(content, display, valueId: v),
        );
    List<Widget> values() => [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'WERTE', icon: Icon(Icons.star_outline), label: Text('Meine Werte')),
              ButtonSegment(value: 'SUCHE', icon: Icon(Icons.search), label: Text('Neu suchen')),
            ],
            selected: {source},
            onSelectionChanged: (v) => _set(() => source = v.first),
          ),
          const SizedBox(height: 8),
          if (source == 'SUCHE') ...[
            FilledButton.icon(
                icon: const Icon(Icons.search), label: const Text('Aktie, ETF, Rohstoff oder Krypto suchen'), onPressed: _search),
            if (_loading) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
            if (appStore.instruments[t.instrumentId] != null) ...[
              const SizedBox(height: 8),
              Text('Gewählt: ${appStore.instruments[t.instrumentId]!.name}', style: head),
              Text('Wird ohne Bestand angelegt (nur Kursanzeige); unter „Listen“ als Favorit oder in einer Liste verwaltbar.',
                  style: theme.textTheme.bodySmall),
            ],
          ],
          if (source == 'WERTE') ...[
            if (bestand.isNotEmpty) Text('Aus dem Bestand', style: head),
            for (final i in bestand) valueTile(i),
            if (favs.isNotEmpty) Text('Favoriten', style: head),
            for (final i in favs) valueTile(i),
            if (others.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Weitere Werte (${others.length})', style: head),
                initiallyExpanded: others.any((i) => i.id == t.instrumentId),
                children: [for (final i in others) valueTile(i)],
              ),
            if (appStore.instruments.isEmpty) const Text('Noch keine Werte – „Neu suchen“ wählen.'),
          ],
        ];
    return ListView(padding: pagePadding(context), children: [
      Text('Schritt 2: Welcher Umfang?', style: head),
      if (development) Wrap(spacing: 8, children: [
        for (final c in ['PORTFOLIO', 'WERT'])
          ChoiceChip(label: Text(_contents[c]!), selected: content == c, onSelected: (_) => _kind(c, display)),
      ]),
      if (content == 'FIRMA') Text('Firma auswählen', style: head),
      if (content == 'PORTFOLIO') ...[
        Text('Umfang', style: head),
        RadioListTile<String>(
          dense: true,
          value: '',
          groupValue: t.scope,
          title: const Text('Gesamtes Portfolio'),
          onChanged: (_) => _set(() => t.scope = ''),
        ),
        for (final c in appStore.settings.assetClasses)
          RadioListTile<String>(
            dense: true,
            value: c,
            groupValue: t.scope,
            title: Text('Nur $c'),
            onChanged: (_) => _set(() => t.scope = c),
          ),
      ],
      if (content == 'FAVORITEN')
        Text('Alle als Favorit markierten Werte (Stern im Bestand oder in den Listen).', style: theme.textTheme.bodySmall),
      if (content == 'LISTE') ...[
        Text('Liste', style: head),
        for (final (id, name) in allLists(appStore))
          RadioListTile<String>(
            dense: true,
            value: id,
            groupValue: t.instrumentId,
            title: Text(name),
            subtitle: Text('${listMembers(appStore, id).length} Werte'),
            onChanged: (_) => _kind('LISTE', display, listId: id),
          ),
      ],
      if (content != 'NACHRICHTEN' && needsValue) ...values(),
      if (content == 'NACHRICHTEN') ...[
        RadioListTile<bool>(
          dense: true,
          value: true,
          groupValue: !singleNews,
          title: const Text('Portfolio und Favoriten'),
          onChanged: (_) => _set(() {singleNews = false; t.instrumentId = ''; }),
        ),
        RadioListTile<bool>(
          dense: true,
          value: false,
          groupValue: !singleNews,
          title: const Text('Nur ein Wert'),
          onChanged: (_) => _set(() {singleNews = true; t.instrumentId = _firstValue() ?? ''; }),
        ),
        if (singleNews) ...values(),
      ],
      // ab 0.9.0 (Z9, Mockup 12)
      if (content == 'ONLINE') ...[
        Text('In der App: Kachel antippen, Symbol, ISIN oder Name eingeben – Kurs, Tagesveränderung und Ampel '
            'erscheinen sofort. Der Wert kommt erst mit „Zu Favoriten“ oder „Als Kachel anheften“ in deine Listen. '
            'Optional hier einen Startwert wählen:',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        ...values(),
      ],
      if (content == 'METALL')
        Text('Gewicht, Verkaufswert und Online-Preis je Metall aus dem Bestand; antippen öffnet die Bewertungsdetails.',
            style: theme.textTheme.bodySmall),
      if (content == 'BERICHTE')
        Text('Schnellzugriff auf Portfolio-Entwicklung, Beschaffungsbericht, Bestandsliste und Verkäufe (PDF).',
            style: theme.textTheme.bodySmall),
      if (content == 'WISSEN') ...[
        RadioListTile<String>(
          dense: true,
          value: '',
          groupValue: appStore.wikiById(t.instrumentId) == null ? '' : t.instrumentId,
          title: const Text('Begriff des Tages (wechselt täglich)'),
          onChanged: (_) => _set(() => t.instrumentId = ''),
        ),
        DropdownButtonFormField<String>(
          value: appStore.wikiById(t.instrumentId) == null ? null : t.instrumentId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Fester Artikel'),
          items: [
            for (final a in (appStore.wiki.toList()..sort((a, b) => a.title.compareTo(b.title))))
              DropdownMenuItem(value: a.id, child: Text(a.title, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _set(() => t.instrumentId = v ?? ''),
        ),
      ],
    ]);
  }

  // ------------------------------------------------------------------ 3. Darstellung

  Widget _display(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.titleSmall;
    final indicators = t.indicators.split(',').map((v) => v.trim().toUpperCase()).where((v) => v.isNotEmpty).toSet();
    if (indicators.isEmpty) indicators.addAll(display == 'SMA' ? ['SMA50', 'SMA200'] : ['BOLLINGER']);
    final plainChart = display == 'CHART' && content != 'FIRMA';
    final lid = content == 'LISTE' ? t.instrumentId : (content == 'FAVORITEN' ? listFavoriten : '');
    final withDetails = (content == 'PORTFOLIO' && (display == 'UEBERSICHT' || display == 'DETAIL' || display == 'CHART')) ||
        (content == 'WERT' && display == 'UEBERSICHT');
    return ListView(padding: pagePadding(context), children: [
      Text('Schritt 3: Darstellung für ${development ? 'Entwicklung' : _contents[content]}', style: head),
      if (rangedTileTypes.contains(t.type)) ...[
        Text('Zeitraum', style: head),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final r in widgetRangeLabels.keys)
            ChoiceChip(label: Text(widgetRangeLabels[r] ?? r), selected: t.range == r, onSelected: (_) => _set(() => t.range = r)),
        ]),
        const SizedBox(height: 12),
      ],
      for (final e in displays.entries)
        if (!development || e.key == 'CHART' || e.key == 'BENCHMARK')
          Builder(builder: (context) {
            final module = content == 'SPEZIAL' || content == 'FIRMA';
            final ok = module || tileTypeFor(content, e.key, listId: lid) != null;
            return RadioListTile<String>(
              dense: true,
              value: e.key,
              groupValue: display,
              title: Text(e.value),
              subtitle: module ? null : Text(!ok ? tileDisplayBlockedReason(content, e.key) :
                e.key == 'BENCHMARK' ? 'Start = 100, Vergleichsindex unten wählen' : tileDisplayHints[e.key]!),
              onChanged: ok ? (_) => _kind(content, e.key) : null,
            );
          }),
      if (display == 'BENCHMARK' || display == 'CHART' || content == 'SPEZIAL')
        DropdownButtonFormField<String>(
          key: ValueKey((plainChart, t.benchmark)),
          initialValue: plainChart ? '-' : t.benchmark,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Benchmark'),
          items: [
            for (final e in {
              '': 'Global: ${benchmarkLabels[appStore.settings.benchmark] ?? appStore.settings.benchmark}',
              '-': 'Ohne Benchmark',
              ...benchmarkLabels,
              if (t.benchmark.isNotEmpty && t.benchmark != '-' && !benchmarkLabels.containsKey(t.benchmark)) t.benchmark: t.benchmark,
            }.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            if (v == null) return;
            t.benchmark = v;
            if (content == 'PORTFOLIO' || content == 'WERT') {
              _kind(content, v == '-' ? 'CHART' : 'BENCHMARK');
            } else {
              _set(() {});
            }
          },
        ),
      if (content == 'FIRMA' && display == 'SIMULATION') ...[
        Text('Szenario', style: head),
        for (final e in {'': 'Automatisch', for (final scenario in appStore.scenariosOf(t.instrumentId)) scenario.id: scenario.name}.entries)
          RadioListTile<String>(value: e.key, groupValue: t.scenarioId, title: Text(e.value),
            onChanged: (_) => _set(() => t.scenarioId = e.key)),
      ],
      if (content == 'SPEZIAL' && (display == 'SMA' || display == 'BOLLINGER')) ...[
        Text('Indikatoren', style: head),
        Wrap(spacing: 8, children: [
          for (final key in ['SMA50', 'SMA200', 'BOLLINGER', 'KERZEN'])
            FilterChip(label: Text(key == 'KERZEN' ? 'Kerzen als Linie' : key), selected: indicators.contains(key), onSelected: (active) => _set(() {
              final keys = {...indicators};
              active ? keys.add(key) : keys.remove(key);
              t.indicators = keys.join(',');
              _enableChart();
            })),
        ]),
      ],
      if (withDetails) ...[
        const Divider(),
        Text('Kennzahlen', style: head),
        for (final e in tileDetailLabels.entries)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(e.value),
            value: t.details.contains(e.key),
            onChanged: (v) => _set(() {
              final keep = [for (final k in tileDetailLabels.keys) if (k == e.key ? v == true : t.details.contains(k)) k];
              t.details = keep.isEmpty ? [...defaultTileDetails] : keep;
            }),
          ),
        Text('Verkaufswert: Edelmetall zum Händler-Ankaufspreis, Börsenwerte zum Kurs. Wiederbeschaffung: Edelmetall zum '
            'Händler-Verkaufspreis. Investiert: Einstand der gehaltenen Stücke nach Durchschnittskosten.',
            style: theme.textTheme.bodySmall),
      ],
      const Divider(),
      Text('Anordnung', style: head),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final e in layoutLabels.entries)
          ChoiceChip(label: Text(e.value), selected: t.layout == e.key, onSelected: (_) => _set(() => t.layout = e.key)),
      ]),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Verlauf/Chart anzeigen'),
        value: t.showChart,
        onChanged: (v) => _set(() { if (v) { _enableChart(); } else { t.showChart = false; } }),
      ),
    ]);
  }

  // ------------------------------------------------------------------ 4. Format

  Widget _look(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.titleSmall;
    final style = resolveTileStyle(t, appStore.settings);
    final contrast = worstContrast(style['text'] as String, style['bg'] as String, t.alpha);
    final ok = contrast >= 4.5;
    Widget swatch(String c, bool selected, VoidCallback onTap) => InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: hx(c),
              shape: BoxShape.circle,
              border: Border.all(color: selected ? theme.colorScheme.primary : theme.dividerColor, width: selected ? 3 : 1),
            ),
          ),
        );
    return ListView(padding: pagePadding(context), children: [
      Text('Schritt 4: Format', style: head),
      const SizedBox(height: 8),
      Text('Größe (Spalten × Zeilen im Raster)', style: head),
      const SizedBox(height: 4),
      Text(
          'Mindestgröße für „${tileTypeLabels[t.type] ?? t.type}“: ${cellLabel(tileMinCells[t.type] ?? '2x1')} · '
          'empfohlen ${cellLabel(tileRecommendedCells[t.type] ?? '2x2')}. Graue Größen sind zu klein.',
          style: theme.textTheme.bodySmall),
      const SizedBox(height: 8),
      _sizeGrid(context),
      const SizedBox(height: 4),
      Text(
          'Auf dem Startbildschirm bestimmt der Launcher die echte Größe (Android ca. 70–80 dp je Zelle, KDE beim '
          'Ziehen am Rand). Ist weniger Platz da, blendet die Kachel zuerst Zeilen, dann den Chart aus.',
          style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
      Text('Titel und Schrift', style: head),
      Wrap(spacing: 8, children: [
        for (final e in const {_TitleMode.auto: 'Automatisch', _TitleMode.custom: 'Eigener Titel', _TitleMode.off: 'Aus'}.entries)
          ChoiceChip(label: Text(e.value), selected: titleMode == e.key, onSelected: (_) => _set(() {
            titleMode = e.key;
            t.showTitle = titleMode != _TitleMode.off;
          })),
      ]),
      if (titleMode == _TitleMode.custom)
        TextField(controller: title, onChanged: (_) => _set(() {}),
          decoration: const InputDecoration(labelText: 'Titel', border: OutlineInputBorder())),
      if (t.showTitle) ...[
        Text('Titelgröße', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [for (final e in titleSizeLabels.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {t.titleSize},
          onSelectionChanged: (v) => _set(() => t.titleSize = v.first),
        ),
        const SizedBox(height: 8),
      ],
      Text('Schriftgröße Inhalt', style: theme.textTheme.bodyMedium),
      const SizedBox(height: 4),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [for (final e in fontSizeLabels.entries) ButtonSegment(value: e.key, label: Text(e.value))],
        selected: {t.fontSize},
        onSelectionChanged: (v) => _set(() => t.fontSize = v.first),
      ),
      Text('„automatisch“: Schrift wächst mit der Kachel (1 Zeile hoch kleiner, ab 4 × 3 größer).',
          style: theme.textTheme.bodySmall),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Kopfzeile kompakt'),
        subtitle: const Text('Titel und Wert in einer Zeile – mehr Platz für Chart und Liste'),
        value: t.compactHeader,
        onChanged: (v) => _set(() => t.compactHeader = v),
      ),
      const Divider(),
      Text('Hintergrund', style: head),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final e in lookLabels.entries)
          ChoiceChip(label: Text(e.value), selected: t.look == e.key, onSelected: (_) => _set(() => t.look = e.key)),
      ]),
      if (t.look == 'EIGEN') ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in _swatches)
            swatch(c, t.bgColor.toUpperCase() == c, () => _set(() {
                  t.bgColor = c;
                  hex.text = c;
                })),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          width: 180,
          child: TextField(
            controller: hex,
            decoration: const InputDecoration(labelText: 'Farbe #RRGGBB', border: OutlineInputBorder()),
            onChanged: (v) {
              final s = v.trim().toUpperCase();
              if (RegExp(r'^#[0-9A-F]{6}$').hasMatch(s)) _set(() => t.bgColor = s);
            },
          ),
        ),
      ],
      const SizedBox(height: 10),
      Text('Deckkraft ${(t.alpha * 100).round()} %  (0 % = durchsichtig, Hintergrundbild scheint durch)', style: theme.textTheme.bodyMedium),
      Slider(value: t.alpha, divisions: 20, onChanged: (v) => _set(() => t.alpha = v)),
      Text('Text', style: head),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final e in textModeLabels.entries)
          ChoiceChip(label: Text(e.value), selected: t.textMode == e.key, onSelected: (_) => _set(() => t.textMode = e.key)),
      ]),
      const SizedBox(height: 12),
      Text('Akzentfarbe (Linien, Hervorhebungen)', style: head),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ChoiceChip(label: const Text('Design'), selected: t.accent.isEmpty, onSelected: (_) => _set(() => t.accent = '')),
        for (final c in _accents) swatch(c, t.accent.toUpperCase() == c, () => _set(() => t.accent = c)),
      ]),
      const Divider(height: 28),
      Row(children: [
        Icon(ok ? Icons.check_circle_outline : Icons.warning_amber, color: ok ? changeColor(context, true) : htColors(context)?.warn),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            ok
                ? 'Kontrast ${fmtNum(contrast, digits: 1)} : 1 – gut lesbar auf hellem und dunklem Hintergrund (WCAG ≥ 4,5).'
                : 'Kontrast nur ${fmtNum(contrast, digits: 1)} : 1 – bei hellem oder dunklem Hintergrundbild schlecht lesbar. '
                    'Deckkraft erhöhen oder Text „automatisch“ wählen.',
          ),
        ),
      ]),
      if (!ok)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _set(() {
              t.textMode = 'AUTO';
              while (t.alpha < 1 && worstContrast(autoText(style['bg'] as String), style['bg'] as String, t.alpha) < 4.5) {
                t.alpha = (t.alpha + 0.05).clamp(0.0, 1.0);
              }
            }),
            child: const Text('Automatisch lesbar machen'),
          ),
        ),
    ]);
  }
}