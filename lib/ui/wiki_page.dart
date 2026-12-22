// Mini-Wiki „Wissen“ (ab 0.7.0): Artikel zu Analysen, Bewertungen und Kennzahlen,
// eigene Artikel und Notizen; „?“-Knopf an Kennzahlen öffnet den passenden Artikel.

import 'package:flutter/material.dart';

import '../core/store.dart';
import '../core/wiki_content.dart';
import 'common.dart';

Future<void> openWiki(BuildContext context, [String? id]) => Navigator.push(
    context,
    MaterialPageRoute(
        builder: (_) => id == null || appStore.wikiById(id) == null ? const WikiPage() : WikiArticlePage(id)));

/// Kleiner „?“-Knopf; [label] wird über [wikiIdFor] einem Artikel zugeordnet, [id] geht vor.
class WikiHelp extends StatelessWidget {
  final String? id;
  final String? label;
  const WikiHelp({super.key, this.id, this.label});

  @override
  Widget build(BuildContext context) {
    final target = id ?? (label == null ? null : wikiIdFor(label!));
    if (target == null) return const SizedBox.shrink();
    return Tooltip(
      message: 'Erklärung im Wiki',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openWiki(context, target),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(Icons.help_outline, size: 16, color: Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}

/// Text mit „?“ dahinter (für Überschriften und Kennzahlen).
Widget withWikiHelp(Widget text, String label, {String? id}) => Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: text),
      WikiHelp(id: id, label: label),
    ]);

// ------------------------------------------------------------------ Übersicht

class WikiPage extends StatefulWidget {
  const WikiPage({super.key});
  @override
  State<WikiPage> createState() => _WikiPageState();
}

class _WikiPageState extends State<WikiPage> {
  final query = TextEditingController();
  String cat = '';
  String? selected;

  List<WikiArticle> get _list {
    final q = query.text.trim().toLowerCase();
    return [
      for (final a in appStore.wiki)
        if ((cat.isEmpty || a.category == cat) &&
            (q.isEmpty ||
                a.title.toLowerCase().contains(q) ||
                a.tags.any((t) => t.toLowerCase().contains(q)) ||
                a.body.toLowerCase().contains(q) ||
                (appStore.wikiNotes[a.id] ?? '').toLowerCase().contains(q)))
          a,
    ];
  }

  Future<void> _new() async {
    final a = WikiArticle(appStore.newId(), 'EIGEN', '', [], '', builtIn: false);
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => WikiEditPage(a, isNew: true)));
    if (ok == true) setState(() => selected = a.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final list = _list;
    final byCat = <String, List<WikiArticle>>{};
    for (final a in list) {
      byCat.putIfAbsent(a.category, () => []).add(a);
    }
    final listView = ListView(padding: pagePadding(context, all: 12), children: [
      TextField(
        controller: query,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen: z. B. „Cross“, „RSI“, „Spanne“'),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        ChoiceChip(label: const Text('Alle'), selected: cat.isEmpty, onSelected: (_) => setState(() => cat = '')),
        for (final e in wikiCategoryLabels.entries)
          if (e.key != 'EIGEN' || appStore.wikiArticles.isNotEmpty)
            ChoiceChip(label: Text(e.value), selected: cat == e.key, onSelected: (_) => setState(() => cat = e.key)),
      ]),
      if (list.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nichts gefunden.')),
      for (final e in wikiCategoryLabels.entries)
        if (byCat[e.key] != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text(e.value.toUpperCase(), style: theme.textTheme.labelSmall),
          ),
          for (final a in byCat[e.key]!)
            ListTile(
              dense: true,
              selected: wide && a.id == selected,
              title: Text(a.title.isEmpty ? '(ohne Titel)' : a.title),
              subtitle: appStore.wikiNotes[a.id]?.isNotEmpty == true ? const Text('mit eigener Notiz') : null,
              trailing: a.builtIn ? null : const Icon(Icons.edit_note, size: 18),
              onTap: () => wide
                  ? setState(() => selected = a.id)
                  : Navigator.push(context, MaterialPageRoute(builder: (_) => WikiArticlePage(a.id)))
                      .then((_) => setState(() {})),
            ),
        ],
    ]);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wissen'),
        actions: [IconButton(tooltip: 'Eigenen Artikel anlegen', icon: const Icon(Icons.add), onPressed: _new)],
      ),
      body: !wide
          ? listView
          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 360, child: listView),
              const VerticalDivider(width: 1),
              Expanded(
                child: selected == null || appStore.wikiById(selected!) == null
                    ? const Center(child: Text('Artikel links auswählen.'))
                    : ArticleView(selected!, key: ValueKey(selected), onChanged: () => setState(() {})),
              ),
            ]),
    );
  }
}

