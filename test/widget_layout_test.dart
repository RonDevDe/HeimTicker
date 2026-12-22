import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/ui/common.dart';

void main() {
  testWidgets('Lange Benchmarknamen bleiben in der Diagrammlegende', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
      width: 260,
      child: SnapshotChart(chart: {
        'dates': ['2026-01-01', '2026-02-01'],
        'lines': [
          [100, 103]
        ],
        'labels': ['Vanguard FTSE All-World UCITS ETF (USD) Accumulating · VWCE.DE'],
      }),
    ))));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lange Kennzahlen und kompakte Titel bleiben in der Kachel', (tester) async {
    for (final compact in [false, true]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SizedBox(
        width: 184,
        height: 276,
        child: TileCard(height: 276, tile: {
          'title': 'Meine ausführliche Depotübersicht',
          'headline': '123.456.789,00 EUR',
          'style': {'compactHeader': compact},
          'rows': [
            {'label': 'Status', 'value': 'Noch keine Vergleichsdaten für diesen Zeitraum verfügbar'}
          ],
        }),
      ))));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Bei knappem Platz haben Diagramme Vorrang vor Zusatzzeilen', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
      width: 285,
      height: 184,
      child: TileCard(height: 184, tile: {
        'title': 'ETF',
        'headline': '120 EUR',
        'sub': '1 Woche',
        'spark': [1.0, 2.0, 3.0],
        'rows': [
          {'label': 'A', 'value': '1'},
          {'label': 'B', 'value': '2'}
        ],
      }),
    ))));
    expect(find.byType(Sparkline), findsOneWidget);
  });
}
