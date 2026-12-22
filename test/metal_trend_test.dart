// Ab 0.9.1 (B105): Entwicklung anderer Größen übertragen – gleicher Fall wie reference/test_core.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/engine.dart';
import 'package:tvlight/core/models.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

void main() {
  final sp = [PricePoint(d(2026, 1, 1), 1.0)];
  final inst = Instrument(
      id: 's', name: 'Silber', kind: 'EDELMETALL', metal: 'SILBER', fineGrams: 1000, valuation: 'METALL');
  final tx = [
    Txn(id: 't1', date: d(2026, 11, 15), type: 'KAUF', instrumentId: 's', quantity: 1, price: 1100, fineGrams: 1000),
    Txn(id: 't2', date: d(2026, 11, 1), type: 'KAUF', instrumentId: 's', quantity: 10, price: 40, fineGrams: 31.1035),
  ];
  final q = [
    DealerQuote(id: 'q1', date: d(2026, 11, 10), metal: 'SILBER', article: '1 oz', fineGrams: 31.1035,
        buy: 31.1035 * 1.0, sell: 31.1035 * 1.25),
    DealerQuote(id: 'q2', date: d(2026, 12, 5), metal: 'SILBER', article: '1 oz', fineGrams: 31.1035,
        buy: 31.1035 * 0.9, sell: 31.1035 * 1.20),
  ];

  test('Eigene Kurve bleibt rein, Entwicklung der 1-oz-Größe wird übertragen', () {
    final c = metalCurve(inst, tx, const [], q, sp, Settings(), grams: 1000);
    expect(c.anchors.map((a) => a.date), [d(2026, 11, 15)]);
    final x0 = c.at(d(2026, 11, 15));
    expect(x0.method, 'STICHTAG');
    expect(x0.sell, closeTo(1.1, 1e-9));
    final x = c.at(d(2026, 12, 8));
    expect(x.method, 'UEBERTRAGEN');
    const s15 = 1.25 + (1.20 - 1.25) * 5 / 25;
    expect(x.sell, closeTo(1.1 * 1.20 / s15, 1e-9));
    expect(c.trendUntil, d(2026, 12, 5));
  });

  test('Ohne neuere Werte anderer Größen bleibt es fortgeschrieben', () {
    final c = metalCurve(inst, tx, const [], q.sublist(0, 1), sp, Settings(), grams: 1000);
    expect(c.at(d(2026, 12, 8)).method, 'FORTGESCHRIEBEN');
  });
}
