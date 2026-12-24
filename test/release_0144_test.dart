import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/ui/settings_page.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/snapshot.dart';
import 'package:tvlight/ui/holdings_page.dart';

void main() {
  testWidgets('Version und Build stehen vor den Portfolioeinstellungen',
      (tester) async {
    await tester.runAsync(loadAppVersion);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: SettingsPage())));
    expect(find.text('HeimTicker 0.14.4 · Build 29'), findsOneWidget);
  });
  testWidgets('Bestand zeigt den gewählten Vergleich für dieselben Käufe',
      (tester) async {
    final now = today();
    final start = now.subtract(const Duration(days: 3));
    appStore.settings.benchmark = 'EUNL.DE';
    appStore.benchmark = [PricePoint(start, 50), PricePoint(now, 60)];
    appStore.instruments['a'] = Instrument(id: 'a', name: 'Demo', kind: 'ETF');
    appStore.transactions.add(Txn(
        id: '1',
        date: start,
        type: 'KAUF',
        instrumentId: 'a',
        quantity: 2,
        price: 100));
    await tester.pumpWidget(const MaterialApp(home: HoldingsPage()));
    expect(find.textContaining('MSCI World · EUNL.DE'), findsOneWidget);
    expect(find.textContaining(fmtEur(240)), findsWidgets);
    final tile = buildTile(appStore, TileConfig(id: 'p', type: 'PORTFOLIO'));
    expect(tile['rows'].toString(), contains('EUNL.DE'));
  });
  test(
      'Kaufgebühr, mehrere Einzahlungen, anteiliger Abgang, keine Zukunftskurse',
      () {
    final s = AppStore();
    final date = DateTime.utc(2025, 2, 1);
    DateTime at(int n) => date.add(Duration(days: n));
    s.instruments['a'] = Instrument(id: 'a', name: 'Demo', kind: 'ETF');
    void book(int n, String kind, double qty, double price, [double fee = 0]) =>
        s.transactions.add(Txn(
            id: 't$n',
            date: at(n),
            type: kind,
            instrumentId: 'a',
            quantity: qty,
            price: price,
            fees: fee));
    book(1, 'KAUF', 1, 99, 1);
    book(3, 'KAUF', 1, 200);
    book(4, 'VERKAUF', 1, 350);
    book(8, 'KAUF', 1, 1000);
    s.benchmark = [
      PricePoint(at(0), 50),
      PricePoint(at(3), 100),
      PricePoint(at(5), 120),
      PricePoint(at(8), 900)
    ];
    final w = s.worthOn(at(5));
    expect(w.invested, 150);
    expect(s.benchmarkInvestment(w)?.value, 240);
    s.benchmark = [PricePoint(at(3), 100), PricePoint(at(5), 120)];
    expect(s.benchmarkInvestment(w), isNull);
    book(6, 'VERKAUF', 1, 50);
    book(7, 'KAUF', 1, 120);
    expect(s.benchmarkInvestment(s.worthOn(at(7)))?.value, 120);
    expect(s.benchmarkInvestment(s.worthOn(at(20))), isNull);
    s.settings.benchmark = '-';
    expect(s.benchmarkInvestment(w), isNull);
  });
}
