// Berichte (ab 0.5.1): Beschaffung, Portfolio-Entwicklung, Bestandsliste, Verkäufe.
// Reiner Rechenkern ohne Flutter; Spiegel in reference/hometicker_core.py (avg_cost_ledger, modified_dietz).
//
// Regeln (wie in den Entwürfen abgestimmt):
// - Ergebnis = Endwert − Anfangswert − Käufe + Verkaufserlöse + Erträge
// - Rendite nach Modified Dietz (Zahlungen zeitanteilig gewichtet), ab 1,5 Jahren zusätzlich p. a.
// - „Wenn heute verkauft“: Börsenwerte zum Schlusskurs in EUR, Edelmetalle zur gewählten Basis (Standard: Händlerankauf)
// - Einstand nach Durchschnittskosten inkl. Gebühren; Steuern bleiben unberücksichtigt

import 'dart:math' as math;

import 'engine.dart';
import 'models.dart';

/// Kurs je Einheit am Tag t (null = unbekannt) und Herkunft des Kurses (Text).
typedef PriceFn = (double?, String) Function(Instrument inst, DateTime t);

class ReportPeriod {
  final String kind; // JAHR, ZEHN, MAX, FREI
  final DateTime from, to;
  final String label;
  const ReportPeriod(this.kind, this.from, this.to, this.label);

  int get days => to.difference(from).inDays;
}

ReportPeriod periodFor(String kind, DateTime today, {int? year, DateTime? from, DateTime? to, DateTime? firstTxn}) {
  switch (kind) {
    case 'JAHR':
      final y = year ?? today.year;
      final end = y == today.year ? today : DateTime.utc(y, 12, 31);
      return ReportPeriod(kind, DateTime.utc(y, 1, 1), end, y == today.year ? 'Jahresbericht $y (bis heute)' : 'Jahresbericht $y');
    case 'ZEHN':
      return ReportPeriod(kind, DateTime.utc(today.year - 10, today.month, today.day), today, '10-Jahres-Bericht');
    case 'FREI':
      final f = from ?? DateTime.utc(today.year, 1, 1), t = to ?? today;
      return ReportPeriod(kind, f, t.isBefore(f) ? f : t, 'Bericht ${deDay(f)} – ${deDay(t.isBefore(f) ? f : t)}');
    default:
      return ReportPeriod('MAX', firstTxn ?? DateTime.utc(today.year, 1, 1), today, 'Gesamtbericht seit Beginn');
  }
}

// ------------------------------------------------------------------ Durchschnittskosten

class SaleResult {
  final DateTime date;
  final Instrument inst;
  final double qty, cost, proceeds; // Einstand (Ø-Kosten) und Erlös nach Gebühren
  final DateTime since; // Beginn der Haltedauer (erster Kauf seit Bestand 0)
  final String source; // Käufer
  final String note;
  const SaleResult(this.date, this.inst, this.qty, this.cost, this.proceeds, this.since, this.source, this.note);
  double get gain => proceeds - cost;
  double? get gainPct => cost > 0 ? gain / cost : null;
  int get heldDays => date.difference(since).inDays;
}

class Holding {
  // Null bedeutet eine noch gehaltene Tranche ohne passenden Benchmarkkurs.
  double? benchmarkUnits = 0;
  double qty = 0, cost = 0, income = 0;
  DateTime? since;
  double get avg => qty.abs() > 1e-12 ? cost / qty : 0;
}

/// Läuft alle Buchungen bis [until] durch: Bestand, Einstand (Ø-Kosten) und Verkäufe je Position.
(Map<String, Holding>, List<SaleResult>) avgCostLedger(
    Map<String, Instrument> instruments, List<Txn> txsSorted, DateTime until,
    {double? Function(DateTime)? benchmarkPrice}) {
  final h = <String, Holding>{};
  final sales = <SaleResult>[];
  for (final x in txsSorted) {
    if (x.date.isAfter(until)) break;
    final inst = instruments[x.instrumentId];
    if (inst == null) continue;
    final p = h.putIfAbsent(x.instrumentId, Holding.new);
    switch (x.type) {
      case 'KAUF':
        if (p.qty.abs() < 1e-12) p.since = x.date;
        p.qty += x.quantity;
        final amount = x.quantity * x.price + x.fees;
        p.cost += amount;
        if (benchmarkPrice != null && amount != 0) {
          final price = benchmarkPrice(x.date);
          p.benchmarkUnits = price == null || p.benchmarkUnits == null ? null : p.benchmarkUnits! + amount / price;
        }
      case 'VERKAUF':
        final avg = p.avg;
        final q = math.min(x.quantity, p.qty > 0 ? p.qty : x.quantity);
        final cost = avg * q;
        sales.add(SaleResult(x.date, inst, x.quantity, cost, x.quantity * x.price - x.fees, p.since ?? x.date, x.source, x.note));
        if (benchmarkPrice != null && p.qty > 0 && p.benchmarkUnits != null) {
          p.benchmarkUnits = p.benchmarkUnits! * (1 - q / p.qty);
        }
        p.qty -= x.quantity;
        p.cost -= cost;
        if (p.qty.abs() < 1e-9) {
          p.qty = 0;
          p.cost = 0;
          p.benchmarkUnits = 0;
        }
      case 'DIVIDENDE':
        p.income += x.quantity * x.price - x.fees;
      case 'GEBUEHR':
        p.income -= x.quantity * x.price + x.fees;
    }
  }
  return (h, sales);
}

