// Geschäftszahlen (ab 0.5.1) aus den XBRL-Daten der US-Börsenaufsicht SEC (data.sec.gov, ohne Schlüssel).
// Nur US-Firmen (10-K-Berichte). EU-Firmen veröffentlichen ESEF-Berichte (filings.xbrl.org) – dort
// ist die Abdeckung lückenhaft, daher noch nicht eingebunden.
// Spiegel in reference/hometicker_core.py (parse_company_facts).

import 'dart:convert';

/// Bevorzugte XBRL-Begriffe je Kennzahl (erster vorhandener gewinnt je Jahr).
const factConcepts = {
  'revenue': [
    'Revenues',
    'RevenueFromContractWithCustomerExcludingAssessedTax',
    'SalesRevenueNet',
    'RevenueFromContractWithCustomerIncludingAssessedTax',
  ],
  'opIncome': ['OperatingIncomeLoss'],
  'netIncome': ['NetIncomeLoss', 'ProfitLoss'],
  'eps': ['EarningsPerShareDiluted', 'EarningsPerShareBasic'],
  'assets': ['Assets'],
  'equity': ['StockholdersEquity', 'StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest'],
  'cash': ['CashAndCashEquivalentsAtCarryingValue'],
};
const instantConcepts = {'assets', 'equity', 'cash'};

const factLabels = {
  'revenue': 'Umsatz',
  'opIncome': 'Operatives Ergebnis',
  'netIncome': 'Nettoergebnis',
  'eps': 'Gewinn je Aktie (verwässert)',
  'assets': 'Bilanzsumme',
  'equity': 'Eigenkapital',
  'cash': 'Liquide Mittel',
};

class FiscalYear {
  final int year; // Geschäftsjahr laut Bericht (fy) bzw. Jahr des Periodenendes
  final DateTime end;
  final Map<String, double> values;
  const FiscalYear(this.year, this.end, this.values);

  double? get netMargin {
    final r = values['revenue'], n = values['netIncome'];
    return r == null || n == null || r == 0 ? null : n / r;
  }

  double? get opMargin {
    final r = values['revenue'], o = values['opIncome'];
    return r == null || o == null || r == 0 ? null : o / r;
  }

  double? get equityRatio {
    final a = values['assets'], e = values['equity'];
    return a == null || e == null || a == 0 ? null : e / a;
  }

  Map<String, dynamic> toJson() => {'year': year, 'end': end.toIso8601String(), 'values': values};
  static FiscalYear fromJson(Map<String, dynamic> j) => FiscalYear(
        (j['year'] as num).toInt(),
        DateTime.parse(j['end'] as String),
        ((j['values'] as Map<String, dynamic>?) ?? {}).map((k, v) => MapEntry(k, (v as num).toDouble())),
      );
}

class Fundamentals {
  final String ticker, name, currency;
  final int cik;
  final List<FiscalYear> years; // aufsteigend
  final DateTime fetchedAt;
  const Fundamentals(this.ticker, this.name, this.cik, this.currency, this.years, this.fetchedAt);

  double? growth(String key) {
    if (years.length < 2) return null;
    final a = years[years.length - 2].values[key], b = years.last.values[key];
    return a == null || b == null || a == 0 ? null : b / a.abs() - 1;
  }

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'name': name,
        'cik': cik,
        'currency': currency,
        'fetchedAt': fetchedAt.toIso8601String(),
        'years': years.map((y) => y.toJson()).toList(),
      };
  static Fundamentals fromJson(Map<String, dynamic> j) => Fundamentals(
        j['ticker'] as String,
        j['name'] as String? ?? '',
        (j['cik'] as num).toInt(),
        j['currency'] as String? ?? 'USD',
        ((j['years'] as List<dynamic>?) ?? []).map((e) => FiscalYear.fromJson(e as Map<String, dynamic>)).toList(),
        DateTime.tryParse(j['fetchedAt'] as String? ?? '') ?? DateTime(2000),
      );
}

/// company_tickers.json → Kürzel (groß) → (CIK, Name).
Map<String, (int, String)> parseTickerMap(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final out = <String, (int, String)>{};
  for (final v in j.values) {
    final m = v as Map<String, dynamic>;
    out[(m['ticker'] as String).toUpperCase()] = ((m['cik_str'] as num).toInt(), m['title'] as String? ?? '');
  }
  return out;
}

