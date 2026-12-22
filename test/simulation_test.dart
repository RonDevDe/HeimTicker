// Bestand, Gewinnschwelle und Simulation Nachkauf/Verkauf (ab 0.12.0) – gleiche Zahlen wie
// reference/test_simulation.py und Zeichenfläche 17. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/company.dart' show ChartMark;
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/simulation.dart';

Txn tx(String type, double q, double p, double f, int m) =>
    Txn(id: 't$m$type', date: DateTime.utc(2026, m, 1), type: type, instrumentId: 'x', quantity: q, price: p, fees: f);

void main() {
  const sell = FeeRule(4.90, 0.0025);

  test('Bestand nach Durchschnittsmethode mit Kaufgebühren', () {
    final h = holdingCost('x', [tx('KAUF', 15, 121.80, 6.90, 2), tx('KAUF', 15, 117.20, 6.90, 5), tx('KAUF', 10, 114.90, 6.90, 9)]);
    expect(h.quantity, 40);
    expect(h.cost, closeTo(15 * 121.8 + 15 * 117.2 + 10 * 114.9 + 20.7, 1e-9));
    expect(h.avgBuyFee, closeTo(6.90, 1e-9));
    expect(h.lastBuyFee, 6.90);
  });

  test('Verkauf mindert Kosten anteilig, Komplettverkauf setzt auf 0', () {
    var h = holdingCost('x', [tx('KAUF', 10, 100, 10, 1), tx('VERKAUF', 4, 150, 5, 2)]);
    expect(h.quantity, 6);
    expect(h.cost, closeTo(606, 1e-9));
    h = holdingCost('x', [tx('KAUF', 10, 100, 10, 1), tx('VERKAUF', 10, 150, 5, 2)]);
    expect(h.quantity, 0);
    expect(h.cost, 0);
  });

  test('Zahlen aus dem Mockup', () {
    const h = HoldingCost(40, 4736.0, 3, 20.7, 6.9);
    final r = simulate(
        holding: h, buyLo: 95, buyHi: 105, qty: 20, buyFee: buyFeeFor('AVG', h, const FeeRule(0, 0)), sellFee: sell, sellPrices: zonePrices(150, 165));
    expect(r.buys.single.price, 100);
    expect(r.after.quantity, 60);
    expect(r.after.cost, closeTo(6742.90, 1e-9));
    expect(r.after.avgPrice, closeTo(112.3816, 1e-3));
    expect(r.before.breakEven(sell), closeTo(118.8195, 1e-3));
    expect(r.after.breakEven(sell), closeTo(112.7452, 1e-3));
    final (g, pct) = r.after.sellAt(157.5, sell);
    expect(g, closeTo(2678.575, 1e-2));
    expect(pct, closeTo(0.397, 1e-3));
    final (g0, _) = r.after.sellAt(r.after.breakEven(sell)!, sell);
    expect(g0, closeTo(0, 1e-9));
    expect(r.sellPrices, [150, 157.5, 165]);
  });

  test('Teilkäufe und Betrag', () {
    expect(tranchePrices(95, 105, 'MID', 0, 3), [95, 100, 105]);
    expect(tranchePrices(105, 95, 'LOW', 0, 1), [95]);
    const empty = HoldingCost(0, 0, 0, 0, null);
    const fee = FeeRule(4.90, 0.0025);
    var r = simulate(holding: empty, buyLo: 95, buyHi: 105, qty: 30, tranches: 3, buyFee: fee, sellFee: sell, sellPrices: const []);
    expect([for (final b in r.buys) b.quantity], [10, 10, 10]);
    r = simulate(holding: empty, buyLo: 100, qtyMode: 'BETRAG', qty: 1000, buyFee: fee, sellFee: sell, sellPrices: const []);
    expect(r.after.cost, closeTo(1000, 1e-9));
    r = simulate(holding: empty, buyLo: 100, qtyMode: 'BETRAG', qty: 1000, buyFee: fee, sellFee: sell, sellPrices: const [], wholeShares: true);
    expect(r.buys.single.quantity, 9);
  });

  test('Gebühr aus letztem Kauf, Durchschnitt oder eigenem Wert', () {
    const h = HoldingCost(10, 1000, 2, 12, 4);
    expect(buyFeeFor('AVG', h, const FeeRule(1, 0)).fixed, 6);
    expect(buyFeeFor('LAST', h, const FeeRule(1, 0)).fixed, 4);
    expect(buyFeeFor('OWN', h, const FeeRule(1, 0.01)).pct, 0.01);
    expect(buyFeeFor('AVG', const HoldingCost(0, 0, 0, 0, null), const FeeRule(1, 0)).fixed, 0);
  });

  test('Zukunft: Handelstage und Ende bis zur letzten Marke', () {
    final d = futureTradingDays(DateTime.utc(2026, 12, 18), DateTime.utc(2026, 12, 28));
    expect(d.length, 6);
    expect(d.first, DateTime.utc(2026, 12, 21));
    expect(d.last, DateTime.utc(2026, 12, 28));
    final last = DateTime.utc(2026, 12, 15);
    expect(futureEnd(last, 6, const []), DateTime.utc(2027, 6, 15));
    expect(futureEnd(last, 0, const []), last);
    final m = ChartMark(id: 'm', instrumentId: 'x', kind: 'ZONE', d1: DateTime.utc(2027, 2, 1), v1: 150, d2: DateTime.utc(2027, 6, 30), v2: 165);
    expect(futureEnd(last, -1, [m]), DateTime.utc(2027, 7, 7));
  });

  test('Szenario und Chart-Einstellungen als JSON', () {
    final s = SimScenario(id: 's', instrumentId: 'x', name: 'Nachkauf', buyZoneId: 'z1', qty: 20, tranches: 3, feeMode: 'LAST', sellZoneId: 'z2');
    final t = SimScenario.fromJson(s.toJson());
    expect(t.name, 'Nachkauf');
    expect(t.tranches, 3);
    expect(t.sellFee, isNull);
    final p = ChartPrefs.fromJson(ChartPrefs(futureMonths: -1, scaleMin: 80, scaleMax: 200).toJson());
    expect(p.futureMonths, -1);
    expect(p.fixedScale, isTrue);
    expect(snapPrice(112.746), 112.75);
  });
}
