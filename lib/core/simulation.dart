// Bestand und Simulation Nachkauf/Verkauf je Firma (ab 0.12.0, B133/B134, U177–U179).
// Reine Rechenfunktionen ohne Flutter – Gegenstück in reference/simulation_core.py.

import 'dart:math';

import 'models.dart';

/// Bestand einer Position nach der Durchschnittsmethode: Verkäufe mindern Stück und Kosten anteilig.
class HoldingCost {
  final double quantity;
  final double cost; // Kosten des Restbestands inkl. Kaufgebühren
  final int buys;
  final double buyFeesTotal;
  final double? lastBuyFee;
  const HoldingCost(this.quantity, this.cost, this.buys, this.buyFeesTotal, this.lastBuyFee);

  double? get avgPrice => quantity > 1e-12 ? cost / quantity : null;
  double get avgBuyFee => buys == 0 ? 0 : buyFeesTotal / buys;
}

HoldingCost holdingCost(String instrumentId, List<Txn> txsSorted, [DateTime? until]) {
  var q = 0.0, c = 0.0, fees = 0.0;
  var buys = 0;
  double? last;
  for (final x in txsSorted) {
    if (x.instrumentId != instrumentId) continue;
    if (until != null && x.date.isAfter(until)) continue;
    switch (x.type) {
      case 'KAUF':
        q += x.quantity;
        c += x.quantity * x.price + x.fees;
        buys++;
        fees += x.fees;
        last = x.fees;
      case 'VERKAUF':
        if (q > 1e-12) c *= 1 - min(x.quantity, q) / q;
        q = max(0.0, q - x.quantity);
        if (q < 1e-9) {
          q = 0;
          c = 0;
        }
    }
  }
  return HoldingCost(q, c, buys, fees, last);
}

/// Gebühr fest + Anteil (z. B. 4,90 € + 0,25 %).
class FeeRule {
  final double fixed;
  final double pct; // Anteil, 0,0025 = 0,25 %
  const FeeRule(this.fixed, this.pct);
  double of(double gross) => gross <= 0 ? 0 : fixed + gross * pct;
  Map<String, dynamic> toJson() => {'fixed': fixed, 'pct': pct};
  static FeeRule fromJson(Map<String, dynamic>? j) =>
      j == null ? const FeeRule(0, 0) : FeeRule((j['fixed'] as num? ?? 0).toDouble(), (j['pct'] as num? ?? 0).toDouble());
}

/// Gespeichertes Szenario je Firma (U178).
class SimScenario {
  String id;
  String instrumentId;
  String name;
  String buyZoneId; // ChartMark (ZONE) oder '' = ohne Nachkauf
  String priceMode; // LOW, MID, HIGH, OWN
  double ownPrice;
  String qtyMode; // STUECK, BETRAG
  double qty; // Stück oder Betrag in €
  bool wholeShares; // nur im Betragsmodus
  int tranches;
  String feeMode; // AVG, LAST, OWN (U177)
  FeeRule ownBuyFee;
  String sellZoneId;
  double? ownSellPrice; // falls keine Verkaufszone
  FeeRule? sellFee; // null = aus Einstellungen
  SimScenario({
    required this.id,
    required this.instrumentId,
    this.name = 'Szenario',
    this.buyZoneId = '',
    this.priceMode = 'MID',
    this.ownPrice = 0,
    this.qtyMode = 'STUECK',
    this.qty = 0,
    this.wholeShares = true,
    this.tranches = 1,
    this.feeMode = 'AVG',
    this.ownBuyFee = const FeeRule(0, 0),
    this.sellZoneId = '',
    this.ownSellPrice,
    this.sellFee,
  });

