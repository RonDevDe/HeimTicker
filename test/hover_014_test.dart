import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:tvlight/ui/common.dart';
import 'package:tvlight/core/models.dart';

void main() {
  testWidgets(
      'Dashboard vergleicht Indexpunkte mit Datum und Symbol statt Euro',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SnapshotChart(chart: const {
      'dates': ['2024-02-05', '2024-02-06'],
      'labels': ['Beispiel'],
      'identifiers': ['ABC.DE'],
      'lines': [
        [100, 101]
      ],
      'unit': 'Pkt.',
    }))));
    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    final bar = data.lineBarsData.first;
    final text = data.lineTouchData.touchTooltipData
        .getTooltipItems([LineBarSpot(bar, 0, bar.spots.first)])
        .first!
        .text;
    expect(text, contains('05.02.2024'));
    expect(text, contains('ABC.DE · Beispiel'));
    expect(text, contains('Pkt.'));
    expect(text, isNot(contains('€')));
  });
  testWidgets(
      'Kursvergleich zeigt Zeitpunkt einmal und Originalwerte statt Logarithmen',
      (tester) async {
    final d = DateTime.utc(2025, 2, 7, 14, 35);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DateLineChart(log: true, lines: [
      ChartLine('SAP.DE · SAP', Colors.red, [PricePoint(d, 100)]),
      ChartLine('XYZ · Beispiel', Colors.blue, [PricePoint(d, 10)]),
    ]))));
    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    final items = data.lineTouchData.touchTooltipData.getTooltipItems([
      for (final (i, bar) in data.lineBarsData.indexed)
        LineBarSpot(bar, i, bar.spots.first),
    ]);
    expect(items.first!.text, contains('07.02.2025 14:35'));
    expect(items.first!.text, contains('SAP.DE · SAP'));
    expect(items.first!.text, contains('100'));
    expect(items.last!.text, isNot(contains('07.02')));
    expect(items.last!.textStyle.color, Colors.blue);
  });
}
