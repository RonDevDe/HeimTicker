// Ab 0.9.0: Investiert, Verkaufs- und Wiederbeschaffungswert (F1/F2), Gebühr (Z2), realisierte Gewinne (Z3).
// Dieselben Fälle wie reference/test_core.py::test_portfolio_worth_invested_sale_replacement.

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/engine.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/reports.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

void main() {
  final coin = Instrument(
      id: 'muenze-1oz', name: 'Goldmünze 1 oz', kind: 'EDELMETALL', metal: 'GOLD', fineGrams: 31.1035, valuation: 'METALL');
  final etf = Instrument(id: 'etf', name: 'ETF', kind: 'ETF');
  final spot = {
    'GOLD': [PricePoint(d(2021, 3, 1), 50.0), PricePoint(d(2025, 6, 15), 89.0), PricePoint(d(2026, 11, 13), 100.0)]
  };
  final manual = [
    ManualPrice(id: 'm1', date: d(2025, 6, 15), instrumentId: coin.id, kind: 'ANKAUF', price: 2700.0, source: 'Händler'),
    ManualPrice(id: 'm2', date: d(2025, 6, 15), instrumentId: coin.id, kind: 'VERKAUF', price: 2850.0, source: 'Händler'),
  ];
  final txs = [
    Txn(id: 'a', date: d(2024, 1, 10), type: 'KAUF', instrumentId: 'etf', quantity: 10, price: 100, fees: 5),
    Txn(id: 'b', date: d(2024, 6, 10), type: 'KAUF', instrumentId: 'etf', quantity: 10, price: 120, fees: 5),
    Txn(id: 'c', date: d(2025, 3, 1), type: 'VERKAUF', instrumentId: 'etf', quantity: 5, price: 150, fees: 2),
    Txn(id: 'e', date: d(2026, 1, 5), type: 'KAUF', instrumentId: coin.id, quantity: 2, price: 1650),
  ];
  final series = {
    'etf': [PricePoint(d(2026, 11, 1), 130.0)]
  };
  final instruments = {'etf': etf, coin.id: coin};

  PortfolioWorth worth(Settings s) => portfolioWorth(
      instruments: instruments,
      txsSorted: txs,
      manual: manual,
      series: series,
      spotSeries: spot,
      settings: s,
      t: d(2026, 11, 13));

  test('Investiert nach Durchschnittskosten, Verkaufs- und Wiederbeschaffungswert', () {
    final w = worth(Settings());
    final e = w.positions.firstWhere((p) => p.inst.id == 'etf');
    expect(e.qty, 15);
    expect(e.invested, closeTo(15 * 110.5, 1e-9));
    expect(e.sale, closeTo(1950, 1e-9));
    expect(e.replacement, closeTo(1950, 1e-9));
    expect(e.realized, closeTo(5 * 150 - 2 - 5 * 110.5, 1e-9));
    final c = w.positions.firstWhere((p) => p.inst.id == coin.id);
    expect(c.invested, closeTo(3300, 1e-9));
    expect(c.replacement, greaterThan(c.sale));
    expect(c.sale, greaterThan(0));
    expect(c.grams, closeTo(2 * 31.1035, 1e-9));
    expect(w.invested, closeTo(15 * 110.5 + 3300, 1e-9));
    expect(w.saleGain, closeTo(w.sale - w.invested, 1e-9));
  });

  test('Z2: Verkaufsgebühr nur auf Börsenwerte', () {
    final base = worth(Settings()).positions.firstWhere((p) => p.inst.id == coin.id).sale;
    final w = worth(Settings(saleFeeFixed: 10, saleFeePct: 0.01));
    final e = w.positions.firstWhere((p) => p.inst.id == 'etf');
    expect(e.fee, closeTo(10 + 19.5, 1e-9));
    expect(e.sale, closeTo(1950 - 29.5, 1e-9));
    expect(w.positions.firstWhere((p) => p.inst.id == coin.id).sale, closeTo(base, 1e-9));
    expect(saleFee(5, Settings(saleFeeFixed: 10)), 5);
  });

  test('Z3: realisierte Gewinne je Jahr, Aufteilung', () {
    expect(realizedByYear(instruments, txs, d(2026, 12, 31)), {2025: closeTo(5 * 150 - 2 - 5 * 110.5, 1e-9)});
    final sh = worth(Settings()).shares((i) => i.kind);
    expect(sh.fold(0.0, (a, b) => a + b.$2), closeTo(1, 1e-9));
  });

  test('Einstellungen 0.9.0 lesen und schreiben', () {
    final s = Settings(saleFeeFixed: 4.9, saleFeePct: 0.0025, holdingsTop: ['ALLOCATION'], historyInvested: true);
    final r = Settings.fromJson(s.toJson());
    expect(r.saleFeeFixed, 4.9);
    expect(r.saleFeePct, 0.0025);
    expect(r.holdingsTop, ['ALLOCATION']);
    expect(r.historyInvested, true);
    expect(Settings.fromJson({}).holdingsTop, ['SUMMARY', 'HISTORY']);
    expect(Settings.fromJson({'holdingsTop': ['X', 'HISTORY']}).holdingsTop, ['HISTORY']);
  });

  test('Messpunkt mit Investiert, realisiertem Gewinn und Wiederbeschaffung', () {
    final h = valueAt(d(2026, 11, 13), instruments, txs, manual, series, spot, Settings(saleFeeFixed: 10), const [], true);
    expect(h.heldCost, closeTo(15 * 110.5 + 3300, 1e-9));
    expect(h.realized, closeTo(5 * 150 - 2 - 5 * 110.5, 1e-9));
    expect(h.replacement!, greaterThan(h.value));
    expect(h.positions.firstWhere((p) => p.instrumentId == 'etf').value, closeTo(1940, 1e-9));
    expect(HistoryPoint.fromJson(h.toJson()).realized, closeTo(h.realized, 1e-9));
  });
}
