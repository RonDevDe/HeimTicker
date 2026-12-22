import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/snapshot.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/ui/common.dart';
import 'package:tvlight/ui/forms.dart';
import 'package:tvlight/ui/widget_editor.dart';

void main() {
  late TileConfig saved;
  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, TileConfig tile,
      {bool android = false, bool preset = false, double width = 1280}) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      appStore.instruments.clear();
      appStore.series.clear();
    });
    for (final id in ['Alpha', 'Beta']) {
      appStore.instruments[id] = Instrument(id: id, name: id, favorite: true);
      appStore.series[id] = [
        PricePoint(DateTime.utc(2000), 10),
        PricePoint(today().subtract(const Duration(days: 1)), 15),
        PricePoint(today(), 20)
      ];
    }
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      final result = await Navigator.push<TileResult>(
                          context,
                          MaterialPageRoute(
                              builder: (_) => WidgetEditorPage(
                                  existing: preset ? null : tile, preset: preset ? tile : null, androidOnly: android)));
                      saved = result!.tile!;
                    },
                    child: const Text('Editor'))))));
    await tap(tester, 'Editor');
  }

  testWidgets('Ampel → Chart reaktiviert Grafik, Zeitraum und Dashboard-Raster', (tester) async {
    final original =
        TileConfig(id: 'a', type: 'AMPEL', instrumentId: 'Alpha', showChart: false, layout: 'ZEILEN', cells: '3x3');
    await open(tester, original);
    await tap(tester, '2 · Umfang');
    await tap(tester, 'Beta');
    await tap(tester, '3 · Darstellung');
    await tap(tester, 'Einzelchart');
    await tap(tester, widgetRangeLabels['MAX']!);
    final card = tester.widget<TileCard>(find.byType(TileCard));
    expect(card.widgetLook, isFalse);
    expect(card.tile['spark'], [10, 15, 20]);
    expect(find.byType(SnapshotChart), findsOneWidget);
    final grid = dashboardGrid(1280 - 24);
    expect(tester.getSize(find.byType(TileCard)), Size(3 * grid.cw, 3 * grid.ch));
    await tap(tester, '4 · Format');
    expect(find.text('zu klein'), findsWidgets);
    await tap(tester, 'Speichern');
    expect(saved.type, 'KURSCHART');
    expect(saved.instrumentId, 'Beta');
    expect(saved.layout, 'STANDARD');
    expect(saved.showChart, isTrue);
    expect(saved.range, 'MAX');
    expect(original.type, 'AMPEL');
  });

  testWidgets('Analysen übernehmen die sichtbaren Standardlinien und sperren zu kleine Größen', (tester) async {
    await open(tester, TileConfig(id: 'a', type: 'EINZELWERT', instrumentId: 'Alpha', cells: '2x1'));
    await tap(tester, 'Analysen');
    await tap(tester, '2 · Umfang');
    await tap(tester, 'Beta');
    await tap(tester, '3 · Darstellung');
    await tap(tester, 'Gleitende Durchschnitte (SMA)');
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'SMA50')).selected, isTrue);
    await tap(tester, 'SMA50');
    await tap(tester, '4 · Format');
    final small = find.ancestor(of: find.text(cellLabel('2x1')), matching: find.byType(InkWell));
    expect(tester.widget<InkWell>(small.first).onTap, isNull);
    await tap(tester, 'Speichern');
    expect(saved.type, 'SPEZIAL');
    expect(saved.module, 'SMA');
    expect(saved.indicators, 'SMA200');
    expect(saved.instrumentId, 'Beta');
    expect(saved.cells, fitCells('SPEZIAL', '2x1'));
  });

  testWidgets('Entwicklung: Benchmark am Einzelwert auswählen', (tester) async {
    await open(tester, TileConfig(id: 'a', type: 'PORTFOLIO'));
    await tap(tester, 'Entwicklung');
    await tap(tester, '2 · Umfang');
    await tap(tester, 'Einzelwert');
    await tap(tester, '3 · Darstellung');
    await tap(tester, 'Chart gegen Benchmark');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tap(tester, benchmarkLabels['^GDAXI']!);
    await tap(tester, 'Speichern');
    expect(saved.type, 'KURS_BENCH');
    expect(saved.benchmark, '^GDAXI');
  });

  for (final (type, module) in [('SPEZIAL', 'SMA'), ('SPEZIAL', 'BOLLINGER'), ('FIRMA', 'SIMULATION')]) {
    testWidgets('Vorlage $module erhält eigene ID und behält ihre Optionen', (tester) async {
      final preset = TileConfig(
          id: 'vorlage',
          type: type,
          instrumentId: 'Beta',
          module: module,
          scenarioId: type == 'FIRMA' ? 'sim' : '',
          indicators: 'SMA50,SMA200,BOLLINGER,KERZEN',
          benchmark: '^GDAXI',
          range: '3J');
      await open(tester, preset, preset: true, width: 390);
      await tap(tester, '3 · Darstellung');
      expect(tester.widget<TileCard>(find.byType(TileCard)).tile['type'], type);
      await tap(tester, 'Speichern');
      expect(saved.id, isNot(preset.id));
      expect(saved.type, type);
      expect(saved.module, module);
      expect(saved.instrumentId, 'Beta');
      expect(saved.indicators, preset.indicators);
      expect(saved.scenarioId, preset.scenarioId);
      expect(saved.benchmark, '^GDAXI');
      expect(saved.range, '3J');
      expect(cellsFit(type, saved.cells), isTrue);
    });
  }

  testWidgets('Titel wechselt live zwischen eigenem Text, Aus und Automatik', (tester) async {
    await open(tester, TileConfig(id: 't', type: 'EINZELWERT', instrumentId: 'Alpha'), android: true);
    await tap(tester, '4 · Format');
    expect(tester.widget<TileCard>(find.byType(TileCard)).widgetLook, isTrue);
    await tap(tester, 'Eigener Titel');
    await tester.enterText(find.byType(TextField).first, 'Mein Depot');
    await tester.pumpAndSettle();
    final visible = find.descendant(of: find.byType(TileCard), matching: find.textContaining('Mein Depot'));
    expect(visible, findsOneWidget);
    await tap(tester, 'Aus');
    expect(visible, findsNothing);
    await tap(tester, 'Eigener Titel');
    expect(visible, findsOneWidget);
    await tap(tester, 'Automatisch');
    expect(visible, findsNothing);
    await tap(tester, 'Speichern');
    expect(saved.title, isEmpty);
    expect(saved.showTitle, isTrue);
  });
}
