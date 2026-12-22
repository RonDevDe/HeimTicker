// Käufe und Verkäufe im Chart (ab 0.7.3) – dieselben Fälle wie reference/test_core.py. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/reports.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

void main() {
  test('Alle Käufe und Verkäufe, Verkauf mit Gewinn bzw. Verlust nach Ø-Kosten', () {
    final gold = Instrument(
        id: 'gold', name: 'Gold', kind: 'EDELMETALL', metal: 'GOLD', fineGrams: 10, valuation: 'METALL');
    final txs = [
      Txn(id: '1', date: d(2019, 3, 1), type: 'KAUF', instrumentId: 'gold', quantity: 1, price: 400, fineGrams: 10),
      Txn(id: '2', date: d(2025, 2, 1), type: 'KAUF', instrumentId: 'gold', quantity: 1, price: 450, fineGrams: 5),
      Txn(id: '3', date: d(2026, 1, 15), type: 'KAUF', instrumentId: 'gold', quantity: 1, price: 520, fineGrams: 5),
      Txn(id: '4', date: d(2026, 6, 1), type: 'VERKAUF', instrumentId: 'gold', quantity: 1, price: 600, fees: 5),
      Txn(id: '5', date: d(2026, 7, 1), type: 'VERKAUF', instrumentId: 'gold', quantity: 1, price: 300),
      Txn(id: '6', date: d(2026, 7, 2), type: 'DIVIDENDE', instrumentId: 'gold', quantity: 1, price: 0),
      Txn(id: '7', date: d(2024, 1, 1), type: 'KAUF', instrumentId: 'andere', quantity: 1, price: 1),
    ]..sort((a, b) => a.date.compareTo(b.date));
    final m = tradeMarks(gold, txs);
    expect(m.map((x) => x.buy).toList(), [true, true, true, false, false]);
    expect(m.map((x) => x.gain).toList(), [null, null, null, true, false]);
    expect(m.map((x) => x.grams).toList(), [10, 5, 5, 10, 10]);
  });
}
