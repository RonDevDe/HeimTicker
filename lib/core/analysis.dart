// Erweiterte Analysen (ab 0.3.0) – alles lokal aus den geladenen Kursreihen berechnet.
// Spiegel: reference/hometicker_core.py (sma, ema, rsi, macd, bollinger, technical_signal, ...).
// Hinweis: Die Indikator-Ampel ist eine mechanische Auswertung, keine Anlageberatung.

import 'dart:math';

import 'engine.dart';
import 'models.dart';

// ------------------------------------------------------------ Indikatoren

/// Einfacher gleitender Durchschnitt; null, solange weniger als n Werte vorliegen.
List<double?> sma(List<double> v, int n) {
  final out = List<double?>.filled(v.length, null);
  var sum = 0.0;
  for (var i = 0; i < v.length; i++) {
    sum += v[i];
    if (i >= n) sum -= v[i - n];
    if (i >= n - 1) out[i] = sum / n;
  }
  return out;
}

/// Exponentieller Durchschnitt, Start mit dem SMA der ersten n Werte.
List<double?> ema(List<double> v, int n) {
  final out = List<double?>.filled(v.length, null);
  if (v.length < n) return out;
  final k = 2 / (n + 1);
  var e = v.take(n).reduce((a, b) => a + b) / n;
  out[n - 1] = e;
  for (var i = n; i < v.length; i++) {
    e = v[i] * k + e * (1 - k);
    out[i] = e;
  }
  return out;
}

/// RSI nach Wilder (Standard 14).
List<double?> rsi(List<double> v, [int n = 14]) {
  final out = List<double?>.filled(v.length, null);
  if (v.length <= n) return out;
  var gain = 0.0, loss = 0.0;
  for (var i = 1; i <= n; i++) {
    final d = v[i] - v[i - 1];
    if (d >= 0) {
      gain += d;
    } else {
      loss -= d;
    }
  }
  gain /= n;
  loss /= n;
  double val(double g, double l) => l == 0 ? 100 : 100 - 100 / (1 + g / l);
  out[n] = val(gain, loss);
  for (var i = n + 1; i < v.length; i++) {
    final d = v[i] - v[i - 1];
    gain = (gain * (n - 1) + (d > 0 ? d : 0)) / n;
    loss = (loss * (n - 1) + (d < 0 ? -d : 0)) / n;
    out[i] = val(gain, loss);
  }
  return out;
}

class MacdResult {
  final List<double?> macd, signal, hist;
  const MacdResult(this.macd, this.signal, this.hist);
}

MacdResult macd(List<double> v, [int fast = 12, int slow = 26, int sig = 9]) {
  final f = ema(v, fast), s = ema(v, slow);
  final m = [for (var i = 0; i < v.length; i++) (f[i] != null && s[i] != null) ? f[i]! - s[i]! : null];
  final start = m.indexWhere((x) => x != null);
  final signal = List<double?>.filled(v.length, null);
  if (start >= 0) {
    final tail = m.sublist(start).map((x) => x!).toList();
    final e = ema(tail, sig);
    for (var i = 0; i < e.length; i++) {
      signal[start + i] = e[i];
    }
  }
  final hist = [for (var i = 0; i < v.length; i++) (m[i] != null && signal[i] != null) ? m[i]! - signal[i]! : null];
  return MacdResult(m, signal, hist);
}

class Bands {
  final List<double?> mid, upper, lower;
  const Bands(this.mid, this.upper, this.lower);
}

/// Bollinger-Bänder (n = 20, k = 2, Standardabweichung der Grundgesamtheit).
Bands bollinger(List<double> v, [int n = 20, double k = 2]) {
  final mid = sma(v, n);
  final up = List<double?>.filled(v.length, null), lo = List<double?>.filled(v.length, null);
  for (var i = n - 1; i < v.length; i++) {
    final m = mid[i]!;
    var ss = 0.0;
    for (var j = i - n + 1; j <= i; j++) {
      ss += (v[j] - m) * (v[j] - m);
    }
    final sd = sqrt(ss / n);
    up[i] = m + k * sd;
    lo[i] = m - k * sd;
  }
  return Bands(mid, up, lo);
}

class Cross {
  final int index;
  final bool golden; // true: schneller Durchschnitt kreuzt nach oben
  const Cross(this.index, this.golden);
}

