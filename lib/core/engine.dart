// Rechenkern: Messpunkte, Preisermittlung, Edelmetall-Faktormodell, Portfolioverlauf.
// Spiegel von reference/hometicker_core.py; dieselben Testfälle stehen in test/core_test.dart.

import 'dart:math';

import 'models.dart';

DateTime _monthEnd(int y, int m) => DateTime.utc(y, m + 1, 0);

/// Messpunkte: Periodenenden zwischen [start] und [end], dazu start und end.
List<DateTime> measurementDates(DateTime start, DateTime end, int pointsPerYear) {
  start = day(start);
  end = day(end);
  if (end.isBefore(start)) return [start];
  final out = <DateTime>{start, end};
  if (pointsPerYear >= 365) {
    var d = start;
    while (!d.isAfter(end)) {
      out.add(d);
      d = DateTime.utc(d.year, d.month, d.day + 1);
    }
  } else if (pointsPerYear == 52) {
    var d = DateTime.utc(start.year, start.month, start.day + 7);
    while (d.isBefore(end)) {
      out.add(d);
      d = DateTime.utc(d.year, d.month, d.day + 7);
    }
  } else {
    final step = 12 ~/ pointsPerYear;
    var y = start.year, m = start.month;
    while (true) {
      final me = _monthEnd(y, m);
      if (!me.isBefore(end)) break;
      if (m % step == 0 && me.isAfter(start)) out.add(me);
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
    }
  }
  final list = out.toList()..sort();
  return list;
}