  SimScenario copy() => SimScenario.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'id': id,
        'instrumentId': instrumentId,
        'name': name,
        'buyZoneId': buyZoneId,
        'priceMode': priceMode,
        'ownPrice': ownPrice,
        'qtyMode': qtyMode,
        'qty': qty,
        'wholeShares': wholeShares,
        'tranches': tranches,
        'feeMode': feeMode,
        'ownBuyFee': ownBuyFee.toJson(),
        'sellZoneId': sellZoneId,
        if (ownSellPrice != null) 'ownSellPrice': ownSellPrice,
        if (sellFee != null) 'sellFee': sellFee!.toJson(),
      };

  static SimScenario fromJson(Map<String, dynamic> j) => SimScenario(
        id: j['id'] as String,
        instrumentId: j['instrumentId'] as String? ?? '',
        name: j['name'] as String? ?? 'Szenario',
        buyZoneId: j['buyZoneId'] as String? ?? '',
        priceMode: j['priceMode'] as String? ?? 'MID',
        ownPrice: (j['ownPrice'] as num? ?? 0).toDouble(),
        qtyMode: j['qtyMode'] as String? ?? 'STUECK',
        qty: (j['qty'] as num? ?? 0).toDouble(),
        wholeShares: j['wholeShares'] as bool? ?? true,
        tranches: ((j['tranches'] as num? ?? 1).toInt()).clamp(1, 20),
        feeMode: j['feeMode'] as String? ?? 'AVG',
        ownBuyFee: FeeRule.fromJson(j['ownBuyFee'] as Map<String, dynamic>?),
        sellZoneId: j['sellZoneId'] as String? ?? '',
        ownSellPrice: (j['ownSellPrice'] as num?)?.toDouble(),
        sellFee: j['sellFee'] == null ? null : FeeRule.fromJson(j['sellFee'] as Map<String, dynamic>),
      );
}

/// Kaufpreise der Teilkäufe: bei 1 Kauf der gewählte Preis, sonst gleichmäßig von Unter- bis Oberkante.
List<double> tranchePrices(double lo, double hi, String mode, double own, int tranches) {
  final a = min(lo, hi), b = max(lo, hi);
  if (tranches <= 1) {
    return [
      switch (mode) {
        'LOW' => a,
        'HIGH' => b,
        'OWN' => own,
        _ => (a + b) / 2,
      }
    ];
  }
  return [for (var k = 0; k < tranches; k++) a + (b - a) * k / (tranches - 1)];
}

/// Ein Stand (ohne oder mit Nachkauf).
class SimState {
  final double quantity;
  final double cost; // inkl. Kaufgebühren
  const SimState(this.quantity, this.cost);
  double? get avgPrice => quantity > 1e-12 ? cost / quantity : null;

  /// Kurs, ab dem ein kompletter Verkauf nach Verkaufsgebühr ohne Verlust ist (U179).
  double? breakEven(FeeRule sell) {
    if (quantity <= 1e-12 || sell.pct >= 1) return null;
    return (cost + sell.fixed) / ((1 - sell.pct) * quantity);
  }

  /// Ergebnis bei komplettem Verkauf zum Kurs [price].
  (double gain, double? pct) sellAt(double price, FeeRule sell) {
    final gross = quantity * price;
    final net = gross - min(gross, sell.of(gross)); // wie saleFee im Portfolio
    final g = net - cost;
    return (g, cost > 0 ? g / cost : null);
  }
}

class SimBuy {
  final double price;
  final double quantity;
  final double fee;
  const SimBuy(this.price, this.quantity, this.fee);
  double get cost => price * quantity + fee;
}

class SimResult {
  final SimState before;
  final SimState after;
  final List<SimBuy> buys;
  final FeeRule sellFee;
  final double buyFeeFixed;
  final List<double> sellPrices; // Unterkante, Mitte, Oberkante (oder ein eigener Kurs)
  const SimResult(this.before, this.after, this.buys, this.sellFee, this.buyFeeFixed, this.sellPrices);
  double get buyCost => buys.fold(0.0, (s, b) => s + b.cost);
  double get buyQuantity => buys.fold(0.0, (s, b) => s + b.quantity);
}