// ------------------------------------------------------------------ Artikel

class WikiArticlePage extends StatelessWidget {
  final String id;
  const WikiArticlePage(this.id, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Wissen')),
        body: ArticleView(id),
      );
}

class ArticleView extends StatefulWidget {
  final String id;
  final VoidCallback? onChanged;
  const ArticleView(this.id, {super.key, this.onChanged});
  @override
  State<ArticleView> createState() => _ArticleViewState();
}

class _ArticleViewState extends State<ArticleView> {
  late final TextEditingController note;
  bool editNote = false;

  @override
  void initState() {
    super.initState();
    note = TextEditingController(text: appStore.wikiNotes[widget.id] ?? '');
  }

  Future<void> _saveNote() async {
    final t = note.text.trim();
    if (t.isEmpty) {
      appStore.wikiNotes.remove(widget.id);
    } else {
      appStore.wikiNotes[widget.id] = t;
    }
    await appStore.commit();
    setState(() => editNote = false);
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = appStore.wikiById(widget.id);
    if (a == null) return const Center(child: Text('Artikel nicht gefunden.'));
    final related = [
      for (final b in appStore.wiki)
        if (b.id != a.id && b.category == a.category) b,
    ].take(4);
    return ListView(padding: pagePadding(context, all: 20), children: [
      Text(wikiCategoryLabels[a.category] ?? a.category, style: theme.textTheme.labelMedium),
      const SizedBox(height: 4),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(a.title, style: theme.textTheme.headlineSmall)),
        if (!a.builtIn)
          IconButton(
            tooltip: 'Bearbeiten',
            icon: const Icon(Icons.edit),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => WikiEditPage(a)));
              setState(() {});
              widget.onChanged?.call();
            },
          ),
      ]),
      if (a.tags.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final t in a.tags) Chip(label: Text(t), visualDensity: VisualDensity.compact)]),
      ],
      const SizedBox(height: 12),
      MarkdownText(a.body),
      if (a.app.isNotEmpty) ...[
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.place_outlined, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: MarkdownText('**In HeimTicker:** ${a.app}')),
            ]),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Text('Eigene Notiz', style: theme.textTheme.titleSmall)),
        if (!editNote)
          TextButton.icon(
            icon: const Icon(Icons.edit_note),
            label: Text(note.text.isEmpty ? 'Notiz hinzufügen' : 'Bearbeiten'),
            onPressed: () => setState(() => editNote = true),
          ),
      ]),
      if (editNote) ...[
        TextField(
          controller: note,
          minLines: 3,
          maxLines: 12,
          decoration: const InputDecoration(
              hintText: 'z. B. eigene Regeln, Beobachtungen, Links – einfache Formatierung: **fett**, - Aufzählung',
              border: OutlineInputBorder()),
        ),
        Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: _saveNote, child: const Text('Speichern'))),
      ] else if (note.text.isNotEmpty)
        MarkdownText(note.text)
      else
        Text('Noch keine Notiz.', style: theme.textTheme.bodySmall),
      if (related.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text('Siehe auch', style: theme.textTheme.titleSmall),
        Wrap(spacing: 8, children: [
          for (final b in related)
            ActionChip(
              label: Text(b.title.split('·').first.trim()),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WikiArticlePage(b.id))),
            ),
        ]),
      ],
    ]);
  }
}

// ------------------------------------------------------------------ Eigene Artikel

class WikiEditPage extends StatefulWidget {
  final WikiArticle article;
  final bool isNew;
  const WikiEditPage(this.article, {super.key, this.isNew = false});
  @override
  State<WikiEditPage> createState() => _WikiEditPageState();
}

class _WikiEditPageState extends State<WikiEditPage> {
  late final TextEditingController title, tags, body;
  late String cat;

  @override
  void initState() {
    super.initState();
    title = TextEditingController(text: widget.article.title);
    tags = TextEditingController(text: widget.article.tags.join(', '));
    body = TextEditingController(text: widget.article.body);
    cat = widget.article.category;
  }

