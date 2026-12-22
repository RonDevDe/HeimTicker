// Geschäftszahlen-Auswertungen (ab 0.13.0) – gleiche Fälle wie reference/test_statements.py.
// Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/company.dart';
import 'package:tvlight/core/statements.dart';
import 'package:tvlight/core/wiki_content.dart';

const base = {'revenue': 100.0, 'cogs': 42.0, 'rnd': 14.0, 'sga': 22.0, 'opIncome': 20.0, 'tax': 4.0, 'netIncome': 15.0};

/// Jeder Knoten: Zufluss = Abfluss bzw. = eigener Wert.
Map<String, double> balanced(IncomeFlow f) {
  final inflow = <String, double>{}, outflow = <String, double>{};
  for (final l in f.links) {
    outflow[l.from] = (outflow[l.from] ?? 0) + l.value;
    inflow[l.to] = (inflow[l.to] ?? 0) + l.value;
  }
  for (final n in f.nodes) {
    final i = inflow[n.id] ?? 0, o = outflow[n.id] ?? 0;
    if (i > 0) expect(i, closeTo(n.value, 1e-9), reason: n.id);
    if (o > 0) expect(o, closeTo(n.value, 1e-9), reason: n.id);
  }
  return {for (final n in f.nodes) n.id: n.value};
}

Period y(int fy, Map<String, double> v) => Period(fy, 0, DateTime.utc(fy, 12, 31), Map.of(v));