/// Simulation: Nachkauf (Teilkäufe) und kompletter Verkauf.
/// [qtyMode] STUECK: [qty] Stück insgesamt; BETRAG: [qty] € insgesamt (inkl. Gebühren) – Stück je Teilkauf werden
/// abgerundet, wenn [wholeShares] gesetzt ist.
SimResult simulate({
  required HoldingCost holding,
  double? buyLo,
  double? buyHi,
  String priceMode = 'MID',
  double ownPrice = 0,
  String qtyMode = 'STUECK',
  double qty = 0,
  int tranches = 1,
  required FeeRule buyFee,
  required FeeRule sellFee,
  required List<double> sellPrices,
  bool wholeShares = false,
}) {
  final before = SimState(holding.quantity, holding.cost);
  final buys = <SimBuy>[];
  if (buyLo != null && qty > 0) {
    final prices = tranchePrices(buyLo, buyHi ?? buyLo, priceMode, ownPrice, max(1, tranches));
    final n = prices.length;
    for (final p in prices) {
      if (p <= 0) continue;
      double q;
      if (qtyMode == 'BETRAG') {
        final budget = qty / n; // je Teilkauf inkl. Gebühr
        q = (budget - buyFee.fixed) / (p * (1 + buyFee.pct));
      } else {
        q = qty / n;
      }
      if (wholeShares) {
        // 0,30 / 0,10 ergibt binär knapp weniger als drei Stück.
        final nearest = q.roundToDouble();
        q = (nearest - q).abs() <= min(1e-8, q.abs() * 1e-15) ? nearest : q.floorToDouble();
      }
      if (q <= 0) continue;
      buys.add(SimBuy(p, q, buyFee.of(p * q)));
    }
  }
  final addQ = buys.fold(0.0, (s, b) => s + b.quantity);
  final addC = buys.fold(0.0, (s, b) => s + b.cost);
  final after = SimState(before.quantity + addQ, before.cost + addC);
  return SimResult(before, after, buys, sellFee, buyFee.fixed, sellPrices);
}

/// Kaufgebühr für die Simulation (U177): Ø je Kauf, letzter Kauf oder eigener Wert. Ø/letzter sind feste Beträge.
FeeRule buyFeeFor(String mode, HoldingCost h, FeeRule own) => switch (mode) {
      'LAST' => FeeRule(h.lastBuyFee ?? 0, 0),
      'OWN' => own,
      _ => FeeRule(h.avgBuyFee, 0),
    };

/// Verkaufspreise einer Zone: Unterkante, Mitte, Oberkante.
List<double> zonePrices(double a, double b) {
  final lo = min(a, b), hi = max(a, b);
  return lo == hi ? [lo] : [lo, (lo + hi) / 2, hi];
}

// ------------------------------------------------------------------ Chart: Zukunft (B130)

/// Handelstage (Mo–Fr) nach [last] bis einschließlich [until].
List<DateTime> futureTradingDays(DateTime last, DateTime until) {
  final out = <DateTime>[];
  var d = DateTime.utc(last.year, last.month, last.day + 1);
  while (!d.isAfter(until) && out.length < 2000) {
    if (d.weekday <= 5) out.add(d);
    d = DateTime.utc(d.year, d.month, d.day + 1);
  }
  return out;
}

/// Ende des Zukunftsbereichs: [months] nach [last]; bei months < 0 ("bis Ende der letzten Marke") das späteste
/// Datum der Marken, mindestens [last].
DateTime futureEnd(DateTime last, int months, Iterable<ChartMarkLike> marks) {
  if (months > 0) return DateTime.utc(last.year, last.month + months, last.day);
  if (months == 0) return last;
  var end = last;
  for (final m in marks) {
    for (final d in [m.start, m.end]) {
      if (d != null && d.isAfter(end)) end = d;
    }
  }
  return end == last ? last : DateTime.utc(end.year, end.month, end.day + 7); // etwas Luft hinter der Marke
}

/// Minimale Sicht auf eine Chartmarke (Start/Ende), damit futureEnd ohne company.dart testbar bleibt.
abstract class ChartMarkLike {
  DateTime get start;
  DateTime? get end;
}

/// Chart-Einstellungen je Firma (B130, B132): Zukunftsbereich und feste Skala.
class ChartPrefs {
  int futureMonths; // 0 = aus, -1 = bis Ende der letzten Marke
  double? scaleMin, scaleMax; // beide gesetzt = feste Skala
  ChartPrefs({this.futureMonths = 0, this.scaleMin, this.scaleMax});
  bool get fixedScale => scaleMin != null && scaleMax != null && scaleMax! > scaleMin!;
  Map<String, dynamic> toJson() => {
        'futureMonths': futureMonths,
        if (scaleMin != null) 'scaleMin': scaleMin,
        if (scaleMax != null) 'scaleMax': scaleMax,
      };
  static ChartPrefs fromJson(Map<String, dynamic> j) => ChartPrefs(
        futureMonths: ((j['futureMonths'] as num? ?? 0).toInt()).clamp(-1, 60),
        scaleMin: (j['scaleMin'] as num?)?.toDouble(),
        scaleMax: (j['scaleMax'] as num?)?.toDouble(),
      );
}

/// Gezogene Werte rasten auf Cent (U180).
double snapPrice(double v) => (v * 100).roundToDouble() / 100;