/// US-Kürzel aus dem Yahoo-Symbol: ohne Börsenendung (NVDA, BRK-B). Mit Endung (.DE …) unbekannt.
String? usTickerGuess(String symbol) {
  final s = symbol.trim().toUpperCase();
  if (s.isEmpty || s.contains('.') || s.contains('=') || s.startsWith('^')) return null;
  return s;
}

/// companyfacts-JSON → Geschäftsjahre (höchstens [maxYears], aufsteigend).
Fundamentals parseCompanyFacts(String body, String ticker, {int maxYears = 6, DateTime? now}) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final gaap = ((j['facts'] as Map<String, dynamic>?) ?? {})['us-gaap'] as Map<String, dynamic>? ?? {};
  final byYear = <int, Map<String, double>>{};
  final ends = <int, DateTime>{};
  var currency = 'USD';
  for (final e in factConcepts.entries) {
    final found = <int, double>{};
    for (final concept in e.value) {
      final c = gaap[concept] as Map<String, dynamic>?;
      if (c == null) continue;
      final units = c['units'] as Map<String, dynamic>? ?? {};
      final unitKey = units.keys.firstWhere((k) => k == 'USD' || k == 'USD/shares' || k.startsWith('USD') || k.length == 3,
          orElse: () => '');
      if (unitKey.isEmpty) continue;
      if (e.key == 'revenue' && unitKey.length == 3) currency = unitKey;
      final filed = <int, String>{};
      for (final f in (units[unitKey] as List<dynamic>).cast<Map<String, dynamic>>()) {
        final form = f['form'] as String? ?? '';
        if (!form.startsWith('10-K') && !form.startsWith('20-F')) continue;
        final end = DateTime.tryParse(f['end'] as String? ?? '');
        if (end == null) continue;
        if (!instantConcepts.contains(e.key)) {
          final start = DateTime.tryParse(f['start'] as String? ?? '');
          if (start == null) continue;
          final days = end.difference(start).inDays;
          if (days < 340 || days > 390) continue; // nur ganze Geschäftsjahre
        }
        // Geschäftsjahr = Jahr des Periodenendes (so benennen es auch NVIDIA, Walmart & Co.)
        final y = end.year;
        final fd = f['filed'] as String? ?? '';
        // je Jahr gewinnt die jüngste Einreichung (berichtigte Werte)
        if (found.containsKey(y) && (filed[y] ?? '').compareTo(fd) >= 0) continue;
        found[y] = (f['val'] as num).toDouble();
        filed[y] = fd;
        ends[y] = ends[y] == null || end.isAfter(ends[y]!) ? end : ends[y]!;
      }
      // weitere Begriffe nur für Jahre ohne Wert (z. B. Wechsel von SalesRevenueNet zu Revenues)
      for (final y in found.keys) {
        byYear.putIfAbsent(y, () => {}).putIfAbsent(e.key, () => found[y]!);
      }
      found.clear();
    }
  }
  final years = byYear.keys.where((y) => byYear[y]!.containsKey('revenue') || byYear[y]!.containsKey('netIncome')).toList()
    ..sort();
  final pick = years.length > maxYears ? years.sublist(years.length - maxYears) : years;
  return Fundamentals(
    ticker,
    j['entityName'] as String? ?? ticker,
    (j['cik'] as num?)?.toInt() ?? 0,
    currency,
    [for (final y in pick) FiscalYear(y, ends[y] ?? DateTime.utc(y, 12, 31), byYear[y]!)],
    now ?? DateTime.now(),
  );
}

/// Große Beträge kurz: 1,23 Mrd. / 456 Mio.
String fmtBig(double? v, {String unit = r'$'}) {
  if (v == null) return '–';
  final a = v.abs();
  final sign = v < 0 ? '−' : '';
  String n(double x, int d) => x.toStringAsFixed(d).replaceAll('.', ',');
  if (a >= 1e9) return '$sign${n(a / 1e9, a >= 1e11 ? 0 : 1)} Mrd. $unit';
  if (a >= 1e6) return '$sign${n(a / 1e6, 0)} Mio. $unit';
  return '$sign${n(a, 2)} $unit';
}