// ------------------------------------------------------------------ Portfolio-Werte (ab 0.9.0, F1/F2/Z2/Z3)

/// Werte einer Position am Stichtag.
class PositionWorth {
  final Instrument inst;
  final double qty;
  final double invested; // Einstand der gehaltenen Stücke (Ø-Kosten inkl. Kaufgebühren)
  final double sale; // Verkaufswert: Metall = Händler kauft; Börsenwerte = Kurs − Gebühr (Z2)
  final double replacement; // Wiederbeschaffungswert: Metall = Händler verkauft; Börsenwerte = Kurs
  final double fee; // abgezogene Verkaufsgebühr
  final double realized; // realisierter Gewinn/Verlust aus Verkäufen (Ø-Kosten, nach Gebühren)
  final double income; // Dividenden abzüglich Gebühren
  final String method;
  final double grams; // Feingewicht des Bestands (Edelmetall), sonst 0
  const PositionWorth(this.inst, this.qty, this.invested, this.sale, this.replacement, this.fee, this.realized,
      this.income, this.method, {this.grams = 0});
  bool get held => qty > 1e-12;
  double get saleGain => sale - invested;
  double? get saleGainPct => invested > 0 ? saleGain / invested : null;
  double get replacementGain => replacement - invested;
  double? get replacementGainPct => invested > 0 ? replacementGain / invested : null;
  double? get unit => held ? sale / qty : null;
}

class PortfolioWorth {
  final DateTime date;
  final List<PositionWorth> positions; // gehaltene und ganz verkaufte (realisiert ≠ 0)
  const PortfolioWorth(this.date, this.positions);
  Iterable<PositionWorth> get held => positions.where((p) => p.held);
  double _sum(double Function(PositionWorth) f) => positions.fold(0.0, (a, p) => a + f(p));
  double get invested => _sum((p) => p.invested);
  double get sale => _sum((p) => p.sale);
  double get replacement => _sum((p) => p.replacement);
  double get realized => _sum((p) => p.realized);
  double get income => _sum((p) => p.income);
  double get fees => _sum((p) => p.fee);
  double get saleGain => sale - invested;
  double? get saleGainPct => invested > 0 ? saleGain / invested : null;
  double get replacementGain => replacement - invested;
  double? get replacementGainPct => invested > 0 ? replacementGain / invested : null;