/// Letztes Kreuzen zweier Durchschnitte (Golden Cross / Death Cross).
Cross? lastCross(List<double?> fast, List<double?> slow) {
  for (var i = fast.length - 1; i > 0; i--) {
    final a0 = fast[i - 1], b0 = slow[i - 1], a1 = fast[i], b1 = slow[i];
    if (a0 == null || b0 == null || a1 == null || b1 == null) return null;
    if (a0 <= b0 && a1 > b1) return Cross(i, true);
    if (a0 >= b0 && a1 < b1) return Cross(i, false);
  }
  return null;
}

class TechSignal {
  final String verdict; // KAUFEN, NEUTRAL, VERKAUFEN, ZU_WENIG_DATEN
  final int score; // Summe der Einzelpunkte
  final List<(String, int)> reasons; // (Text, Punkte −1/0/+1)
  const TechSignal(this.verdict, this.score, this.reasons);
}

const verdictLabels = {
  'KAUFEN': 'Kaufen',
  'NEUTRAL': 'Neutral',
  'VERKAUFEN': 'Verkaufen',
  'ZU_WENIG_DATEN': 'zu wenig Daten',
};

/// Indikator-Ampel aus fünf Regeln (je −1/0/+1); ≥ +2 Kaufen, ≤ −2 Verkaufen, sonst Neutral.
TechSignal technicalSignal(List<double> c) {
  if (c.length < 60) return const TechSignal('ZU_WENIG_DATEN', 0, []);
  final last = c.last;
  final reasons = <(String, int)>[];
  final s50 = sma(c, 50), s200 = sma(c, 200);
  if (s200.last != null) {
    final above = last > s200.last!;
    reasons.add(('Kurs ${above ? 'über' : 'unter'} 200-Tage-Linie', above ? 1 : -1));
    final up = s50.last! > s200.last!;
    reasons.add(('50-Tage-Linie ${up ? 'über' : 'unter'} 200-Tage-Linie', up ? 1 : -1));
  } else {
    final above = last > s50.last!;
    reasons.add(('Kurs ${above ? 'über' : 'unter'} 50-Tage-Linie (200 Tage fehlen)', above ? 1 : -1));
  }
  final r = rsi(c).last;
  if (r != null) {
    final p = r < 30 ? 1 : (r > 70 ? -1 : 0);
    reasons.add(('RSI ${fmtNum(r, digits: 0)} ${r < 30 ? '(überverkauft)' : r > 70 ? '(überkauft)' : '(neutral)'}', p));
  }
  final m = macd(c);
  if (m.macd.last != null && m.signal.last != null) {
    final up = m.macd.last! > m.signal.last!;
    reasons.add(('MACD ${up ? 'über' : 'unter'} Signallinie', up ? 1 : -1));
  }
  final b = bollinger(c);
  if (b.upper.last != null) {
    final p = last < b.lower.last! ? 1 : (last > b.upper.last! ? -1 : 0);
    reasons.add((
      p == 1 ? 'Kurs unter unterem Bollinger-Band' : p == -1 ? 'Kurs über oberem Bollinger-Band' : 'Kurs innerhalb der Bollinger-Bänder',
      p
    ));
  }
  final score = reasons.fold<int>(0, (a, e) => a + e.$2);
  return TechSignal(score >= 2 ? 'KAUFEN' : (score <= -2 ? 'VERKAUFEN' : 'NEUTRAL'), score, reasons);
}

// ------------------------------------------------------------ Risiko

List<double> simpleReturns(List<double> v) =>
    [for (var i = 1; i < v.length; i++) if (v[i - 1] != 0) v[i] / v[i - 1] - 1];

double? stdDev(List<double> x) {
  if (x.length < 2) return null;
  final m = x.reduce((a, b) => a + b) / x.length;
  var ss = 0.0;
  for (final e in x) {
    ss += (e - m) * (e - m);
  }
  return sqrt(ss / (x.length - 1));
}

/// Annualisierte Volatilität aus Periodenrenditen.
double? volatility(List<double> values, {int periodsPerYear = 252}) {
  final sd = stdDev(simpleReturns(values));
  return sd == null ? null : sd * sqrt(periodsPerYear);
}

class DrawdownResult {
  final double max; // negativ, z. B. −0,35
  final int peak, trough;
  final double current; // Abstand zum bisherigen Höchststand
  const DrawdownResult(this.max, this.peak, this.trough, this.current);
}

