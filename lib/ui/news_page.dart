// Reiter "Nachrichten" (ab 0.3.0): Schlagzeilen zu Portfolio und Favoriten.

import 'package:flutter/material.dart';

import '../core/news.dart';
import '../core/store.dart';
import 'links.dart';

class NewsPage extends StatefulWidget {
  /// Vorauswahl einer Position (aus der Positionsseite); null = alle.
  final String? instrumentId;
  final bool standalone;
  const NewsPage({super.key, this.instrumentId, this.standalone = false});
  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  String? _inst;
  bool _onlyUnread = false, _onlyAdhoc = false;
  final Set<String> _providers = {};

  @override
  void initState() {
    super.initState();
    _inst = widget.instrumentId;
    // Erst nach dem Start laden, damit der erste Bildaufbau nicht mit Netzabrufen konkurriert.
    Future.delayed(Duration(seconds: widget.standalone ? 0 : 5), () {
      if (!mounted) return;
      final inst = appStore.instruments[widget.instrumentId];
      final inScope = inst != null && appStore.newsInstruments().any((i) => i.id == inst.id);
      if (inst != null && !inScope && !appStore.news.any((n) => n.instrumentIds.contains(inst.id))) {
        appStore.refreshNews(only: [inst]);
      } else {
        appStore.refreshNews();
      }
    });
  }

  String _ago(DateTime t) {
    final m = DateTime.now().toUtc().difference(t).inMinutes;
    if (m < 60) return 'vor ${m < 1 ? 1 : m} Min.';
    if (m < 24 * 60) return 'vor ${m ~/ 60} Std.';
    final l = t.toLocal();
    return '${l.day.toString().padLeft(2, '0')}.${l.month.toString().padLeft(2, '0')}.${l.year}';
  }

  List<NewsItem> _filtered() => appStore.news.where((n) {
        if (_inst != null && !n.instrumentIds.contains(_inst)) return false;
        if (_onlyUnread && appStore.newsRead.contains(n.id)) return false;
        if (_onlyAdhoc && !n.adhoc) return false;
        if (_providers.isNotEmpty && n.providers.intersection(_providers).isEmpty) return false;
        return true;
      }).toList();

  Widget _sentiment(BuildContext context, double s) {
    final c = s >= 0.15 ? Colors.green.shade700 : (s <= -0.15 ? Colors.red.shade700 : Colors.grey.shade600);
    return Tooltip(
      message: 'Stimmungswert Alpha Vantage: ${s.toStringAsFixed(2).replaceAll('.', ',')}',
      child: Chip(
        label: Text(sentimentLabel(s), style: TextStyle(color: c, fontSize: 11)),
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: c),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final insts = appStore.newsInstruments();
        final list = _filtered();
        final active = appStore.settings.newsSources;
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DropdownButton<String?>(
                value: _inst,
                hint: const Text('Alle Positionen'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Alle Positionen')),
                  for (final i in insts) DropdownMenuItem<String?>(value: i.id, child: Text(i.name)),
                  if (_inst != null && !insts.any((i) => i.id == _inst))
                    DropdownMenuItem<String?>(value: _inst, child: Text(appStore.instruments[_inst]?.name ?? _inst!)),
                ],
                onChanged: (v) => setState(() => _inst = v),
              ),
              FilterChip(
                  label: const Text('ungelesen'),
                  selected: _onlyUnread,
                  onSelected: (v) => setState(() => _onlyUnread = v)),
              FilterChip(
                  label: const Text('Ad-hoc'), selected: _onlyAdhoc, onSelected: (v) => setState(() => _onlyAdhoc = v)),
              for (final p in active)
                FilterChip(
                  label: Text(const {
                        'YAHOO': 'Yahoo',
                        'EQS': 'EQS',
                        'GOOGLE': 'Google News',
                        'FINNHUB': 'Finnhub',
                        'ALPHAVANTAGE': 'Alpha Vantage'
                      }[p] ??
                      p),
                  selected: _providers.contains(p),
                  onSelected: (v) => setState(() => v ? _providers.add(p) : _providers.remove(p)),
                ),
              IconButton(
                tooltip: 'Nachrichten neu laden',
                icon: appStore.newsBusy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
                onPressed: appStore.newsBusy ? null : () => appStore.refreshNews(force: true),
              ),
              TextButton.icon(
                icon: const Icon(Icons.done_all),
                label: const Text('alle gelesen'),
                onPressed: list.isEmpty ? null : () => appStore.markNewsRead(list.map((n) => n.id)),
              ),
            ]),
          ),
          if (appStore.newsError != null)
            ExpansionTile(
              dense: true,
              leading: Icon(Icons.warning_amber, color: theme.colorScheme.error),
              title: const Text('Einige Quellen haben nicht geantwortet'),
              children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(appStore.newsError!, style: theme.textTheme.bodySmall)),
              ],
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              '${list.length} Meldungen · ${appStore.unreadNews} ungelesen'
              '${appStore.newsUpdatedAt == null ? '' : ' · Stand ${_ago(appStore.newsUpdatedAt!.toUtc())}'}'
              ' · nur Schlagzeilen, Artikel öffnen sich im Browser',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: insts.isEmpty && _inst == null
                ? const Center(
                    child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Keine Positionen im Bestand und keine Favoriten – '
                            'Nachrichten werden zu Portfolio- und Favoritenwerten geholt.')))
                : list.isEmpty
                    ? Center(child: Text(appStore.newsBusy ? 'Lade Nachrichten …' : 'Keine Meldungen für diese Auswahl.'))
                    : ListView.separated(
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, k) {
                          final n = list[k];
                          final unread = !appStore.newsRead.contains(n.id);
                          final names = n.instrumentIds
                              .map((id) => appStore.instruments[id]?.name)
                              .whereType<String>()
                              .join(', ');
                          return ListTile(
                            leading: n.adhoc
                                ? Icon(Icons.campaign, color: theme.colorScheme.error)
                                : Icon(unread ? Icons.circle : Icons.circle_outlined,
                                    size: 12, color: unread ? theme.colorScheme.primary : theme.disabledColor),
                            title: Text(
                              n.adhoc ? 'Ad-hoc · ${n.title}' : n.title,
                              style: unread ? const TextStyle(fontWeight: FontWeight.w600) : null,
                            ),
                            subtitle: Text(
                              '${n.source} · ${_ago(n.published)}${names.isEmpty ? '' : ' · $names'}'
                              '${n.summary.isEmpty ? '' : '\n${n.summary}'}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: n.sentiment == null ? null : _sentiment(context, n.sentiment!),
                            onTap: () async {
                              await appStore.markNewsRead([n.id]);
                              if (context.mounted) await openUrl(context, n.link);
                            },
                          );
                        },
                      ),
          ),
        ]);
      },
    );
    if (!widget.standalone) return body;
    return Scaffold(
      appBar: AppBar(title: Text('Nachrichten: ${appStore.instruments[widget.instrumentId]?.name ?? ''}')),
      body: body,
    );
  }
}