  /// Anteile nach Gruppe (F8 „Aufteilung“), auf Basis Verkaufswert, absteigend.
  List<(String, double)> shares(String Function(Instrument) group) {
    final m = <String, double>{};
    for (final p in held) {
      m[group(p.inst)] = (m[group(p.inst)] ?? 0) + p.sale;
    }
    final total = m.values.fold(0.0, (a, b) => a + b);
    final out = [for (final e in m.entries) (e.key, total > 0 ? e.value / total : 0.0)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }
}

/// F1/F2: Investiert, Verkaufs- und Wiederbeschaffungswert je Position und gesamt.
PortfolioWorth portfolioWorth({
  required Map<String, Instrument> instruments,
  required List<Txn> txsSorted,
  required List<ManualPrice> manual,
  required Map<String, List<PricePoint>> series,
  required Map<String, List<PricePoint>> spotSeries,
  required Settings settings,
  required DateTime t,
  List<DealerQuote> quotes = const [],
  bool Function(Instrument)? include,
}) {
  final txs = [
    for (final x in txsSorted)
      if (instruments[x.instrumentId] != null && (include == null || include(instruments[x.instrumentId]!))) x
  ];
  final (hold, sales) = avgCostLedger(instruments, txs, t);
  final realized = <String, double>{};
  for (final x in sales) {
    realized[x.inst.id] = (realized[x.inst.id] ?? 0) + x.gain;
  }
  final ids = {...hold.keys, ...realized.keys}.toList()..sort();
  final out = <PositionWorth>[];
  for (final id in ids) {
    final inst = instruments[id]!;
    final h = hold[id] ?? Holding();
    final q = h.qty;
    var sale = 0.0, repl = 0.0, fee = 0.0, grams = 0.0;
    var method = '';
    if (q > 1e-12) {
      final spot = spotSeries[inst.metal];
      if (inst.valuation == 'METALL' && spot != null && spot.isNotEmpty) {
        final lv = metalLotValues(inst, t, txs, manual, quotes, spot, settings);
        for (final l in lv) {
          sale += l.value;
          repl += l.replacement;
          grams += l.lot.qty * l.lot.grams;
        }
        method = lv.isEmpty ? 'FEHLT' : lv.first.method;
      } else {
        final r = priceAt(inst, t, txs, manual, series[id] ?? const [], spotSeries, settings, quotes);
        method = r.method;
        final gross = r.price == null ? 0.0 : q * r.price!;
        fee = saleFee(gross, settings);
        sale = gross - fee;
        repl = gross;
      }
    } else if ((realized[id] ?? 0).abs() < 1e-9 && h.income.abs() < 1e-9) {
      continue;
    }
    out.add(PositionWorth(inst, q > 1e-12 ? q : 0, q > 1e-12 ? h.cost : 0, sale, repl, fee, realized[id] ?? 0,
        h.income, method,
        grams: grams));
  }
  return PortfolioWorth(t, out);
}

/// Z3: realisierte Gewinne je Jahr (Ø-Kosten, nach Gebühren).
Map<int, double> realizedByYear(Map<String, Instrument> instruments, List<Txn> txsSorted, DateTime until) {
  final (_, sales) = avgCostLedger(instruments, txsSorted, until);
  final out = <int, double>{};
  for (final x in sales) {
    out[x.date.year] = (out[x.date.year] ?? 0) + x.gain;
  }
  return out;
}

/// Kauf oder Verkauf im Chart (ab 0.7.3): Preis je Stück in EUR, Feingewicht je Stück, bei Verkäufen das Ergebnis.
class TradeMark {
  final DateTime date;
  final bool buy;
  final double price; // je Stück, EUR
  final double grams; // Feingewicht je Stück (Edelmetall), sonst 0
  final bool? gain; // Verkauf: true = mit Gewinn (oder ±0), false = mit Verlust; Kauf: null
  const TradeMark(this.date, this.buy, this.price, this.grams, {this.gain});
}

/// Alle Käufe und Verkäufe einer Position mit Preis > 0, aufsteigend. Ergebnis eines Verkaufs nach
/// Durchschnittskosten inkl. Gebühren – dieselbe Rechnung wie im Verkaufsbericht.
List<TradeMark> tradeMarks(Instrument inst, List<Txn> txsSorted) {
  final own = [for (final t in txsSorted) if (t.instrumentId == inst.id) t];
  final (_, sales) = avgCostLedger({inst.id: inst}, own, DateTime.utc(9999));
  final out = <TradeMark>[];
  var k = 0;
  for (final t in own) {
    if (t.type != 'KAUF' && t.type != 'VERKAUF') continue;
    final sale = t.type == 'VERKAUF' && k < sales.length ? sales[k++] : null;
    if (t.price <= 0) continue;
    out.add(TradeMark(t.date, t.type == 'KAUF', t.price, t.fineGrams > 0 ? t.fineGrams : inst.fineGrams,
        gain: sale == null ? null : sale.gain >= 0));
  }
  return out;
}

/// Modified Dietz: Ergebnis / (Anfangswert + Σ Zahlung × Restanteil des Zeitraums).
/// [flows]: (Datum, Betrag) – Zuflüsse ins Portfolio positiv (Käufe), Abflüsse negativ (Erlöse, Erträge).
double? modifiedDietz(double startValue, double endValue, List<(DateTime, double)> flows, DateTime from, DateTime to) {
  final t = to.difference(from).inDays;
  if (t <= 0) return null;
  var net = 0.0, weighted = 0.0;
  for (final (d, a) in flows) {
    net += a;
    final w = to.difference(d.isBefore(from) ? from : d).inDays / t;
    weighted += a * w;
  }
  final denom = startValue + weighted;
  if (denom.abs() < 1e-9) return null;
  return (endValue - startValue - net) / denom;
}

double? annualize(double? r, int days) {
  if (r == null || days <= 0 || r <= -1) return null;
  return math.pow(1 + r, 365.25 / days).toDouble() - 1;
}

// ------------------------------------------------------------------ Portfolio-Entwicklung

class CategoryLine {
  final String name;
  double start = 0, buys = 0, out = 0, end = 0;
  CategoryLine(this.name);
  double get result => end - start - buys + out;
}

class OpenLine {
  final Instrument inst;
  final String category;
  final DateTime? since;
  final double qty, avg, cost;
  final double? unit;
  final double value;
  final String basis;
  final double grams; // ab 0.7.0: Feingewicht des Bestands (je Kauf eigenes Gewicht), 0 = kein Metall
  const OpenLine(this.inst, this.category, this.since, this.qty, this.avg, this.cost, this.unit, this.value, this.basis,
      {this.grams = 0});
  double get gain => value - cost;
  double? get gainPct => cost > 0 ? gain / cost : null;
}

class BuyLine {
  final Txn txn;
  final Instrument inst;
  final String category;
  final double cost; // inkl. Gebühren
  final double value; // heute bzw. Erlös
  final String status;
  const BuyLine(this.txn, this.inst, this.category, this.cost, this.value, this.status);
  double get gain => value - cost;
  double? get gainPct => cost > 0 ? gain / cost : null;
}

class DevelopmentReport {
  final ReportPeriod period;
  final double start, buys, sells, income, end;
  final double realized, unrealized, incomeAll;
  final double? md, mdAnnual;
  final List<CategoryLine> categories;
  final List<OpenLine> open;
  final List<BuyLine> lots;
  final List<SaleResult> salesInPeriod, salesBefore;
  const DevelopmentReport(this.period, this.start, this.buys, this.sells, this.income, this.end, this.realized,
      this.unrealized, this.incomeAll, this.md, this.mdAnnual, this.categories, this.open, this.lots,
      this.salesInPeriod, this.salesBefore);
  double get out => sells + income;
  double get result => end - start - buys + out;
}

DevelopmentReport developmentReport({
  required Map<String, Instrument> instruments,
  required List<Txn> txsSorted,
  required ReportPeriod period,
  required PriceFn price,
  required String Function(Instrument) category,
  bool Function(Instrument)? include,
}) {
  bool inc(Instrument i) => include == null || include(i);
  final from = period.from, to = period.to;
  final dayBefore = DateTime.utc(from.year, from.month, from.day - 1);
  final txs = [for (final x in txsSorted) if (instruments[x.instrumentId] != null && inc(instruments[x.instrumentId]!)) x];
  final (atStart, _) = avgCostLedger(instruments, [for (final x in txs) if (x.date.isBefore(from)) x], dayBefore);
  final (atEnd, allSales) = avgCostLedger(instruments, txs, to);
  final cats = <String, CategoryLine>{};
  CategoryLine cat(Instrument i) => cats.putIfAbsent(category(i), () => CategoryLine(category(i)));
  var start = 0.0, buys = 0.0, sells = 0.0, income = 0.0, end = 0.0, incomeAll = 0.0;
  final flows = <(DateTime, double)>[];

  for (final e in atStart.entries) {
    if (e.value.qty.abs() < 1e-12) continue;
    final i = instruments[e.key]!;
    final v = e.value.qty * (price(i, dayBefore).$1 ?? 0);
    start += v;
    cat(i).start += v;
  }
  final lastSale = <String, SaleResult>{};
  for (final s in allSales) {
    lastSale[s.inst.id] = s;
  }
  final lots = <BuyLine>[];
  for (final x in txs) {
    if (x.date.isAfter(to)) break;
    final i = instruments[x.instrumentId]!;
    final amount = switch (x.type) {
      'KAUF' => x.quantity * x.price + x.fees,
      'VERKAUF' => x.quantity * x.price - x.fees,
      'DIVIDENDE' => x.quantity * x.price - x.fees,
      _ => -(x.quantity * x.price + x.fees),
    };
    if (x.type == 'DIVIDENDE' || x.type == 'GEBUEHR') incomeAll += amount;
    if (x.date.isBefore(from)) continue;
    switch (x.type) {
      case 'KAUF':
        buys += amount;
        cat(i).buys += amount;
        flows.add((x.date, amount));
      case 'VERKAUF':
        sells += amount;
        cat(i).out += amount;
        flows.add((x.date, -amount));
      default:
        income += amount;
        cat(i).out += amount;
        flows.add((x.date, -amount));
    }
  }
  final open = <OpenLine>[];
  var unrealized = 0.0;
  for (final e in atEnd.entries) {
    final i = instruments[e.key]!;
    final h = e.value;
    if (h.qty.abs() < 1e-12) continue;
    final (p, basis) = price(i, to);
    final v = h.qty * (p ?? 0);
    end += v;
    cat(i).end += v;
    open.add(OpenLine(i, category(i), h.since, h.qty, h.avg, h.cost, p, v, basis,
        grams: i.valuation == 'METALL' ? metalGrams(i, txs, to) : 0));
    unrealized += v - h.cost;
  }
  open.sort((a, b) => b.value.compareTo(a.value));
  for (final x in txs) {
    if (x.type != 'KAUF' || x.date.isBefore(from) || x.date.isAfter(to)) continue;
    final i = instruments[x.instrumentId]!;
    final cost = x.quantity * x.price + x.fees;
    final h = atEnd[i.id];
    if (h != null && h.qty > 1e-12) {
      final (p, _) = price(i, to);
      lots.add(BuyLine(x, i, category(i), cost, x.quantity * (p ?? 0), 'offen'));
    } else {
      final s = lastSale[i.id];
      final value = s == null || s.qty == 0 ? 0.0 : s.proceeds / s.qty * x.quantity;
      lots.add(BuyLine(x, i, category(i), cost, value, s == null ? 'abgegangen' : 'verkauft ${deDay(s.date)}'));
    }
  }
  final inP = [for (final s in allSales) if (!s.date.isBefore(from)) s]..sort((a, b) => b.date.compareTo(a.date));
  final before = [for (final s in allSales) if (s.date.isBefore(from)) s]..sort((a, b) => b.date.compareTo(a.date));
  final realized = inP.fold(0.0, (a, s) => a + s.gain);
  final firstTxn = txs.isEmpty ? from : txs.first.date;
  final mdFrom = firstTxn.isAfter(from) ? firstTxn : from;
  final md = modifiedDietz(start, end, flows, mdFrom, to);
  final days = to.difference(mdFrom).inDays;
  return DevelopmentReport(
    period,
    start,
    buys,
    sells,
    income,
    end,
    realized,
    unrealized,
    incomeAll,
    md,
    days > 548 ? annualize(md, days) : null,
    [for (final c in cats.values) if (c.start.abs() + c.buys.abs() + c.out.abs() + c.end.abs() > 0.005) c]
      ..sort((a, b) => b.end.compareTo(a.end)),
    open,
    lots,
    inP,
    before,
  );
}

// ------------------------------------------------------------------ Beschaffung

class ProcurementReport {
  final ReportPeriod period;
  final List<Txn> buys, disposals;
  final Map<int, (int, double, double)> byYear; // Jahr → (Anzahl, Kaufpreis, Gebühren)
  final Map<String, (int, double)> bySource, byCategory; // → (Anzahl, Kaufpreis inkl. Gebühren)
  const ProcurementReport(this.period, this.buys, this.disposals, this.byYear, this.bySource, this.byCategory);
  double get total => buys.fold(0.0, (a, t) => a + t.quantity * t.price);
  double get fees => buys.fold(0.0, (a, t) => a + t.fees);
}

ProcurementReport procurementReport({
  required Map<String, Instrument> instruments,
  required List<Txn> txsSorted,
  required ReportPeriod period,
  required String Function(Instrument) category,
  bool Function(Instrument)? include,
}) {
  bool ok(Txn t) {
    final i = instruments[t.instrumentId];
    return i != null && (include == null || include(i)) && !t.date.isBefore(period.from) && !t.date.isAfter(period.to);
  }

  final buys = [for (final t in txsSorted) if (t.type == 'KAUF' && ok(t)) t];
  final disp = [for (final t in txsSorted) if (t.type == 'VERKAUF' && ok(t)) t];
  final byYear = <int, (int, double, double)>{};
  final bySource = <String, (int, double)>{};
  final byCat = <String, (int, double)>{};
  for (final t in buys) {
    final y = byYear[t.date.year] ?? (0, 0.0, 0.0);
    byYear[t.date.year] = (y.$1 + 1, y.$2 + t.quantity * t.price, y.$3 + t.fees);
    final src = t.source.trim().isEmpty ? '(ohne Angabe)' : t.source.trim();
    final s = bySource[src] ?? (0, 0.0);
    bySource[src] = (s.$1 + 1, s.$2 + t.quantity * t.price + t.fees);
    final c = category(instruments[t.instrumentId]!);
    final k = byCat[c] ?? (0, 0.0);
    byCat[c] = (k.$1 + 1, k.$2 + t.quantity * t.price + t.fees);
  }
  return ProcurementReport(period, buys, disp, byYear, bySource, byCat);
}
