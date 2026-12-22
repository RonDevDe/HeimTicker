import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/engine.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/simulation.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/ui/company_holding.dart';
import 'package:tvlight/ui/holdings_page.dart';

final inst = Instrument(id: 'a', name: 'Aktie');
final date = DateTime.utc(2026, 2, 1);
Txn trade(String type, double qty, double price, double fees, DateTime d) =>
    Txn(id: type, instrumentId: inst.id, date: d, type: type, quantity: qty, price: price, fees: fees);

void main() {
  test('Erstkauf nach Stichtag erzeugt keinen vorgezogenen Historienpunkt', () {
    final history = portfolioHistory(
      instruments: {'a': inst},
      transactions: [trade('KAUF', 3, 10, 0, date.add(const Duration(days: 1)))],
      manual: [],
      series: {},
      spotSeries: {},
      settings: Settings(),
      until: date,
    );
    expect(history, isEmpty);
  });

  test('Ganzstücke: exakt passendes Budget nicht durch Rundungsfehler unterschreiten', () {
    SimResult buy(double budget) => simulate(
          holding: const HoldingCost(0, 0, 0, 0, null),
          buyLo: 0.10,
          qtyMode: 'BETRAG',
          qty: budget,
          wholeShares: true,
          buyFee: const FeeRule(0, 0),
          sellFee: const FeeRule(0, 0),
          sellPrices: const [],
        );
    expect(buy(0.30).buyQuantity, 3);
    expect(buy(0.299999).buyQuantity, 2);
  });

  test('Gespeichertes Betrags-Szenario behält Bruchstücke beim Kopieren', () {
    final s = SimScenario.fromJson({'id': 's', 'qtyMode': 'BETRAG', 'wholeShares': false});
    expect(s.copy().toJson()['wholeShares'], isFalse);
    expect(SimScenario.fromJson({'id': 'alt'}).toJson()['wholeShares'], isTrue);
  });

  group('Stichtag heute', () {
    setUp(() {
      final now = today();
      final later = now.add(const Duration(days: 1));
      appStore.instruments['a'] = inst;
      appStore.transactions.addAll([trade('KAUF', 3, 10, 1, now), trade('VERKAUF', 1, 40, 2, later)]);
      appStore.series['a'] = [PricePoint(now, 15), PricePoint(later, 40)];
    });
    tearDown(() {
      appStore.instruments.clear();
      appStore.transactions.clear();
      appStore.series.clear();
    });
    testWidgets('Firmenbestand nutzt Buchungskurs und ignoriert morgigen Verkauf', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: CompanyHoldingTab(inst: inst))));
      expect(find.text('3 Stück'), findsOneWidget);
      expect(find.text('Kurs 10,00 €'), findsOneWidget);
      expect(find.text('30,00 €'), findsOneWidget);
    });
    testWidgets('Nicht endliche Stückzahl kann nicht gespeichert werden', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: CompanySimulationTab(inst: inst))));
      await tester.binding.setSurfaceSize(const Size(800, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'Stück'), 'NaN');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed, isNull);
      expect(find.textContaining('Menge: alles (3,00 Stück)'), findsOneWidget);
    });
    testWidgets('Simulation verwendet heutigen Bestand', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: CompanySimulationTab(inst: inst))));
      expect(find.textContaining('Menge: alles (3,00 Stück)'), findsOneWidget);
    });
    testWidgets('Bestandsliste nutzt dieselbe Stückzahl wie die Bewertung', (tester) async {
      final previous = appStore.settings.holdingsTop;
      addTearDown(() => appStore.settings.holdingsTop = previous);
      appStore.settings.holdingsTop = [];
      await tester.pumpWidget(const MaterialApp(home: HoldingsPage()));
      expect(find.textContaining('3 Stück ·'), findsOneWidget);
    });
  });

  test('Verkaufsgebühr höchstens Kurswert, Kaufgebühr bleibt ungekürzt', () {
    const fee = FeeRule(5, 0);
    const state = SimState(1, 7);
    expect(state.sellAt(2, fee).$1, -7);
    expect(fee.of(2), 5);
  });

  test('Teilverkauf: heutiger Nettoerlös stimmt mit Portfolio überein', () {
    final tx = [trade('KAUF', 10, 10, 2, DateTime.utc(2026)), trade('VERKAUF', 6, 20, 1, date)];
    final settings = Settings(saleFeeFixed: 2, saleFeePct: 0.01);
    final portfolio = valueAt(date, {'a': inst}, tx, [], {}, {}, settings);
    final position = positionResult(inst, date, tx, [], [], {}, settings);
    expect(position.value, closeTo(77.2, 1e-9));
    expect(position.value, portfolio.value);
    expect(position.gain, closeTo(94.2, 1e-9));
  });
}