DrawdownResult maxDrawdown(List<double> v) {
  if (v.isEmpty) return const DrawdownResult(0, 0, 0, 0);
  var peak = v.first, peakIdx = 0, best = 0.0, bp = 0, bt = 0;
  for (var i = 0; i < v.length; i++) {
    if (v[i] > peak) {
      peak = v[i];
      peakIdx = i;
    }
    final dd = peak == 0 ? 0.0 : v[i] / peak - 1;
    if (dd < best) {
      best = dd;
      bp = peakIdx;
      bt = i;
    }
  }
  return DrawdownResult(best, bp, bt, peak == 0 ? 0 : v.last / peak - 1);
}

double? correlation(List<double> a, List<double> b) {
  final n = min(a.length, b.length);
  if (n < 3) return null;
  final ma = a.take(n).reduce((x, y) => x + y) / n, mb = b.take(n).reduce((x, y) => x + y) / n;
  var cov = 0.0, va = 0.0, vb = 0.0;
  for (var i = 0; i < n; i++) {
    cov += (a[i] - ma) * (b[i] - mb);
    va += (a[i] - ma) * (a[i] - ma);
    vb += (b[i] - mb) * (b[i] - mb);
  }
  if (va == 0 || vb == 0) return null;
  return cov / sqrt(va * vb);
}

/// Beta = Kovarianz(Wert, Index) / Varianz(Index), aus gleich langen Renditereihen.
double? beta(List<double> asset, List<double> bench) {
  final n = min(asset.length, bench.length);
  if (n < 3) return null;
  final ma = asset.take(n).reduce((x, y) => x + y) / n, mb = bench.take(n).reduce((x, y) => x + y) / n;
  var cov = 0.0, vb = 0.0;
  for (var i = 0; i < n; i++) {
    cov += (asset[i] - ma) * (bench[i] - mb);
    vb += (bench[i] - mb) * (bench[i] - mb);
  }
  return vb == 0 ? null : cov / vb;
}

/// Wochenstichtage (Freitage) von [from] bis [to].
List<DateTime> weeklyDates(DateTime from, DateTime to) {
  var d = day(from);
  while (d.weekday != DateTime.friday) {
    d = d.add(const Duration(days: 1));
  }
  final out = <DateTime>[];
  while (!d.isAfter(to)) {
    out.add(d);
    d = d.add(const Duration(days: 7));
  }
  return out;
}

/// Werte einer Reihe an festen Stichtagen (letzter Wert davor); null, wenn noch kein Wert.
List<double?> valuesOn(List<PricePoint> s, List<DateTime> dates) =>
    [for (final d in dates) lastOnOrBefore(s, d)?.value];

/// Wochenrenditen mehrerer Reihen auf gemeinsamen Stichtagen (Feiertage verschieben nichts).
List<List<double>> weeklyReturns(List<List<PricePoint>> series, DateTime from, DateTime to) {
  final dates = weeklyDates(from, to);
  final vals = [for (final s in series) valuesOn(s, dates)];
  final out = [for (final _ in series) <double>[]];
  for (var i = 1; i < dates.length; i++) {
    var ok = true;
    for (final v in vals) {
      if (v[i - 1] == null || v[i] == null || v[i - 1] == 0) ok = false;
    }
    if (!ok) continue;
    for (var k = 0; k < series.length; k++) {
      out[k].add(vals[k][i]! / vals[k][i - 1]! - 1);
    }
  }
  return out;
}

/// Korrelationsmatrix aus Wochenrenditen (null = zu wenig gemeinsame Daten).
List<List<double?>> correlationMatrix(List<List<PricePoint>> series, DateTime from, DateTime to) {
  final n = series.length;
  final m = List.generate(n, (_) => List<double?>.filled(n, null));
  for (var i = 0; i < n; i++) {
    m[i][i] = 1;
    for (var j = i + 1; j < n; j++) {
      final r = weeklyReturns([series[i], series[j]], from, to);
      final c = r[0].length >= 8 ? correlation(r[0], r[1]) : null;
      m[i][j] = c;
      m[j][i] = c;
    }
  }
  return m;
}

// ------------------------------------------------------------ Vergleich und Saisonalität