  Future<void> _save() async {
    if (title.text.trim().isEmpty) {
      toast(context, 'Bitte einen Titel eingeben.');
      return;
    }
    final a = widget.article
      ..title = title.text.trim()
      ..category = cat
      ..tags = [for (final t in tags.text.split(',')) if (t.trim().isNotEmpty) t.trim()]
      ..body = body.text;
    if (widget.isNew) appStore.wikiArticles.add(a);
    await appStore.commit();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.isNew ? 'Neuer Artikel' : 'Artikel bearbeiten'),
          actions: [
            if (!widget.isNew)
              IconButton(
                tooltip: 'Löschen',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (!await confirm(context, 'Artikel löschen?', widget.article.title)) return;
                  appStore.wikiArticles.removeWhere((x) => x.id == widget.article.id);
                  appStore.wikiNotes.remove(widget.article.id);
                  await appStore.commit();
                  if (context.mounted) Navigator.pop(context, true);
                },
              ),
            TextButton(onPressed: _save, child: const Text('Speichern')),
          ],
        ),
        body: ListView(padding: pagePadding(context), children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Titel')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: cat,
            decoration: const InputDecoration(labelText: 'Bereich'),
            items: [for (final e in wikiCategoryLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => cat = v!),
          ),
          const SizedBox(height: 12),
          TextField(controller: tags, decoration: const InputDecoration(labelText: 'Stichworte, mit Komma getrennt')),
          const SizedBox(height: 12),
          TextField(
            controller: body,
            minLines: 12,
            maxLines: 40,
            decoration: const InputDecoration(
                labelText: 'Text',
                alignLabelWithHint: true,
                helperText: '## Überschrift · - Aufzählung · 1. Liste · **fett** · | Tabelle | mit | Spalten |',
                border: OutlineInputBorder()),
          ),
        ]),
      );
}

// ------------------------------------------------------------------ Markdown (einfache Teilmenge)

/// Zeigt einfaches Markdown: #/##/### Überschriften, - und 1. Listen, | Tabellen |, **fett**, *kursiv*.
class MarkdownText extends StatelessWidget {
  final String text;
  const MarkdownText(this.text, {super.key});

  static List<InlineSpan> _inline(String s, TextStyle? base) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*');
    var i = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > i) spans.add(TextSpan(text: s.substring(i, m.start)));
      if (m.group(1) != null) {
        spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else {
        spans.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      i = m.end;
    }
    if (i < s.length) spans.add(TextSpan(text: s.substring(i)));
    return spans;
  }

  Widget _rich(String s, TextStyle? style) => Text.rich(TextSpan(style: style, children: _inline(s, style)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.45);
    final out = <Widget>[];
    final lines = text.replaceAll('\r', '').split('\n');
    var i = 0;
    while (i < lines.length) {
      final l = lines[i].trimRight();
      final t = l.trim();
      if (t.isEmpty) {
        i++;
        continue;
      }
      if (t.startsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          final cells = lines[i].trim().replaceAll(RegExp(r'^\||\|$'), '').split('|').map((c) => c.trim()).toList();
          if (!cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c))) rows.add(cells);
          i++;
        }
        if (rows.isNotEmpty) {
          final n = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
          out.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                border: TableBorder(horizontalInside: BorderSide(color: theme.dividerColor)),
                children: [
                  for (var r = 0; r < rows.length; r++)
                    TableRow(
                      decoration: r == 0 ? BoxDecoration(color: theme.colorScheme.surfaceContainerHighest) : null,
                      children: [
                        for (var c = 0; c < n; c++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: _rich(c < rows[r].length ? rows[r][c] : '',
                                r == 0 ? body?.copyWith(fontWeight: FontWeight.w600) : body),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ));
        }
        continue;
      }
      final h = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(t);
      if (h != null) {
        final level = h.group(1)!.length;
        final style = level == 1
            ? theme.textTheme.titleLarge
            : (level == 2 ? theme.textTheme.titleMedium : theme.textTheme.titleSmall);
        out.add(Padding(padding: const EdgeInsets.only(top: 14, bottom: 4), child: _rich(h.group(2)!, style)));
        i++;
        continue;
      }
      final b = RegExp(r'^[-*]\s+(.*)$').firstMatch(t);
      final n = RegExp(r'^(\d+)\.\s+(.*)$').firstMatch(t);
      if (b != null || n != null) {
        out.add(Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Text(b != null ? '•' : '${n!.group(1)}.', style: body)),
            Expanded(child: _rich(b != null ? b.group(1)! : n!.group(2)!, body)),
          ]),
        ));
        i++;
        continue;
      }
      // Absatz: aufeinanderfolgende Zeilen zusammenfassen
      final para = <String>[t];
      i++;
      while (i < lines.length) {
        final x = lines[i].trim();
        if (x.isEmpty || x.startsWith('|') || x.startsWith('#') || RegExp(r'^([-*]|\d+\.)\s').hasMatch(x)) break;
        para.add(x);
        i++;
      }
      out.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: _rich(para.join(' '), body)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }
}