/// Letzter Punkt mit Datum <= t (Reihe sortiert), sonst null.
PricePoint? lastOnOrBefore(List<PricePoint> series, DateTime t) {
  var lo = 0, hi = series.length - 1;
  PricePoint? best;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (!series[mid].date.isAfter(t)) {
      best = series[mid];
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return best;
}

/// Metallpreis (EUR/g) am oder vor t; vor Reihenbeginn der erste Wert.
double? spotAt(List<PricePoint> series, DateTime t) {
  if (series.isEmpty) return null;
  return (lastOnOrBefore(series, t) ?? series.first).value;
}

/// Lineare Interpolation über Tage; außerhalb der nächste Wert.
double? interpolate(List<PricePoint> anchors, DateTime t) {
  if (anchors.isEmpty) return null;
  if (!t.isAfter(anchors.first.date)) return anchors.first.value;
  if (!t.isBefore(anchors.last.date)) return anchors.last.value;
  for (var i = 0; i < anchors.length - 1; i++) {
    final a = anchors[i], b = anchors[i + 1];
    if (!t.isBefore(a.date) && !t.isAfter(b.date)) {
      final span = daysBetween(a.date, b.date);
      if (span == 0) return b.value;
      return a.value + (b.value - a.value) * daysBetween(a.date, t) / span;
    }
  }
  return anchors.last.value;
}

// ---------------------------------------------------------------- Edelmetall (ab 0.6.0)
//
// Grundlage ist der Online-Preis in EUR je Gramm (Börse USD/Feinunze ÷ 31,1034768 ÷ EZB-Kurs).
// Jeder Stichtag liefert Faktoren (Preis ÷ Feingramm) ÷ Online-€/g, getrennt für
// "Händler verkauft" (sell, Wiederbeschaffung) und "Händler kauft" (buy, Portfoliowert).

const weightTolerance = 0.05;

bool sameWeightClass(double a, double b) => a > 0 && b > 0 && (a - b).abs() / b <= weightTolerance;

class MetalAnchor {
  final DateTime date;
  double? sell; // Faktor Händler verkauft
  double? buy; // Faktor Händler kauft
  final Set<String> kinds; // KAUF, VERKAUF, MANUELL, HAENDLER
  String filled = ''; // SELL oder BUY: Seite über das Verhältnis ergänzt
  MetalAnchor(this.date, this.sell, this.buy, this.kinds);
}

class MetalSides {
  final double sell;
  final double buy;
  final String method; // STICHTAG, INTERPOLIERT, FORTGESCHRIEBEN, UEBERTRAGEN (ab 0.9.1), PAUSCHAL, ONLINE
  const MetalSides(this.sell, this.buy, this.method);
  double forBasis(String basis) => switch (basis) {
        'ANKAUF' => buy,
        'VERKAUF' => sell,
        'SPOT' => 1.0,
        _ => (sell + buy) / 2,
      };
}

class MetalCurve {
  final List<MetalAnchor> anchors;
  final double pauschalSell;
  final double pauschalBuy;
  final double ratio; // buy/sell zum Ergänzen fehlender Seiten
  final String ratioSource; // STICHTAGE, METALL, PAUSCHAL
  final bool online;
  /// Ab 0.9.1: Kurven anderer Größen der Position mit Stichtagen nach dem letzten eigenen (B105).
  final List<MetalCurve> trend = [];
  bool fromOtherSizes = false; // ab 0.9.1: Stichtage nur aus anderen Größen (diese Größe ohne eigene Werte)
  MetalCurve(this.anchors, this.pauschalSell, this.pauschalBuy, this.ratio, this.ratioSource, this.online);

  double get spread => 1 - ratio;

  /// Ab 0.9.1: mittlere Veränderung (sell, buy) der anderen Größen seit dem letzten eigenen Stichtag.
  (double, double)? trendRatio(DateTime t) {
    if (trend.isEmpty || anchors.isEmpty) return null;
    final last = anchors.last.date;
    final rs = <double>[], rb = <double>[];
    for (final c in trend) {
      final x0 = c.at(last), x1 = c.at(t);
      if (x0.sell > 0 && x0.buy > 0) {
        rs.add(x1.sell / x0.sell);
        rb.add(x1.buy / x0.buy);
      }
    }
    if (rs.isEmpty) return null;
    return (rs.reduce((a, b) => a + b) / rs.length, rb.reduce((a, b) => a + b) / rb.length);
  }

  /// Ab 0.9.1: jüngster Stichtag der anderen Größen, deren Entwicklung übertragen wird.
  DateTime? get trendUntil {
    DateTime? d;
    for (final c in trend) {
      final x = c.anchors.last.date;
      if (d == null || x.isAfter(d)) d = x;
    }
    return d;
  }

  MetalSides at(DateTime t) {
    if (online) return const MetalSides(1, 1, 'ONLINE');
    final a = anchors;
    if (a.isEmpty || t.isBefore(a.first.date)) return MetalSides(pauschalSell, pauschalBuy, 'PAUSCHAL');
    for (final x in a) {
      if (x.date == t) return MetalSides(x.sell!, x.buy!, 'STICHTAG');
    }
    if (t.isAfter(a.last.date)) {
      final r = trendRatio(t);
      if (r != null) return MetalSides(a.last.sell! * r.$1, a.last.buy! * r.$2, 'UEBERTRAGEN');
      return MetalSides(a.last.sell!, a.last.buy!, 'FORTGESCHRIEBEN');
    }
    for (var i = 0; i < a.length - 1; i++) {
      final x0 = a[i], x1 = a[i + 1];
      if (t.isAfter(x0.date) && t.isBefore(x1.date)) {
        final frac = daysBetween(x0.date, t) / daysBetween(x0.date, x1.date);
        return MetalSides(x0.sell! + (x1.sell! - x0.sell!) * frac, x0.buy! + (x1.buy! - x0.buy!) * frac,
            'INTERPOLIERT');
      }
    }
    return MetalSides(a.last.sell!, a.last.buy!, 'FORTGESCHRIEBEN');
  }
}

class _Raw {
  final DateTime date;
  final bool sell;
  final double f;
  final int rank; // 1 = eigene Werte, 0 = Händlerpreise des Metalls in der Gewichtsklasse
  final String kind;
  const _Raw(this.date, this.sell, this.f, this.rank, this.kind);
}

double? _factorAt(double? price, double grams, DateTime d, double? stored, List<PricePoint> spot) {
  final o = (stored != null && stored > 0) ? stored : spotAt(spot, d);
  if (price == null || price <= 0 || grams <= 0 || o == null || o <= 0) return null;
  return price / grams / o;
}

/// Stichtage einer Edelmetallposition (siehe Entscheidungsprotokoll V00-08).
/// Quellen: Käufe (wenn als Stichtag) = Händler verkauft, Verkäufe = Händler kauft,
/// Stichtagspreise und Händlerpreise der Position, Händlerpreise des Metalls in derselben
/// Gewichtsklasse (±5 %). Am selben Tag gehen eigene Werte vor; Gleichrangiges wird gemittelt.
MetalCurve metalCurve(Instrument inst, List<Txn> txs, List<ManualPrice> manual, List<DealerQuote> quotes,
    List<PricePoint> spot, Settings settings, {double? grams, bool trend = true}) {
  final pSell = settings.pauschalSell[inst.metal] ?? defaultPauschalSell[inst.metal] ?? 1.05;
  final pBuy = settings.pauschalBuy[inst.metal] ?? defaultPauschalBuy[inst.metal] ?? 0.95;
  final online = inst.procurementOrDefault == 'ONLINE';
  // ab 0.7.0: Kurve je Gewichtsklasse (Kauf mit eigenem Gewicht); ohne Angabe die der Position
  final g0 = (grams ?? 0) > 0 ? grams! : inst.fineGrams;
  var raw = <_Raw>[];
  final rawOther = <_Raw>[]; // eigene Werte anderer Größen – nur wenn diese Größe sonst leer ist
  for (final t in txs) {
    if (t.instrumentId != inst.id) continue;
    final g = t.fineGrams > 0 ? t.fineGrams : inst.fineGrams;
    final into = sameWeightClass(g, g0) ? raw : rawOther;
    if (t.type == 'KAUF' && t.asQuote) {
      final f = _factorAt(t.price, g, t.date, null, spot);
      if (f != null) into.add(_Raw(t.date, true, f, 1, 'KAUF'));
    } else if (t.type == 'VERKAUF') {
      final f = _factorAt(t.price, g, t.date, null, spot);
      if (f != null) into.add(_Raw(t.date, false, f, 1, 'VERKAUF'));
    }
  }
  for (final p in manual) {
    if (p.instrumentId != inst.id || (p.kind != 'ANKAUF' && p.kind != 'VERKAUF')) continue;
    final g = p.fineGrams > 0 ? p.fineGrams : inst.fineGrams;
    final f = _factorAt(p.price, g, p.date, p.onlineEurPerGram, spot);
    if (f != null) (sameWeightClass(g, g0) ? raw : rawOther).add(_Raw(p.date, p.kind == 'VERKAUF', f, 1, 'MANUELL'));
  }
  final metPairs = <double>[];
  for (final q in quotes) {
    final own = q.instrumentId == inst.id;
    final pair = (q.buy ?? 0) > 0 && (q.sell ?? 0) > 0;
    if (!own && (q.instrumentId.isNotEmpty || q.metal != inst.metal || !sameWeightClass(q.fineGrams, g0))) {
      if (q.instrumentId.isEmpty && q.metal == inst.metal && pair) metPairs.add(q.buy! / q.sell!);
      continue;
    }
    if (pair) metPairs.add(q.buy! / q.sell!);
    final fs = _factorAt(q.sell, q.fineGrams, q.date, q.onlineEurPerGram, spot);
    if (fs != null) raw.add(_Raw(q.date, true, fs, own ? 1 : 0, 'HAENDLER'));
    final fb = _factorAt(q.buy, q.fineGrams, q.date, q.onlineEurPerGram, spot);
    if (fb != null) raw.add(_Raw(q.date, false, fb, own ? 1 : 0, 'HAENDLER'));
  }
  final ownClass = raw.isNotEmpty;
  if (raw.isEmpty && trend) raw = rawOther;
  final byDay = <DateTime, List<_Raw>>{};
  for (final r in raw) {
    byDay.putIfAbsent(r.date, () => []).add(r);
  }
  final days = byDay.keys.toList()..sort();
  double? side(List<_Raw> items, bool sell) {
    final s = items.where((x) => x.sell == sell).toList();
    if (s.isEmpty) return null;
    final top = s.map((x) => x.rank).reduce(max);
    final v = [for (final x in s) if (x.rank == top) x.f];
    return v.reduce((a, b) => a + b) / v.length;
  }

  final anchors = [
    for (final d in days)
      MetalAnchor(d, side(byDay[d]!, true), side(byDay[d]!, false), {for (final x in byDay[d]!) x.kind}),
  ];
  final pairs = [for (final a in anchors) if (a.buy != null && a.sell != null) a.buy! / a.sell!];
  double ratio;
  String src;
  if (pairs.isNotEmpty) {
    ratio = pairs.reduce((a, b) => a + b) / pairs.length;
    src = 'STICHTAGE';
  } else if (metPairs.isNotEmpty) {
    ratio = metPairs.reduce((a, b) => a + b) / metPairs.length;
    src = 'METALL';
  } else {
    ratio = pBuy / pSell;
    src = 'PAUSCHAL';
  }
  for (final a in anchors) {
    if (a.sell == null) {
      a.sell = a.buy! / ratio;
      a.filled = 'SELL';
    } else if (a.buy == null) {
      a.buy = a.sell! * ratio;
      a.filled = 'BUY';
    }
  }
  final curve = MetalCurve(anchors, pSell, pBuy, ratio, src, online)..fromOtherSizes = !ownClass && anchors.isNotEmpty;
  // ab 0.9.1: nach dem letzten eigenen Stichtag die Entwicklung anderer Größen im Bestand übertragen
  if (trend && ownClass && anchors.isNotEmpty && !online) {
    final last = anchors.last.date;
    final others = <double>[];
    for (final g in metalSizesOf(inst, txs).toList()..sort()) {
      if (sameWeightClass(g, g0) || others.any((o) => sameWeightClass(g, o))) continue;
      others.add(g);
    }
    for (final g in others) {
      final c = metalCurve(inst, txs, manual, quotes, spot, settings, grams: g, trend: false);
      if (c.anchors.isNotEmpty && !c.anchors.first.date.isAfter(last) && c.anchors.last.date.isAfter(last)) {
        curve.trend.add(c);
      }
    }
  }
  return curve;
}

/// Ab 0.9.1: Größen (Feingewicht je Stück) einer Edelmetallposition aus Stammdaten und Buchungen.
Set<double> metalSizesOf(Instrument inst, List<Txn> txs) => {
      if (inst.fineGrams > 0) inst.fineGrams,
      for (final t in txs)
        if (t.instrumentId == inst.id && t.fineGrams > 0) t.fineGrams,
    };

/// Ab 0.7.0: ein Kauf einer Edelmetallposition mit eigenem Gewicht und Restmenge am Stichtag.
class MetalLot {
  final Txn txn;
  final double grams; // Feingewicht je Stück
  double qty; // Restmenge
  MetalLot(this.txn, this.grams, this.qty);
  DateTime get date => txn.date;
  String get article => txn.article;
}

/// Käufe bis t mit Restmenge. Ein Verkauf baut den ältesten Kauf gleichen Gewichts ab,
/// reicht das nicht, die ältesten übrigen.
List<MetalLot> metalLots(Instrument inst, List<Txn> txs, DateTime t) {
  final own = [for (final x in txs) if (x.instrumentId == inst.id && !x.date.isAfter(t)) x]
    ..sort((a, b) => a.date.compareTo(b.date));
  final lots = <MetalLot>[];
  for (final x in own) {
    final g = x.fineGrams > 0 ? x.fineGrams : inst.fineGrams;
    if (x.type == 'KAUF') {
      lots.add(MetalLot(x, g, x.quantity));
    } else if (x.type == 'VERKAUF') {
      var rest = x.quantity;
      for (final pool in [lots.where((l) => sameWeightClass(l.grams, g)).toList(), lots]) {
        for (final l in pool) {
          final take = min(l.qty, rest);
          l.qty -= take;
          rest -= take;
          if (rest <= 1e-12) break;
        }
        if (rest <= 1e-12) break;
      }
    }
  }
  return lots;
}

/// Feingewicht des Bestands am Tag t (Summe der Käufe mit Restmenge).
double metalGrams(Instrument inst, List<Txn> txs, DateTime t) =>
    metalLots(inst, txs, t).fold(0.0, (a, l) => a + l.qty * l.grams);

/// Bewertung je Kauf am Tag t.
class LotValue {
  final MetalLot lot;
  final double buyPerPiece; // Händler kauft je Stück
  final double sellPerPiece; // Händler verkauft (Wiederbeschaffung) je Stück
  final String method;
  const LotValue(this.lot, this.buyPerPiece, this.sellPerPiece, this.method);
  double get value => lot.qty * buyPerPiece;
  double get replacement => lot.qty * sellPerPiece;
  double get cost => lot.qty * lot.txn.price;
}

List<LotValue> metalLotValues(Instrument inst, DateTime t, List<Txn> txs, List<ManualPrice> manual,
    List<DealerQuote> quotes, List<PricePoint> spot, Settings settings) {
  final s = spotAt(spot, t);
  if (s == null) return const [];
  return [
    for (final l in metalLots(inst, txs, t))
      if (l.qty > 1e-12)
        () {
          final c = metalCurve(inst, txs, manual, quotes, spot, settings, grams: l.grams).at(t);
          return LotValue(l, c.buy * s * l.grams, c.sell * s * l.grams, c.method);
        }(),
  ];
}

/// Preise in EUR je Feingramm am Tag t: Online, Händler verkauft, Händler kauft.
class MetalDay {
  final DateTime date;
  final double online;
  final double sell;
  final double buy;
  final String method;
  const MetalDay(this.date, this.online, this.sell, this.buy, this.method);
}

MetalDay? metalDayAt(MetalCurve c, DateTime t, List<PricePoint> spot) {
  final o = spotAt(spot, t);
  if (o == null) return null;
  final s = c.at(t);
  return MetalDay(t, o, s.sell * o, s.buy * o, s.method);
}

/// Drei Linien für die Grafik (je Feingramm); Stichtage kommen zusätzlich als Punkte hinzu.
List<MetalDay> metalLines(MetalCurve c, List<PricePoint> spot, DateTime from, DateTime until, int pointsPerYear) {
  final dates = <DateTime>{...measurementDates(from, until, pointsPerYear)};
  for (final a in c.anchors) {
    if (!a.date.isBefore(from) && !a.date.isAfter(until)) dates.add(a.date);
  }
  final sorted = dates.toList()..sort();
  return [for (final d in sorted) if (metalDayAt(c, d, spot) case final m?) m];
}

/// Plausibilitätshinweise einer Edelmetallposition.
List<String> metalWarnings(Instrument inst, List<Txn> txs, MetalCurve curve) {
  final out = <String>[];
  const futures = {'GC=F', 'SI=F', 'PL=F', 'PA=F', 'HG=F'};
  if ((inst.kind == 'EDELMETALL' || inst.kind == 'ROHSTOFF') &&
      inst.valuation == 'KURS' &&
      futures.contains(inst.symbol.toUpperCase()) &&
      txs.any((t) => t.instrumentId == inst.id)) {
    out.add('Bewertung mit Börsenkurs je ${inst.symbol.toUpperCase() == 'HG=F' ? 'Pfund' : 'Unze'} statt Metallpreis '
        'je Gramm – „Auf Metallbewertung umstellen“');
  }
  if (inst.valuation != 'METALL' || curve.online) return out;
  final (lo, hi) = metalFactorRange(inst.metal);
  String n2(double x) => x.toStringAsFixed(2).replaceAll('.', ',');
  for (final a in curve.anchors) {
    for (final (name, f) in [('Verkauf', a.sell!), ('Ankauf', a.buy!)]) {
      if (f < lo || f > hi) {
        out.add('Faktor $name ${n2(f)} am ${deDay(a.date)} außerhalb ${n2(lo)}–${n2(hi)}');
      }
    }
  }
  if (curve.anchors.isNotEmpty && !curve.anchors.any((a) => a.filled != 'BUY')) {
    out.add('Kein Ankaufspreis erfasst – Ankauf aus Spanne geschätzt');
  }
  return out;
}

class PriceResult {
  final double? price;
  final String method;
  const PriceResult(this.price, this.method);
}

class _Obs {
  final int rank;
  final double value;
  final String method;
  const _Obs(this.rank, this.value, this.method);
}

/// Preis je Einheit einer Position am Stichtag t.
PriceResult priceAt(Instrument inst, DateTime t, List<Txn> txs, List<ManualPrice> manual,
    List<PricePoint> series, Map<String, List<PricePoint>> spotSeries, Settings settings,
    [List<DealerQuote> quotes = const []]) {
  final spot = spotSeries[inst.metal];
  if (inst.valuation == 'METALL' && spot != null && spot.isNotEmpty) {
    final s = spotAt(spot, t);
    if (s == null) return const PriceResult(null, 'FEHLT');
    final lots = [for (final l in metalLots(inst, txs, t)) if (l.qty > 1e-12) l];
    if (lots.isEmpty) {
      if (settings.metalBasis == 'SPOT') return PriceResult(s * inst.fineGrams, 'SPOT');
      final sides = metalCurve(inst, txs, manual, quotes, spot, settings).at(t);
      return PriceResult(sides.forBasis(settings.metalBasis) * s * inst.fineGrams, sides.method);
    }
    // ab 0.7.0: je Kauf mit eigenem Gewicht; Preis je Stück = Wert ÷ Stückzahl
    var value = 0.0, qty = 0.0;
    final byMethod = <String, double>{};
    final cache = <String, MetalSides>{};
    for (final l in lots) {
      final sides = cache.putIfAbsent(
          l.grams.toStringAsFixed(6), () => metalCurve(inst, txs, manual, quotes, spot, settings, grams: l.grams).at(t));
      final method = settings.metalBasis == 'SPOT' ? 'SPOT' : sides.method;
      value += l.qty * l.grams * sides.forBasis(settings.metalBasis) * s;
      qty += l.qty;
      byMethod[method] = (byMethod[method] ?? 0) + l.qty * l.grams;
    }
    final method = byMethod.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return PriceResult(value / qty, method);
  }
  // Beobachtungen zusammenführen; gleicher Tag: manuell > Buchung > Kursreihe.
  final obs = <DateTime, _Obs>{};
  if (inst.valuation == 'KURS') {
    for (final p in series) {
      obs[p.date] = _Obs(0, p.value, 'KURS');
    }
  }
  for (final x in txs) {
    if (x.instrumentId == inst.id && (x.type == 'KAUF' || x.type == 'VERKAUF')) {
      if ((obs[x.date]?.rank ?? -1) <= 1) {
        obs[x.date] = _Obs(1, x.price, inst.valuation == 'MANUELL' ? 'MANUELL' : 'KURS');
      }
    }
  }
  for (final p in manual) {
    if (p.instrumentId == inst.id) obs[p.date] = _Obs(2, p.price, 'MANUELL');
  }
  DateTime? bestDate;
  for (final d in obs.keys) {
    if (!d.isAfter(t) && (bestDate == null || d.isAfter(bestDate))) bestDate = d;
  }
  if (bestDate == null) return const PriceResult(null, 'FEHLT');
  final o = obs[bestDate]!;
  return PriceResult(o.value, o.method);
}

/// Portfoliohistorie zu den Messpunkten zwischen Erstkauf (oder [from]) und [until].
/// [replacement] = auch den Wiederbeschaffungswert je Messpunkt rechnen (ab 0.9.0, kostet Rechenzeit).
List<HistoryPoint> portfolioHistory({
  required Map<String, Instrument> instruments,
  required List<Txn> transactions,
  required List<ManualPrice> manual,
  required Map<String, List<PricePoint>> series,
  required Map<String, List<PricePoint>> spotSeries,
  required Settings settings,
  required DateTime until,
  List<DealerQuote> quotes = const [],
  DateTime? from,
  int? pointsPerYear,
  bool replacement = false,
}) {
  final txs = [...transactions]..sort((a, b) => a.date.compareTo(b.date));
  if (txs.isEmpty) return [];
  final start = from == null || from.isBefore(txs.first.date) ? txs.first.date : from;
  if (day(start).isAfter(day(until))) return [];
  final dates = measurementDates(start, until, pointsPerYear ?? settings.pointsPerYear);
  return [
    for (final t in dates)
      valueAt(t, instruments, txs, manual, series, spotSeries, settings, quotes, replacement),
  ];
}

const rangeMinPoints = {'1T': 365, '1W': 365, '1M': 365, '1J': 52, '5J': 12, '10J': 1, 'MAX': 1};

/// Kurze Zeiträume brauchen dichtere Messpunkte; lange folgen der Einstellung.
int chartPointsPerYear(String range, int configured) {
  final m = rangeMinPoints[range] ?? 1;
  return configured > m ? configured : m;
}

/// Z2 (ab 0.9.0): Verkaufsgebühr für Börsenwerte (fester Betrag + Anteil), höchstens der Kurswert.
double saleFee(double gross, Settings s) => gross <= 0 ? 0 : min(gross, s.saleFeeFixed + gross * s.saleFeePct);

/// Ein einzelner Messpunkt (auch für "heute" in den Kacheln).
/// Wert = Verkaufswert: Edelmetall zur gewählten Basis (Standard Händler kauft), Börsenwerte zum Kurs
/// abzüglich der Verkaufsgebühr (Z2, Standard 0).
HistoryPoint valueAt(DateTime t, Map<String, Instrument> instruments, List<Txn> txsSorted,
    List<ManualPrice> manual, Map<String, List<PricePoint>> series,
    Map<String, List<PricePoint>> spotSeries, Settings settings,
    [List<DealerQuote> quotes = const [], bool replacement = false]) {
  final qty = <String, double>{};
  final cost = <String, double>{}; // Ø-Kosten-Einstand je Position
  var bought = 0.0, sold = 0.0, income = 0.0, realized = 0.0;
  for (final x in txsSorted) {
    if (x.date.isAfter(t)) break;
    final q0 = qty[x.instrumentId] ?? 0, c0 = cost[x.instrumentId] ?? 0;
    switch (x.type) {
      case 'KAUF':
        qty[x.instrumentId] = q0 + x.quantity;
        cost[x.instrumentId] = c0 + x.quantity * x.price + x.fees;
        bought += x.quantity * x.price + x.fees;
      case 'VERKAUF':
        final avg = q0.abs() > 1e-12 ? c0 / q0 : 0.0;
        final take = q0 > 0 ? min(x.quantity, q0) : x.quantity;
        realized += x.quantity * x.price - x.fees - avg * take;
        qty[x.instrumentId] = q0 - x.quantity;
        cost[x.instrumentId] = (q0 - x.quantity).abs() < 1e-9 ? 0 : c0 - avg * take;
        sold += x.quantity * x.price - x.fees;
      case 'DIVIDENDE':
        income += x.quantity * x.price - x.fees;
      case 'GEBUEHR':
        income -= x.quantity * x.price + x.fees;
    }
  }
  final ids = qty.keys.toList()..sort();
  final pos = <PositionValue>[];
  var total = 0.0, repl = 0.0, heldCost = 0.0;
  for (final id in ids) {
    final q = qty[id]!;
    if (q.abs() < 1e-12) continue;
    final inst = instruments[id];
    if (inst == null) continue;
    heldCost += cost[id] ?? 0;
    final r = priceAt(inst, t, txsSorted, manual, series[id] ?? const [], spotSeries, settings, quotes);
    final gross = r.price == null ? 0.0 : q * r.price!;
    final metal = inst.valuation == 'METALL' && (spotSeries[inst.metal]?.isNotEmpty ?? false);
    final v = metal ? gross : gross - saleFee(gross, settings);
    total += v;
    if (replacement) {
      repl += metal
          ? metalLotValues(inst, t, txsSorted, manual, quotes, spotSeries[inst.metal]!, settings)
              .fold(0.0, (a, l) => a + l.replacement)
          : gross;
    }
    pos.add(PositionValue(id, q, r.price, v, r.method));
  }
  return HistoryPoint(t, total, bought - sold, income, pos, bought, sold, heldCost, realized,
      replacement ? repl : null);
}

/// Ergebnis einer Position: Invest und Verkäufe mit/ohne Gebühren, Wert heute, Gewinn/Verlust.
class PositionResult {
  final double quantity;
  final double buyNet; // Invest ohne Gebühren
  final double buyFees;
  final double saleGross; // Verkaufserlös vor Gebühren
  final double saleFees;
  final double income;
  final double? price;
  final String method;
  final double value; // Wert heute (Edelmetall zur gewählten Basis, Standard Ankauf)
  const PositionResult(this.quantity, this.buyNet, this.buyFees, this.saleGross, this.saleFees,
      this.income, this.price, this.method, this.value);

  double get buyGross => buyNet + buyFees; // Invest mit Gebühren
  double get saleNet => saleGross - saleFees; // Verkaufserlös nach Gebühren
  double get gain => value + saleNet + income - buyGross; // wenn heute alles verkauft würde
  double? get gainPct => buyGross > 0 ? gain / buyGross : null;
}

PositionResult positionResult(Instrument inst, DateTime t, List<Txn> txsSorted, List<ManualPrice> manual,
    List<PricePoint> series, Map<String, List<PricePoint>> spotSeries, Settings settings,
    [List<DealerQuote> quotes = const []]) {
  var q = 0.0, bn = 0.0, bf = 0.0, sg = 0.0, sf = 0.0, inc = 0.0;
  for (final x in txsSorted) {
    if (x.instrumentId != inst.id || x.date.isAfter(t)) continue;
    switch (x.type) {
      case 'KAUF':
        q += x.quantity;
        bn += x.quantity * x.price;
        bf += x.fees;
      case 'VERKAUF':
        q -= x.quantity;
        sg += x.quantity * x.price;
        sf += x.fees;
      case 'DIVIDENDE':
        inc += x.quantity * x.price - x.fees;
      case 'GEBUEHR':
        inc -= x.quantity * x.price + x.fees;
    }
  }
  final r = priceAt(inst, t, txsSorted, manual, series, spotSeries, settings, quotes);
  final gross = r.price != null && q.abs() > 1e-12 ? q * r.price! : 0.0;
  final metal = inst.valuation == 'METALL' && (spotSeries[inst.metal]?.isNotEmpty ?? false);
  final v = metal ? gross : gross - saleFee(gross, settings);
  return PositionResult(q, bn, bf, sg, sf, inc, r.price, r.method, v);
}

/// USD je Feinunze (Kupfer: je Pfund, [unitG]) -> EUR je Gramm mit EZB-Kurs (1 EUR = x USD).
List<PricePoint> spotEurPerGram(List<PricePoint> usdPerOz, List<PricePoint> usdPerEur, {double unitG = troyOunceG}) {
  final out = <PricePoint>[];
  for (final p in usdPerOz) {
    final fx = lastOnOrBefore(usdPerEur, p.date) ?? (usdPerEur.isEmpty ? null : usdPerEur.first);
    if (fx == null || fx.value == 0) continue;
    out.add(PricePoint(p.date, p.value / fx.value / unitG));
  }
  return out;
}
