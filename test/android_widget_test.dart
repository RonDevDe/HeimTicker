import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/ui/widget_editor.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/snapshot.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/core/tile_kinds.dart';

void main() {
  test('Zeitraum bleibt beim Wechsel zwischen Wert, Liste und Portfolio erhalten', () {
    for (final p in ['1T', '1W', '1M', '1J', '5J', '10J', 'MAX']) {
      final tile = TileConfig(id: 'a', type: 'KURSCHART', range: p);
      applyTileKind(tile, 'PORTFOLIO', 'CHART');
      expect(tile.range, p);
      applyTileKind(tile, 'FAVORITEN', 'DETAIL');
      expect(tile.range, p);
      applyTileKind(tile, 'WERT', 'BENCHMARK');
      expect(tile.range, p);
    }
    expect(rangeLabels['MAX'], startsWith('Max'));
  });

  test('Max verwendet auch bei Analyse und Favoriten alle verfügbaren Kurse', () {
    final s = AppStore();
    s.instruments['i'] = Instrument(id: 'i', name: 'Test', favorite: true);
    s.series['i'] = [PricePoint(DateTime.utc(2000), 10), PricePoint(today().subtract(const Duration(days: 1)), 15), PricePoint(today(), 20)];
    for (final type in ['ANALYSE', 'KURSCHART', 'FAVORITEN', 'LISTE']) {
      final t = TileConfig(id: 'a', type: type, instrumentId: type == 'LISTE' ? '' : 'i', range: 'MAX');
      final snapshot = buildTile(s, t);
      if (type == 'FAVORITEN' || type == 'LISTE') {
        expect(snapshot['rows'].toString(), contains(fmtPct(1)));
      } else {
        expect(snapshot['spark'], [10, 15, 20]);
      }
    }
  });

  test('Android-Konfigurationen überstehen Sicherung und Import ohne Dashboard-Zuordnung', () {
    final s = AppStore();
    final inst = Instrument(id: 'i', name: 'Test', symbol: 'TEST');
    s.instruments[inst.id] = inst;
    final t = TileConfig(id: 'dashboard', type: 'KURSCHART', instrumentId: inst.id, range: '5J');
    s.tiles.add(t);
    s.ensureDashboards();
    s.applyBackup({
      ...s.toBackup(),
      'androidTiles': [for (final p in ['1W', 'MAX']) {...t.toJson(), 'id': 'android-$p', 'range': p}],
    });
    s.applyBackup(s.toBackup());
    final now = today();
    s.series['i'] = [PricePoint(DateTime.utc(2000), 1), PricePoint(now.subtract(const Duration(days: 3)), 2), PricePoint(now, 3)];
    final snap = buildSnapshots(s);
    expect(snap['tiles'], hasLength(1));
    expect(s.dashboards.single.tileIds, ['dashboard']);
    expect(snap['androidTiles'], hasLength(2));
    final android = (snap['androidTiles'] as List).cast<Map<String, dynamic>>();
    expect(android.first['spark'], [2, 3]);
    expect(android.last['spark'], [1, 2, 3]);
    expect(android.last['rangeLabel'], rangeLabels['MAX']);
    expect(android.last['id'], 'android-MAX');
    s.importSettingsJson(s.exportSettingsJson());
    expect(buildSnapshots(s)['androidTiles'], hasLength(2));
    expect(s.tiles.single.range, '5J');
    expect(s.dashboards.single.tileIds, [s.tiles.single.id]);
    s.applyBackup({'tiles': [t.toJson()]});
    expect(buildSnapshots(s)['androidTiles'], isEmpty);
  });

  testWidgets('Zwei Android-Widgets ohne Dashboard erstellen, bearbeiten und löschen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      appStore.instruments.clear();
      appStore.androidTiles.clear();
    });
    appStore.instruments['i'] = Instrument(id: 'i', name: 'Testwert');
    var commits = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, refresh) => AndroidWidgetSection(onChanged: () async {
        refresh(() => commits++);
      }),
    ))));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }
    for (final period in ['1W', 'MAX']) {
      await tap('Android-Widget anlegen');
      await tap('3 · Darstellung');
      for (final label in widgetRangeLabels.values) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
      }
      await tap(rangeLabels[period]!);
      await tap('Speichern');
    }
    final widgets = appStore.androidTiles;
    expect(widgets.map((e) => e.range), ['1W', 'MAX']);
    expect(widgets.map((e) => e.instrumentId), ['i', 'i']);
    final id = widgets.first.id;
    expect(id, isNot(widgets.last.id));
    await tap('Testwert');
    await tap('3 · Darstellung');
    await tap('1 Tag');
    await tap('Speichern');
    expect(widgets.first.id, id);
    expect(widgets.map((e) => e.range), ['1T', 'MAX']);
    await tap('Testwert');
    await tester.tap(find.byTooltip('Löschen'));
    await tester.pumpAndSettle();
    await tap('OK');
    expect(widgets.single.range, 'MAX');
    expect(appStore.tiles, isEmpty);
    expect(appStore.dashboards, isEmpty);
    expect(commits, 4);
  });

  test('1 Tag zeigt nicht den mehrtägigen Wochenendpuffer', () {
    final s = AppStore();
    final now = today();
    s.instruments['i'] = Instrument(id: 'i', name: 'Test');
    s.series['i'] = [for (var i = 4; i >= 0; i--) PricePoint(now.subtract(Duration(days: i)), 10.0 - i)];
    for (final type in ['KURSCHART', 'EINZELWERT', 'KURS_BENCH', 'ANALYSE', 'ONLINE']) {
      final tile = TileConfig(id: 'a', type: type, instrumentId: 'i', range: '1T');
      expect(buildTile(s, tile)['spark'], [9, 10], reason: type);
    }
  });

  test('Aus Analyse und Vergleich übernommene Zeiträume fallen nicht auf Max zurück', () {
    final now = DateTime.utc(2026, 12, 22);
    for (final e in const {'3M': 3, '6M': 6, '2J': 24, '3J': 36}.entries) {
      expect(rangeStart(e.key, now), DateTime.utc(2026, 12 - e.value, 22));
      expect(widgetRangeLabels, contains(e.key));
    }
  });
}
