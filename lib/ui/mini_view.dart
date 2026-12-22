import 'dart:async';

import 'package:flutter/material.dart';

import '../core/store.dart';
import 'common.dart';

/// Mini-Fenster für Windows und Linux-Desktops ohne Plasmoid (Entscheidung E4).
/// Zeigt ein Dashboard; Auswahl oben, Start mit "--mini" (optional "--dashboard=Name").
class MiniView extends StatefulWidget {
  final String? dashboardName;
  const MiniView({super.key, this.dashboardName});
  @override
  State<MiniView> createState() => _MiniViewState();
}

class _MiniViewState extends State<MiniView> {
  Timer? _timer;
  String? _dashId;

  @override
  void initState() {
    super.initState();
    for (final d in appStore.dashboards) {
      if (d.name == widget.dashboardName) _dashId = d.id;
    }
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => appStore.refreshPrices());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: appStore,
        builder: (context, _) {
          final snap = appStore.snapshot;
          final tiles = (snap?['tiles'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
          final dash = appStore.dashboards.isEmpty
              ? null
              : appStore.dashboards.firstWhere((d) => d.id == _dashId, orElse: () => appStore.dashboards.first);
          final shown = dash == null
              ? tiles
              : [
                  for (final id in dash.tileIds) ...tiles.where((t) => t['id'] == id),
                ];
          return ListView(padding: const EdgeInsets.all(8), children: [
            Row(children: [
              if (appStore.dashboards.length > 1)
                DropdownButton<String>(
                  value: dash?.id,
                  isDense: true,
                  items: [
                    for (final d in appStore.dashboards) DropdownMenuItem(value: d.id, child: Text(d.name)),
                  ],
                  onChanged: (v) => setState(() => _dashId = v),
                ),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(snap?['updatedLabel'] as String? ?? '', style: Theme.of(context).textTheme.bodySmall)),
              appStore.busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(
                      tooltip: 'Aktualisieren',
                      icon: const Icon(Icons.refresh, size: 18),
                      onPressed: () => appStore.refreshPrices(),
                    ),
            ]),
            for (final t in shown) TileCard(tile: t),
          ]);
        },
      ),
    );
  }
}