/// Normiert eine Reihe auf 100 am ersten Punkt ab [from].
List<PricePoint> normalize(List<PricePoint> s, DateTime from) {
  final pts = s.where((p) => !p.date.isBefore(from)).toList();
  if (pts.isEmpty || pts.first.value == 0) return [];
  final base = pts.first.value;
  return [for (final p in pts) PricePoint(p.date, p.value / base * 100)];
}

/// Zeitgewichtete Rendite des Portfolios als Index (Start 100); Käufe/Verkäufe verzerren nicht.
/// r_i = (Wert_i + ΔErträge + ΔVerkäufe − ΔKäufe) / Wert_{i−1}
List<PricePoint> twrIndex(List<HistoryPoint> h) {
  final out = <PricePoint>[];
  var idx = 100.0;
  HistoryPoint? prev;
  for (final p in h) {
    if (prev == null || prev.value <= 0) {
      if (p.value > 0) {
        out.add(PricePoint(p.date, idx));
        prev = p;
      }
      continue;
    }
    final flowIn = p.bought - prev.bought;
    final flowOut = (p.sold - prev.sold) + (p.income - prev.income);
    final r = (p.value + flowOut - flowIn) / prev.value;
    if (r.isFinite && r > 0) idx *= r;
    out.add(PricePoint(p.date, idx));
    prev = p;
  }
  return out;
}

/// Gemeinsamer Startpunkt: frühestens [from], spätestens der erste Kurs der jüngsten Reihe.
DateTime? commonStart(List<List<PricePoint>> series, DateTime from) {
  var start = from;
  for (final s in series) {
    if (s.isEmpty) return null;
    if (s.first.date.isAfter(start)) start = s.first.date;
  }
  return start;
}

/// Ab 0.9.0: Start eines Vergleichs = gewählter Zeitraum ([from]); reicht keine Reihe so weit zurück (z. B. „Max“),
/// die früheste verfügbare. Jüngere Werte verkürzen den Zeitraum nicht mehr (vorher: [commonStart]).
DateTime? compareStart(List<List<PricePoint>> series, DateTime from) {
  final firsts = [for (final s in series) if (s.isNotEmpty) s.first.date];
  if (firsts.isEmpty) return null;
  final earliest = firsts.reduce((a, b) => a.isBefore(b) ? a : b);
  return from.isAfter(earliest) ? from : earliest;
}

/// Reihe deckt den Zeitraum ab [start] vollständig ab (Toleranz 7 Tage für Wochenenden und Feiertage).
bool coversFrom(List<PricePoint> s, DateTime start) =>
    s.isNotEmpty && !s.first.date.isAfter(start.add(const Duration(days: 7)));

/// Gleichgewichteter Gruppenindex (Start 100, Kaufen und Halten): Mittel der auf 100 normierten Reihen
/// an den Stichtagen [dates]; Tage, an denen eine Reihe noch keinen Wert hat, entfallen.
List<PricePoint> equalWeightIndex(List<List<PricePoint>> series, DateTime start, List<DateTime> dates) {
  final bases = [for (final s in series) lastOnOrBefore(s, start)?.value ?? (s.isEmpty ? null : s.first.value)];
  if (series.isEmpty || bases.any((b) => b == null || b == 0)) return [];
  final out = <PricePoint>[];
  for (final d in dates) {
    if (d.isBefore(start)) continue;
    var sum = 0.0;
    var ok = true;
    for (var k = 0; k < series.length; k++) {
      final v = lastOnOrBefore(series[k], d)?.value;
      if (v == null) {
        ok = false;
        break;
      }
      sum += v / bases[k]! * 100;
    }
    if (ok) out.add(PricePoint(d, sum / series.length));
  }
  return out;
}

/// Annualisierte Rendite eines Index (CAGR) zwischen erstem und letztem Punkt.
double? annualized(List<PricePoint> s) {
  if (s.length < 2 || s.first.value <= 0) return null;
  final years = s.last.date.difference(s.first.date).inDays / 365.25;
  if (years < 0.05) return null;
  return pow(s.last.value / s.first.value, 1 / years).toDouble() - 1;
}