void main() {
  test('Fluss: Beispiel aus dem Mockup', () {
    final f = incomeFlow(base)!;
    expect(f.mode, 'FUNKTION');
    final v = balanced(f);
    expect(v['gp'], 58);
    expect(v['oth'], closeTo(2, 1e-9));
    expect(v['fin'], closeTo(1, 1e-9));
    expect(f.node('oth')!.residual, isTrue);
    expect(f.columns, 4);
  });

  test('Fluss: Betriebsverlust, sonstige Erträge, Nettoverlust', () {
    var f = incomeFlow({...base, 'opIncome': -5, 'netIncome': -8, 'tax': 1})!;
    var v = balanced(f);
    expect(v['op'], 5);
    expect(f.node('op')!.kind, FlowKind.loss);
    f = incomeFlow({...base, 'rnd': 10, 'sga': 20, 'opIncome': 30})!;
    v = balanced(f);
    expect(v['othInc'], closeTo(2, 1e-9));
    f = incomeFlow({...base, 'netIncome': -3, 'tax': 2})!;
    v = balanced(f);
    expect(v['fin'], closeTo(21, 1e-9));
    expect(f.node('ni')!.kind, FlowKind.loss);
    expect(f.node('ni')!.col, 2);
  });

  test('Fluss: Gesamtkostenverfahren, einfach, nur Bruttoergebnis', () {
    var f = incomeFlow({'revenue': 100, 'material': 40, 'personnel': 30, 'da': 5, 'opIncome': 12, 'netIncome': 8, 'tax': 3})!;
    expect(f.mode, 'ART');
    expect(balanced(f)['oth'], closeTo(13, 1e-9));
    f = incomeFlow({'revenue': 50, 'opIncome': 10, 'netIncome': 7})!;
    expect(f.mode, 'EINFACH');
    balanced(f);
    balanced(incomeFlow({'revenue': 50, 'netIncome': -4})!);
    expect(incomeFlow({'revenue': 0, 'netIncome': 1}), isNull);
    f = incomeFlow({'revenue': 100, 'grossProfit': 60, 'opIncome': 10, 'netIncome': 6})!;
    final v = balanced(f);
    expect(v['cogs'], 40);
    expect(v['oth'], closeTo(50, 1e-9));
  });

  test('Wasserfälle', () {
    final w = incomeWaterfall(incomeFlow(base)!);
    expect([for (final s in w) s.label],
        ['Umsatz', 'Herstellkosten', 'Bruttoergebnis', 'Forschung & Entwicklung', 'Vertrieb & Verwaltung', 'Sonstige betriebl. Kosten', 'EBIT', 'Finanzergebnis & Übriges', 'Ertragsteuern', 'Nettoergebnis']);
    // Treppe geht auf: Summe der Schritte zwischen zwei Summen = Differenz
    expect(100 - 42, w[2].value);
    expect(w.last.value, 15);
    final c = cashWaterfall({'ocf': 24, 'capex': 7, 'divPaid': 5, 'buyback': 8, 'debtRepay': 2});
    expect([for (final s in c) s.value], [24, -7, 17, -5, -8, -2, 2]);
    expect(cashConversion({'ocf': 24, 'capex': 7, 'netIncome': 15}), closeTo(17 / 15, 1e-12));
    expect(cashConversion({'ocf': 24, 'netIncome': -1}), isNull);
  });

  test('Margen, Quoten, Wachstum', () {
    expect(grossMargin(base), closeTo(0.58, 1e-12));
    expect(opMargin(base), closeTo(0.2, 1e-12));
    expect(costRatios({'revenue': 100, 'sm': 10, 'ga': 5})['sga'], closeTo(0.15, 1e-12));
    final ps = [y(2023, {'revenue': 80}), y(2024, {'revenue': 100}), y(2025, {'revenue': 90})];
    final g = growthSeries(ps, 'revenue');
    expect(g[0], isNull);
    expect(g[1], closeTo(0.25, 1e-12));
    expect(g[2], closeTo(-0.1, 1e-12));
  });

  test('Rendite und Aktionär', () {
    final ys = [y(2024, {'netIncome': 10, 'equity': 40, 'assets': 100, 'shares': 50}), y(2025, {'netIncome': 12, 'equity': 60, 'assets': 140, 'shares': 49})];
    expect(roeSeries(ys)[1], closeTo(12 / 50, 1e-12));
    expect(roaSeries(ys)[1], closeTo(12 / 120, 1e-12));
    expect(shareChangeSeries(ys)[1], closeTo(-0.02, 1e-12));
    expect(payoutRatio({'netIncome': 12, 'divPaid': 4}), closeTo(1 / 3, 1e-12));
    expect(payoutRatio({'netIncome': 12, 'dps': 0.1, 'shares': 40}), closeTo(4 / 12, 1e-12));
  });

  test('Bilanzstruktur und Nettoverschuldung', () {
    final b = balanceSplit({'assets': 100, 'curAssets': 45, 'ppe': 30, 'goodwill': 25, 'equity': 48, 'liabilities': 52, 'curLiab': 20, 'debt': 10, 'cash': 4},
        flow: {'opIncome': 15, 'da': 5})!;
    expect([for (final a in b.aktiva) a.$2], [45, 30, 25]);
    expect([for (final a in b.passiva) a.$2], [48, 32, 20]);
    expect(b.netDebt, 6);
    expect(b.netDebtToEbitda, closeTo(0.3, 1e-12));
    expect(b.currentRatio, closeTo(2.25, 1e-12));
  });

  test('Piotroski und Altman', () {
    final prev = y(2024, {'assets': 100, 'netIncome': 5, 'ocf': 6, 'debt': 30, 'curAssets': 40, 'curLiab': 30, 'shares': 50, 'revenue': 90, 'cogs': 50});
    final cur = y(2025, {'assets': 110, 'netIncome': 8, 'ocf': 10, 'debt': 25, 'curAssets': 50, 'curLiab': 30, 'shares': 49, 'revenue': 110, 'cogs': 55});
    final p = piotroski(cur, prev);
    expect(p.checked, 9);
    expect(p.score, 9);
    expect(p.verdict, 'stark');
    final z = altmanZ({'assets': 100, 'curAssets': 40, 'curLiab': 20, 'retained': 30, 'opIncome': 15, 'revenue': 120, 'liabilities': 50}, 200)!;
    expect(z.z, closeTo(1.2 * .2 + 1.4 * .3 + 3.3 * .15 + 0.6 * 4 + 1.2, 1e-12));
    expect(z.zone, startsWith('sicher'));
    expect(altmanZ({'assets': 100}, 200), isNull);
  });

  test('Reihenfolge der Abschnitte', () {
    expect(normalizeSectionOrder(['CASH', 'X', 'CASH']), ['CASH', 'WACHSTUM', 'GEWINN', 'AKTIE', 'BILANZ', 'BEWERTUNG']);
  });

  test('Wiki-Hilfe für die neuen Auswertungen', () {
    final ids = {for (final a in builtInWiki) a.id};
    for (final (label, id) in [
      ('Gewinn- und Verlustrechnung', 'guv-fluss'),
      ('Margen', 'margen'),
      ('Kostenquoten in % vom Umsatz', 'margen'),
      ('Free Cashflow', 'cashflow'),
      ('Eigenkapitalrendite', 'roe'),
      ('Ausschüttungsquote', 'ausschuettung'),
      ('Bilanzstruktur', 'bilanzstruktur'),
      ('Piotroski F-Score', 'piotroski'),
    ]) {
      expect(wikiIdFor(label), id, reason: label);
      expect(ids.contains(id), isTrue);
    }
    expect(wikiIdFor('Rendite (Modified Dietz)'), 'dietz');
  });
}
