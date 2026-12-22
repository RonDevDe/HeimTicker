import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/ui/analysis_page.dart';
import 'package:tvlight/ui/history_page.dart';

void main() {
  testWidgets('Entwicklung bietet auch 3 Monate und Max als Zeitraum an', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    await tester.tap(find.widgetWithText(ChoiceChip, '3M'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '3M')).selected, isTrue);
    expect(find.widgetWithText(ChoiceChip, 'Max'), findsOneWidget);
  });

  testWidgets('Fehlende Analysehistorie wechselt nicht auf einen fremden Wert', (tester) async {
    appStore.instruments['a'] = Instrument(id: 'a', name: 'Neue Aktie');
    appStore.instruments['b'] = Instrument(id: 'b', name: 'Andere Aktie');
    appStore.series['b'] = [for (var i = 1; i <= 50; i++) PricePoint(DateTime.utc(2025, 1, i), i.toDouble())];
    addTearDown(() {
      appStore.instruments.clear();
      appStore.series.clear();
    });
    await tester.pumpWidget(const MaterialApp(home: AnalysisPage(instrumentId: 'a', standalone: true)));
    expect(find.textContaining('mindestens 30'), findsOneWidget);
  });
}