/// Durchschnittliche Monatsrendite je Kalendermonat (Index 0 = Januar) und Anzahl Jahre.
(List<double?>, List<int>) seasonality(List<PricePoint> s) {
  final ends = <int, double>{}; // jahr*12+monat -> letzter Wert im Monat
  for (final p in s) {
    ends[p.date.year * 12 + p.date.month - 1] = p.value;
  }
  final sums = List<double>.filled(12, 0), counts = List<int>.filled(12, 0);
  for (final k in ends.keys) {
    final prev = ends[k - 1];
    if (prev == null || prev == 0) continue;
    final m = k % 12;
    sums[m] += ends[k]! / prev - 1;
    counts[m]++;
  }
  return ([for (var i = 0; i < 12; i++) counts[i] == 0 ? null : sums[i] / counts[i]], counts);
}

/// Quotient zweier Reihen auf den Daten der ersten (z. B. Gold/Silber-Verhältnis).
List<PricePoint> ratioSeries(List<PricePoint> a, List<PricePoint> b) {
  final out = <PricePoint>[];
  for (final p in a) {
    final q = lastOnOrBefore(b, p.date);
    if (q != null && q.value != 0) out.add(PricePoint(p.date, p.value / q.value));
  }
  return out;
}

// ------------------------------------------------------------ Portfolio-Aufteilung

class Slice {
  final String label;
  final double value;
  const Slice(this.label, this.value);
}

/// Aufteilung des aktuellen Werts nach Gruppe (absteigend sortiert, Werte ≤ 0 entfallen).
List<Slice> allocation(Map<String, double> valueById, Map<String, Instrument> inst, String Function(Instrument) group) {
  final m = <String, double>{};
  valueById.forEach((id, v) {
    final i = inst[id];
    if (i == null || v <= 0) return;
    final g = group(i);
    m[g] = (m[g] ?? 0) + v;
  });
  return m.entries.map((e) => Slice(e.key, e.value)).toList()..sort((a, b) => b.value.compareTo(a.value));
}

String groupByKind(Instrument i) => kindLabels[i.kind] ?? i.kind;
String groupByCurrency(Instrument i) => i.valuation == 'METALL' ? 'EUR (Metall)' : i.currency;
/// Ab 0.5.1: gepflegte Assetkategorie (sonst Vorschlag aus der Art).
String groupByAssetClass(Instrument i) => assetClassOf(i);

// ------------------------------------------------------------ Händleraufschlag

class PremiumPoint {
  final DateTime date;
  final double? sellFactor, buyFactor; // Händlerpreis / Metallwert
  const PremiumPoint(this.date, this.sellFactor, this.buyFactor);
}

/// Händlerpreis im Verhältnis zum Metallwert (Spot €/g × Feingewicht) je Händlerkurs.
List<PremiumPoint> dealerPremiums(List<DealerQuote> quotes, String metal, List<PricePoint> spotEurPerGram) {
  final out = <PremiumPoint>[];
  for (final q in quotes.where((q) => q.metal == metal).toList()..sort((a, b) => a.date.compareTo(b.date))) {
    final s = spotAt(spotEurPerGram, q.date);
    if (s == null || s <= 0 || q.fineGrams <= 0) continue;
    final base = s * q.fineGrams;
    out.add(PremiumPoint(q.date, q.sell == null ? null : q.sell! / base, q.buy == null ? null : q.buy! / base));
  }
  return out;
}

// ------------------------------------------------------------ Kerzen

class Candle {
  final DateTime date;
  final double open, high, low, close;
  const Candle(this.date, this.open, this.high, this.low, this.close);
}

// ------------------------------------------------------------ Listen (ab 0.5.1)

/// Veränderung im Zeitraum 1T (zum vorigen Kurs), 1W, 1M, 1J (zum letzten Kurs am/vor dem Start).
double? periodChange(List<PricePoint> s, String period, DateTime now) {
  if (s.length < 2) return null;
  final last = s.last;
  PricePoint? base;
  if (period == '1T') {
    base = s[s.length - 2];
  } else {
    final start = switch (period) {
      '1W' => DateTime.utc(now.year, now.month, now.day - 7),
      '1M' => DateTime.utc(now.year, now.month - 1, now.day),
      _ => DateTime.utc(now.year - 1, now.month, now.day),
    };
    if (s.first.date.isAfter(start)) return null; // Reihe zu kurz
    base = lastOnOrBefore(s, start);
  }
  if (base == null || base.value == 0) return null;
  return last.value / base.value - 1;
}
