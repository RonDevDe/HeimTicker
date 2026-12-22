// Firmenbewertung (ab 0.10.0): Geschäftszahlen je Geschäftsjahr und Quartal, Kennzahlen (TTM),
// Berichtsliste, Profil, Ampel, Fibonacci und eigene Chartmarken.
//
// Quellen (alle ohne Schlüssel):
//  * US-Firmen: SEC companyfacts (XBRL, US-GAAP) und SEC submissions (Berichtsliste, 8-K-Meldungen)
//  * EU-Firmen: GLEIF (ISIN → LEI) und filings.xbrl.org (ESEF-Jahresberichte als xBRL-JSON, IFRS)
//  * Profil: Einleitung des Wikipedia-Artikels (CC BY-SA 4.0, Quelle wird angezeigt)
// Spiegel der Rechenregeln: reference/hometicker_core.py (Abschnitt „Firmenbewertung“).

import 'dart:convert';
import 'dart:math';

import 'analysis.dart';
import 'models.dart';
import 'simulation.dart';

// ====================================================================== Begriffe

/// US-GAAP-Begriffe je Kennzahl (erster vorhandener gewinnt je Zeitraum).
const usGaapConcepts = <String, List<String>>{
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
  'liabilities': ['Liabilities'],
  'equity': ['StockholdersEquity', 'StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest'],
  'cash': ['CashAndCashEquivalentsAtCarryingValue'],
  'debt': ['LongTermDebt', 'LongTermDebtNoncurrent'],
  'ocf': ['NetCashProvidedByUsedInOperatingActivities', 'NetCashProvidedByOperatingActivities'],
  'capex': ['PaymentsToAcquirePropertyPlantAndEquipment'],
  'dps': ['CommonStockDividendsPerShareDeclared', 'CommonStockDividendsPerShareCashPaid'],
  'shares': ['WeightedAverageNumberOfDilutedSharesOutstanding'],
  // ab 0.13.0 (U188): Posten für den Fluss vom Umsatz zum Gewinn, Cashflow, Bilanz und Scores
  'cogs': ['CostOfRevenue', 'CostOfGoodsAndServicesSold', 'CostOfGoodsSold', 'CostOfServices'],
  'grossProfit': ['GrossProfit'],
  'rnd': ['ResearchAndDevelopmentExpense', 'ResearchAndDevelopmentExpenseExcludingAcquiredInProcessCost'],
  'sga': ['SellingGeneralAndAdministrativeExpense'],
  'sm': ['SellingAndMarketingExpense', 'SellingExpense'],
  'ga': ['GeneralAndAdministrativeExpense'],
  'tax': ['IncomeTaxExpenseBenefit'],
  'interest': ['InterestExpense', 'InterestExpenseNonoperating'],
  'da': ['DepreciationDepletionAndAmortization', 'DepreciationAndAmortization', 'DepreciationAmortizationAndAccretionNet'],
  'divPaid': ['PaymentsOfDividends', 'PaymentsOfDividendsCommonStock'],
  'buyback': ['PaymentsForRepurchaseOfCommonStock'],
  'debtRepay': ['RepaymentsOfLongTermDebt', 'RepaymentsOfDebt'],
  'curAssets': ['AssetsCurrent'],
  'curLiab': ['LiabilitiesCurrent'],
  'goodwill': ['Goodwill'],
  'ppe': ['PropertyPlantAndEquipmentNet'],
  'retained': ['RetainedEarningsAccumulatedDeficit'],
};

/// Deckblatt-Angaben (dei): Aktien im Umlauf am Stichtag des Berichts.
const deiConcepts = <String, List<String>>{
  'sharesOut': ['EntityCommonStockSharesOutstanding'],
};

/// IFRS-Begriffe (ESEF) je Kennzahl.
const ifrsConcepts = <String, List<String>>{
  'revenue': ['ifrs-full:Revenue', 'ifrs-full:RevenueFromContractsWithCustomers'],
  'opIncome': ['ifrs-full:ProfitLossFromOperatingActivities'],
  'netIncome': ['ifrs-full:ProfitLossAttributableToOwnersOfParent', 'ifrs-full:ProfitLoss'],
  'eps': ['ifrs-full:DilutedEarningsLossPerShare', 'ifrs-full:BasicEarningsLossPerShare'],
  'assets': ['ifrs-full:Assets'],
  'liabilities': ['ifrs-full:Liabilities'],
  'equity': ['ifrs-full:EquityAttributableToOwnersOfParent', 'ifrs-full:Equity'],
  'cash': ['ifrs-full:CashAndCashEquivalents'],
  'debt': ['ifrs-full:NoncurrentBorrowings', 'ifrs-full:LongtermBorrowings', 'ifrs-full:Borrowings'],
  'ocf': ['ifrs-full:CashFlowsFromUsedInOperatingActivities'],
  'capex': [
    'ifrs-full:PurchaseOfPropertyPlantAndEquipmentClassifiedAsInvestingActivities',
    'ifrs-full:PurchaseOfPropertyPlantAndEquipment',
  ],
  'dps': ['ifrs-full:DividendsRecognisedAsDistributionsToOwnersPerShare'],
  'shares': ['ifrs-full:AdjustedWeightedAverageShares', 'ifrs-full:WeightedAverageShares'],
  // ab 0.13.0 (U188)
  'cogs': ['ifrs-full:CostOfSales'],
  'grossProfit': ['ifrs-full:GrossProfit'],
  'rnd': ['ifrs-full:ResearchAndDevelopmentExpense'],
  'sm': ['ifrs-full:DistributionCosts', 'ifrs-full:SellingExpense'],
  'ga': ['ifrs-full:AdministrativeExpense'],
  'tax': ['ifrs-full:IncomeTaxExpenseContinuingOperations'],
  'interest': ['ifrs-full:FinanceCosts'],
  'da': [
    'ifrs-full:DepreciationAndAmortisationExpense',
    'ifrs-full:DepreciationAmortisationAndImpairmentLossReversalOfImpairmentLossRecognisedInProfitOrLoss',
  ],
  'material': ['ifrs-full:RawMaterialsAndConsumablesUsed'],
  'personnel': ['ifrs-full:EmployeeBenefitsExpense'],
  'divPaid': ['ifrs-full:DividendsPaidClassifiedAsFinancingActivities', 'ifrs-full:DividendsPaid'],
  'buyback': ['ifrs-full:PaymentsToAcquireOrRedeemEntitysShares'],
  'debtRepay': ['ifrs-full:RepaymentsOfBorrowingsClassifiedAsFinancingActivities', 'ifrs-full:RepaymentsOfBorrowings'],
  'curAssets': ['ifrs-full:CurrentAssets'],
  'curLiab': ['ifrs-full:CurrentLiabilities'],
  'goodwill': ['ifrs-full:Goodwill'],
  'ppe': ['ifrs-full:PropertyPlantAndEquipment'],
  'retained': ['ifrs-full:RetainedEarnings'],
};

/// Bestandsgrößen (Stichtag) – alle anderen sind Zeitraumgrößen (Summe über Quartale).
const instantKeys = {'assets', 'liabilities', 'equity', 'cash', 'debt', 'sharesOut', 'curAssets', 'curLiab', 'goodwill', 'ppe', 'retained'};

/// Je Aktie – Q4 wird nicht abgeleitet, TTM ist die Summe der Quartale.
const perShareKeys = {'eps', 'dps'};

const companyKeyLabels = {
  'revenue': 'Umsatz',
  'opIncome': 'Operatives Ergebnis (EBIT)',
  'netIncome': 'Nettoergebnis',
  'eps': 'Gewinn je Aktie (verwässert)',
  'assets': 'Bilanzsumme',
  'liabilities': 'Verbindlichkeiten',
  'equity': 'Eigenkapital',
  'cash': 'Liquide Mittel',
  'debt': 'Langfristige Schulden',
  'ocf': 'Operativer Cashflow',
  'capex': 'Investitionen (Sachanlagen)',
  'fcf': 'Free Cashflow',
  'dps': 'Dividende je Aktie',
  'shares': 'Aktien (verwässert, Ø)',
  'sharesOut': 'Aktien im Umlauf',
  // ab 0.13.0
  'cogs': 'Herstellkosten',
  'grossProfit': 'Bruttoergebnis',
  'rnd': 'Forschung & Entwicklung',
  'sga': 'Vertrieb & Verwaltung',
  'sm': 'Vertrieb',
  'ga': 'Verwaltung',
  'tax': 'Ertragsteuern',
  'interest': 'Zinsaufwand',
  'da': 'Abschreibungen',
  'material': 'Materialaufwand',
  'personnel': 'Personalaufwand',
  'divPaid': 'Gezahlte Dividenden',
  'buyback': 'Aktienrückkäufe',
  'debtRepay': 'Schuldentilgung',
  'curAssets': 'Umlaufvermögen',
  'curLiab': 'Kurzfristige Verbindlichkeiten',
  'goodwill': 'Geschäfts- oder Firmenwert',
  'ppe': 'Sachanlagen',
  'retained': 'Gewinnrücklagen',
};

// ====================================================================== Zeiträume

/// Ein Geschäftsjahr (q = 0) oder Quartal (q = 1 … 4).
class Period {
  final int fy;
  final int q;
  final DateTime end;
  final Map<String, double> values;
  final Set<String> derived; // berechnete Werte (Q4 = Jahr − Q1…Q3, Split-Anpassung)
  final Set<String> manual; // eigene Eingaben
  Period(this.fy, this.q, this.end, Map<String, double>? values, {Set<String>? derived, Set<String>? manual})
      : values = values ?? {},
        derived = derived ?? {},
        manual = manual ?? {};

  int get index => fy * 4 + (q == 0 ? 4 : q);
  String get label => q == 0 ? 'FY$fy' : 'Q$q FY$fy';
  String get shortLabel => q == 0 ? "'${(fy % 100).toString().padLeft(2, '0')}" : 'Q$q/${(fy % 100).toString().padLeft(2, '0')}';

  double? operator [](String key) {
    if (key == 'fcf') {
      final o = values['ocf'], c = values['capex'];
      return o == null ? null : o - (c ?? 0);
    }
    return values[key];
  }

  Map<String, dynamic> toJson() => {
        'fy': fy,
        'q': q,
        'end': isoDay(end),
        'values': values,
        if (derived.isNotEmpty) 'derived': derived.toList(),
        if (manual.isNotEmpty) 'manual': manual.toList(),
      };
  static Period fromJson(Map<String, dynamic> j) => Period(
        (j['fy'] as num).toInt(),
        (j['q'] as num?)?.toInt() ?? 0,
        parseDay(j['end'] as String),
        ((j['values'] as Map<String, dynamic>?) ?? {}).map((k, v) => MapEntry(k, (v as num).toDouble())),
        derived: ((j['derived'] as List<dynamic>?) ?? []).cast<String>().toSet(),
        manual: ((j['manual'] as List<dynamic>?) ?? []).cast<String>().toSet(),
      );
  Period copy() => Period(fy, q, end, Map.of(values), derived: Set.of(derived), manual: Set.of(manual));
}

/// Geschäftszahlen einer Firma (SEC, ESEF oder nur eigene Werte).
class CompanyFacts {
  final String source; // SEC, ESEF, MANUELL
  final String id; // US-Kürzel bzw. LEI
  final String name;
  final String currency;
  final int fyEndMonth; // Monat, in dem das Geschäftsjahr endet (1 … 12)
  final List<Period> years; // aufsteigend
  final List<Period> quarters; // aufsteigend
  final DateTime fetchedAt;
  final List<String> notes; // Hinweise, z. B. erkannte Aktiensplits
  CompanyFacts(this.source, this.id, this.name, this.currency, this.fyEndMonth, this.years, this.quarters,
      this.fetchedAt,
      [List<String>? notes])
      : notes = notes ?? [];

  Map<String, dynamic> toJson() => {
        'source': source,
        'id': id,
        'name': name,
        'currency': currency,
        'fyEndMonth': fyEndMonth,
        'fetchedAt': fetchedAt.toIso8601String(),
        'years': years.map((p) => p.toJson()).toList(),
        'quarters': quarters.map((p) => p.toJson()).toList(),
        'notes': notes,
      };
  static CompanyFacts fromJson(Map<String, dynamic> j) => CompanyFacts(
        j['source'] as String? ?? 'SEC',
        j['id'] as String? ?? '',
        j['name'] as String? ?? '',
        j['currency'] as String? ?? 'USD',
        (j['fyEndMonth'] as num?)?.toInt() ?? 12,
        ((j['years'] as List<dynamic>?) ?? []).map((e) => Period.fromJson(e as Map<String, dynamic>)).toList(),
        ((j['quarters'] as List<dynamic>?) ?? []).map((e) => Period.fromJson(e as Map<String, dynamic>)).toList(),
        DateTime.tryParse(j['fetchedAt'] as String? ?? '') ?? DateTime(2000),
        ((j['notes'] as List<dynamic>?) ?? []).cast<String>(),
      );

  Period? get lastYear => years.isEmpty ? null : years.last;
  Period? get lastQuarter => quarters.isEmpty ? null : quarters.last;

  /// Letzter Periodenabschluss (Jahr oder Quartal).
  DateTime? get lastEnd {
    final a = lastYear?.end, b = lastQuarter?.end;
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }
}

/// Datum 10 Tage früher: Geschäftsjahre, die am letzten Samstag eines Monats oder in den ersten Tagen
/// des Folgemonats enden (z. B. 1. Oktober), werden so dem richtigen Monat zugeordnet.
DateTime _shift(DateTime d) => d.subtract(const Duration(days: 10));

/// Geschäftsjahr eines Periodenendes bei Jahresende im Monat [fyEndMonth]: Jahr, in dem dieses
/// Geschäftsjahr endet (NVIDIA: Quartal bis April 2025 → FY2026).
int fiscalYearOf(DateTime end, int fyEndMonth) {
  final s = _shift(end);
  return s.month > fyEndMonth ? s.year + 1 : s.year;
}

/// Quartal (1 … 4) eines Periodenendes im Geschäftsjahr.
int fiscalQuarterOf(DateTime end, int fyEndMonth) {
  final s = _shift(end);
  final m = ((s.month - fyEndMonth - 1) % 12 + 12) % 12; // 0 … 11 Monate seit Beginn des Geschäftsjahres
  return m ~/ 3 + 1;
}

// ====================================================================== Rohwerte → Zeiträume

/// Ein Rohwert aus SEC oder ESEF.
class RawFact {
  final String key;
  final DateTime? start; // null = Stichtag
  final DateTime end;
  final double value;
  final String filed; // ISO-Datum der Einreichung (jüngste gewinnt)
  final int rank; // Reihenfolge des Begriffs in der Liste (0 = bevorzugt)
  const RawFact(this.key, this.start, this.end, this.value, this.filed, [this.rank = 0]);
  int get days => start == null ? 0 : end.difference(start!).inDays;
}

bool _annual(RawFact f) => f.start != null && f.days >= 340 && f.days <= 390;
bool _quarter(RawFact f) => f.start != null && f.days >= 80 && f.days <= 100;

/// Rohwerte zu Geschäftsjahren und Quartalen zusammenführen.
/// Je Zeitraum und Kennzahl gewinnt der bevorzugte Begriff, darin die jüngste Einreichung.
/// Q4-Zeitraumgrößen = Jahr − Q1 − Q2 − Q3; Stichtagsgrößen gehören zum Zeitraum, dessen Ende am
/// Stichtag liegt (±7 Tage) oder bis zu 100 Tage davor (Deckblatt-Angaben nach dem Abschluss).
CompanyFacts buildFacts(String source, String id, String name, String currency, List<RawFact> raw,
    {int maxYears = 10, DateTime? now}) {
  // Geschäftsjahresende: Monat des jüngsten Jahreszeitraums
  final annuals = raw.where(_annual).toList()..sort((a, b) => a.end.compareTo(b.end));
  final fyEnd = annuals.isEmpty ? 12 : _shift(annuals.last.end).month;

  final years = <int, Period>{};
  final quarters = <int, Period>{};
  final pick = <String, (int, String)>{}; // Periodenschlüssel|Kennzahl → (Rang, Einreichung)
  void put(Map<int, Period> into, int k, int fy, int q, DateTime end, RawFact f) {
    final p = into.putIfAbsent(k, () => Period(fy, q, end, {}));
    final pk = '${q == 0 ? 'Y' : 'Q'}$k|${f.key}';
    final prev = pick[pk];
    if (prev != null) {
      if (prev.$1 < f.rank) return;
      if (prev.$1 == f.rank && prev.$2.compareTo(f.filed) >= 0) return;
    }
    pick[pk] = (f.rank, f.filed);
    p.values[f.key] = f.value;
  }

  for (final f in raw) {
    if (instantKeys.contains(f.key) || f.start == null) continue;
    final fy = fiscalYearOf(f.end, fyEnd);
    if (_annual(f)) {
      put(years, fy, fy, 0, f.end, f);
    } else if (_quarter(f)) {
      final q = fiscalQuarterOf(f.end, fyEnd);
      put(quarters, fy * 4 + q, fy, q, f.end, f);
    }
  }
  // Q4 ableiten
  for (final y in years.values) {
    final q1 = quarters[y.fy * 4 + 1], q2 = quarters[y.fy * 4 + 2], q3 = quarters[y.fy * 4 + 3];
    if (q1 == null || q2 == null || q3 == null) continue;
    final q4 = quarters.putIfAbsent(y.fy * 4 + 4, () => Period(y.fy, 4, y.end, {}));
    for (final e in y.values.entries) {
      if (perShareKeys.contains(e.key) || instantKeys.contains(e.key) || e.key == 'shares') continue;
      if (q4.values.containsKey(e.key)) continue;
      final a = q1.values[e.key], b = q2.values[e.key], c = q3.values[e.key];
      if (a == null || b == null || c == null) continue;
      q4.values[e.key] = e.value - a - b - c;
      q4.derived.add(e.key);
    }
    if (q4.values.isEmpty) quarters.remove(y.fy * 4 + 4);
  }
  // Stichtagsgrößen zuordnen
  final allPeriods = [...years.values, ...quarters.values];
  final instPick = <String, (int, int, String)>{}; // Periode|Kennzahl → (Rang, Abstand, Einreichung)
  for (final f in raw) {
    if (!instantKeys.contains(f.key) || f.start != null) continue;
    for (final p in allPeriods) {
      final diff = f.end.difference(p.end).inDays;
      final exact = diff.abs() <= 7;
      final cover = f.key == 'sharesOut' && diff > 7 && diff <= 100;
      if (!exact && !cover) continue;
      final pk = '${p.q}|${p.fy}|${f.key}';
      final prev = instPick[pk];
      final dist = diff.abs();
      if (prev != null) {
        if (prev.$1 < f.rank) continue;
        if (prev.$1 == f.rank && prev.$2 < dist) continue;
        if (prev.$1 == f.rank && prev.$2 == dist && prev.$3.compareTo(f.filed) >= 0) continue;
      }
      instPick[pk] = (f.rank, dist, f.filed);
      p.values[f.key] = f.value;
    }
  }
  var ys = years.values.where((p) => p.values.containsKey('revenue') || p.values.containsKey('netIncome')).toList()
    ..sort((a, b) => a.end.compareTo(b.end));
  if (maxYears > 0 && ys.length > maxYears) ys = ys.sublist(ys.length - maxYears);
  final firstFy = ys.isEmpty ? 0 : ys.first.fy;
  final qs = quarters.values.where((p) => p.fy >= firstFy && p.values.isNotEmpty).toList()
    ..sort((a, b) => a.index.compareTo(b.index));
  final facts = CompanyFacts(source, id, name, currency, fyEnd, ys, qs, now ?? DateTime.now());
  adjustSplits(facts);
  return facts;
}

/// Aktiensplits erkennen: springt die Aktienzahl zwischen zwei Zeiträumen um einen ganzzahligen Faktor
/// (mind. 1,8), werden ältere Werte je Aktie geteilt und Aktienzahlen vervielfacht. Neuere Berichte
/// enthalten die Vorjahre meist schon angepasst – dann gibt es keinen Sprung und nichts ändert sich.
void adjustSplits(CompanyFacts f) {
  for (final list in [f.years, f.quarters]) {
    for (final key in ['shares', 'sharesOut']) {
      for (var i = list.length - 1; i > 0; i--) {
        final a = list[i - 1].values[key], b = list[i].values[key];
        if (a == null || b == null || a <= 0) continue;
        final r = b / a;
        final k = r.roundToDouble();
        if (r < 1.8 || (r - k).abs() > 0.12 * k) continue;
        for (var j = 0; j < i; j++) {
          final p = list[j];
          for (final s in ['shares', 'sharesOut']) {
            if (p.values[s] != null) p.values[s] = p.values[s]! * k;
          }
          for (final s in perShareKeys) {
            if (p.values[s] != null) p.values[s] = p.values[s]! / k;
          }
          p.derived.add('split');
        }
        final note = 'Aktiensplit ${k.toStringAsFixed(0)}:1 vor ${list[i].label} erkannt – ältere Werte angepasst';
        if (!f.notes.contains(note)) f.notes.add(note);
      }
    }
  }
}

// ====================================================================== SEC

/// SEC companyfacts → Rohwerte (US-GAAP und dei).
List<RawFact> secRawFacts(Map<String, dynamic> j) {
  final facts = (j['facts'] as Map<String, dynamic>?) ?? {};
  final out = <RawFact>[];
  void read(Map<String, dynamic> ns, Map<String, List<String>> concepts) {
    for (final e in concepts.entries) {
      for (var rank = 0; rank < e.value.length; rank++) {
        final c = ns[e.value[rank]] as Map<String, dynamic>?;
        if (c == null) continue;
        final units = c['units'] as Map<String, dynamic>? ?? {};
        for (final u in units.entries) {
          for (final f in (u.value as List<dynamic>).cast<Map<String, dynamic>>()) {
            final end = DateTime.tryParse(f['end'] as String? ?? '');
            final v = f['val'];
            if (end == null || v is! num) continue;
            final s = f['start'] as String?;
            out.add(RawFact(e.key, s == null ? null : DateTime.tryParse(s), DateTime.utc(end.year, end.month, end.day),
                v.toDouble(), f['filed'] as String? ?? '', rank));
          }
        }
      }
    }
  }

  read((facts['us-gaap'] as Map<String, dynamic>?) ?? {}, usGaapConcepts);
  read((facts['dei'] as Map<String, dynamic>?) ?? {}, deiConcepts);
  // Startdaten ohne Zeitzone normalisieren
  return [
    for (final f in out)
      RawFact(f.key, f.start == null ? null : DateTime.utc(f.start!.year, f.start!.month, f.start!.day), f.end, f.value,
          f.filed, f.rank)
  ];
}

/// Währung der Umsatzangaben (USD, bei ausländischen Firmen ggf. andere).
String secCurrency(Map<String, dynamic> j) {
  final gaap = ((j['facts'] as Map<String, dynamic>?) ?? {})['us-gaap'] as Map<String, dynamic>? ?? {};
  for (final c in usGaapConcepts['revenue']!) {
    final units = (gaap[c] as Map<String, dynamic>?)?['units'] as Map<String, dynamic>?;
    if (units == null) continue;
    for (final k in units.keys) {
      if (k.length == 3) return k;
    }
  }
  return 'USD';
}

CompanyFacts parseSecCompanyFacts(String body, String ticker, {int maxYears = 10, DateTime? now}) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  return buildFacts('SEC', ticker, j['entityName'] as String? ?? ticker, secCurrency(j), secRawFacts(j),
      maxYears: maxYears, now: now);
}

/// Ein Bericht (10-K, 10-Q, 8-K, ESEF-Jahresbericht oder eigener Eintrag).
class Filing {
  final String form; // 10-K, 10-Q, 8-K, 20-F, ESEF, EIGEN …
  final DateTime filed;
  final DateTime? period;
  final String url;
  final String description;
  final String items; // 8-K: Punkte, z. B. "2.02,9.01"
  const Filing(this.form, this.filed, this.period, this.url, this.description, [this.items = '']);

  bool get annual => form.startsWith('10-K') || form.startsWith('20-F') || form.startsWith('40-F') || form == 'ESEF';
  bool get quarterly => form.startsWith('10-Q') || form.startsWith('6-K');
  bool get event => form.startsWith('8-K');

  Map<String, dynamic> toJson() => {
        'form': form,
        'filed': isoDay(filed),
        if (period != null) 'period': isoDay(period!),
        'url': url,
        'description': description,
        if (items.isNotEmpty) 'items': items,
      };
  static Filing fromJson(Map<String, dynamic> j) => Filing(
        j['form'] as String? ?? '',
        parseDay(j['filed'] as String),
        j['period'] == null ? null : parseDay(j['period'] as String),
        j['url'] as String? ?? '',
        j['description'] as String? ?? '',
        j['items'] as String? ?? '',
      );
}

/// Bedeutung der häufigsten 8-K-Punkte.
const form8kItems = {
  '1.01': 'Wesentlicher Vertrag',
  '1.03': 'Insolvenz',
  '2.01': 'Kauf/Verkauf von Vermögen',
  '2.02': 'Geschäftszahlen',
  '2.03': 'Neue Verbindlichkeit',
  '2.05': 'Restrukturierung',
  '2.06': 'Wertminderung',
  '3.01': 'Börsennotierung',
  '4.01': 'Wechsel des Prüfers',
  '5.02': 'Wechsel in Vorstand/Aufsichtsrat',
  '5.03': 'Satzungsänderung',
  '5.07': 'Hauptversammlung',
  '7.01': 'Mitteilung (Reg FD)',
  '8.01': 'Sonstige Ereignisse',
  '9.01': 'Anlagen',
};

String describe8k(String items) {
  final parts = [
    for (final i in items.split(',').map((s) => s.trim()))
      if (i.isNotEmpty && i != '9.01') form8kItems[i] ?? 'Punkt $i'
  ];
  return parts.isEmpty ? 'Meldung' : parts.join(', ');
}

/// Profilangaben aus SEC submissions.
class SecProfile {
  final String name, sic, sicDescription, fiscalYearEnd, website, stateOfIncorporation;
  final List<String> tickers, exchanges;
  const SecProfile(this.name, this.sic, this.sicDescription, this.fiscalYearEnd, this.website,
      this.stateOfIncorporation, this.tickers, this.exchanges);
  Map<String, dynamic> toJson() => {
        'name': name,
        'sic': sic,
        'sicDescription': sicDescription,
        'fiscalYearEnd': fiscalYearEnd,
        'website': website,
        'state': stateOfIncorporation,
        'tickers': tickers,
        'exchanges': exchanges,
      };
  static SecProfile fromJson(Map<String, dynamic> j) => SecProfile(
        j['name'] as String? ?? '',
        j['sic'] as String? ?? '',
        j['sicDescription'] as String? ?? '',
        j['fiscalYearEnd'] as String? ?? '',
        j['website'] as String? ?? '',
        j['state'] as String? ?? '',
        ((j['tickers'] as List<dynamic>?) ?? []).cast<String>(),
        ((j['exchanges'] as List<dynamic>?) ?? []).cast<String>(),
      );
}

const _secForms = {'10-K', '10-K/A', '10-Q', '10-Q/A', '8-K', '8-K/A', '20-F', '20-F/A', '40-F', '6-K'};

/// Ein Block „filings“ aus submissions (recent oder Zusatzdatei) → Berichte.
List<Filing> parseSecFilingBlock(Map<String, dynamic> b, int cik) {
  List<dynamic> col(String k) => (b[k] as List<dynamic>?) ?? const [];
  final acc = col('accessionNumber'), date = col('filingDate'), rep = col('reportDate'), form = col('form');
  final doc = col('primaryDocument'), desc = col('primaryDocDescription'), items = col('items');
  final out = <Filing>[];
  for (var i = 0; i < acc.length && i < form.length && i < date.length; i++) {
    final f = '${form[i]}';
    if (!_secForms.contains(f)) continue;
    final filed = DateTime.tryParse('${date[i]}');
    if (filed == null) continue;
    final a = '${acc[i]}'.replaceAll('-', '');
    final d = i < doc.length ? '${doc[i]}' : '';
    final url = d.isEmpty
        ? 'https://www.sec.gov/cgi-bin/browse-edgar?action=getcompany&CIK=$cik&type=$f'
        : 'https://www.sec.gov/Archives/edgar/data/$cik/$a/$d';
    final r = i < rep.length ? DateTime.tryParse('${rep[i]}') : null;
    out.add(Filing(f, DateTime.utc(filed.year, filed.month, filed.day), r == null ? null : DateTime.utc(r.year, r.month, r.day),
        url, i < desc.length ? '${desc[i]}' : '', i < items.length ? '${items[i]}' : ''));
  }
  return out;
}

/// submissions-JSON → Profil, Berichte (neueste zuerst) und Namen weiterer Dateien mit älteren Berichten.
(SecProfile, List<Filing>, List<String>) parseSecSubmissions(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final cik = int.tryParse('${j['cik']}') ?? 0;
  final filings = (j['filings'] as Map<String, dynamic>?) ?? {};
  final list = parseSecFilingBlock((filings['recent'] as Map<String, dynamic>?) ?? {}, cik);
  final files = [
    for (final f in ((filings['files'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>()) '${f['name']}'
  ];
  final p = SecProfile(
    j['name'] as String? ?? '',
    '${j['sic'] ?? ''}',
    j['sicDescription'] as String? ?? '',
    j['fiscalYearEnd'] as String? ?? '',
    j['website'] as String? ?? '',
    j['stateOfIncorporation'] as String? ?? '',
    ((j['tickers'] as List<dynamic>?) ?? []).map((e) => '$e').toList(),
    ((j['exchanges'] as List<dynamic>?) ?? []).map((e) => '$e').toList(),
  );
  list.sort((a, b) => b.filed.compareTo(a.filed));
  return (p, list, files);
}

// ====================================================================== ESEF (EU)

/// GLEIF lei-records → erste LEI und Name.
(String, String)? parseGleif(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final data = (j['data'] as List<dynamic>?) ?? [];
  if (data.isEmpty) return null;
  final d = data.first as Map<String, dynamic>;
  final lei = d['id'] as String? ?? ((d['attributes'] as Map<String, dynamic>?)?['lei'] as String? ?? '');
  final name = (((d['attributes'] as Map<String, dynamic>?)?['entity'] as Map<String, dynamic>?)?['legalName']
          as Map<String, dynamic>?)?['name'] as String? ??
      '';
  return lei.isEmpty ? null : (lei, name);
}

/// Ein Eintrag auf filings.xbrl.org.
class EsefFiling {
  final DateTime? periodEnd;
  final String jsonUrl, viewerUrl, packageUrl, country, processed;
  const EsefFiling(this.periodEnd, this.jsonUrl, this.viewerUrl, this.packageUrl, this.country, this.processed);
}

String _abs(String u) => u.isEmpty || u.startsWith('http') ? u : 'https://filings.xbrl.org${u.startsWith('/') ? '' : '/'}$u';

/// filings.xbrl.org /api/filings (JSON:API) → Einträge, neueste Periode zuerst.
List<EsefFiling> parseEsefFilings(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final out = <EsefFiling>[];
  for (final d in ((j['data'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>()) {
    final a = (d['attributes'] as Map<String, dynamic>?) ?? {};
    final pe = DateTime.tryParse('${a['period_end'] ?? ''}');
    out.add(EsefFiling(
      pe == null ? null : DateTime.utc(pe.year, pe.month, pe.day),
      _abs('${a['json_url'] ?? ''}'),
      _abs('${a['viewer_url'] ?? ''}'),
      _abs('${a['package_url'] ?? ''}'),
      '${a['country'] ?? ''}',
      '${a['processed'] ?? ''}',
    ));
  }
  out.sort((a, b) => (b.periodEnd ?? DateTime(1900)).compareTo(a.periodEnd ?? DateTime(1900)));
  return out;
}

/// Je Periodenende nur ein Bericht (mehrere Sprachfassungen): der zuletzt verarbeitete mit JSON.
List<EsefFiling> uniqueEsef(List<EsefFiling> fs) {
  final by = <String, EsefFiling>{};
  for (final f in fs) {
    if (f.jsonUrl.isEmpty || f.periodEnd == null) continue;
    final k = isoDay(f.periodEnd!);
    final prev = by[k];
    if (prev == null || prev.processed.compareTo(f.processed) < 0) by[k] = f;
  }
  return by.values.toList()..sort((a, b) => b.periodEnd!.compareTo(a.periodEnd!));
}

/// OIM-Zeitpunkt → Kalendertag. „2024-01-01T00:00:00“ als Ende bedeutet Ende des 31.12.2023.
DateTime? _oimDay(String s, {bool isEnd = false}) {
  final d = DateTime.tryParse(s.trim());
  if (d == null) return null;
  var day = DateTime.utc(d.year, d.month, d.day);
  final midnight = d.hour == 0 && d.minute == 0 && d.second == 0;
  if (isEnd && midnight && s.contains('T')) day = day.subtract(const Duration(days: 1));
  return day;
}

/// xBRL-JSON (ESEF) → Rohwerte. Nur Werte ohne zusätzliche Dimensionen (Konzernzahlen, keine Segmente).
List<RawFact> parseXbrlJson(String body, {String filed = ''}) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final facts = (j['facts'] as Map<String, dynamic>?) ?? {};
  final byConcept = <String, (String, int)>{};
  for (final e in ifrsConcepts.entries) {
    for (var i = 0; i < e.value.length; i++) {
      byConcept[e.value[i]] = (e.key, i);
    }
  }
  const plain = {'concept', 'entity', 'period', 'unit', 'language'};
  final out = <RawFact>[];
  for (final f in facts.values.cast<Map<String, dynamic>>()) {
    final dims = (f['dimensions'] as Map<String, dynamic>?) ?? {};
    final hit = byConcept[dims['concept']];
    if (hit == null) continue;
    if (dims.keys.any((k) => !plain.contains(k))) continue;
    final v = double.tryParse('${f['value']}');
    final period = '${dims['period'] ?? ''}';
    if (v == null || period.isEmpty) continue;
    DateTime? start, end;
    if (period.contains('/')) {
      final p = period.split('/');
      start = _oimDay(p[0]);
      end = _oimDay(p[1], isEnd: true);
    } else {
      end = _oimDay(period, isEnd: true);
    }
    if (end == null) continue;
    out.add(RawFact(hit.$1, start, end, v, filed, hit.$2));
  }
  return out;
}

/// Währung der Umsatzangaben im xBRL-JSON (iso4217:EUR → EUR).
String xbrlCurrency(String body) {
  final m = RegExp(r'iso4217:([A-Z]{3})').firstMatch(body);
  return m?.group(1) ?? 'EUR';
}

// ====================================================================== Profil (Wikipedia)

class WikiProfile {
  final String title, extract, url, lang;
  const WikiProfile(this.title, this.extract, this.url, this.lang);
  Map<String, dynamic> toJson() => {'title': title, 'extract': extract, 'url': url, 'lang': lang};
  static WikiProfile fromJson(Map<String, dynamic> j) => WikiProfile(
      j['title'] as String? ?? '', j['extract'] as String? ?? '', j['url'] as String? ?? '', j['lang'] as String? ?? 'de');
}

/// Wikipedia-Suche (action=query&list=search) → erster Artikeltitel.
String? parseWikiSearch(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final s = ((j['query'] as Map<String, dynamic>?)?['search'] as List<dynamic>?) ?? [];
  if (s.isEmpty) return null;
  return (s.first as Map<String, dynamic>)['title'] as String?;
}

/// Wikipedia REST page/summary → Einleitung.
WikiProfile? parseWikiSummary(String body, String lang) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final ex = j['extract'] as String? ?? '';
  if (ex.isEmpty || j['type'] == 'disambiguation') return null;
  final url = (((j['content_urls'] as Map<String, dynamic>?)?['desktop'] as Map<String, dynamic>?)?['page'] as String?) ??
      'https://$lang.wikipedia.org/wiki/${Uri.encodeComponent((j['title'] as String? ?? '').replaceAll(' ', '_'))}';
  return WikiProfile(j['title'] as String? ?? '', ex, url, lang);
}

/// Suchbegriff für Wikipedia: Rechtsform am Ende weglassen („NVIDIA Corp“ → „NVIDIA“).
String wikiQueryName(String name) {
  var s = name.trim();
  final forms = RegExp(
      r'[,\s]+(inc\.?|incorporated|corp\.?|corporation|co\.?|company|ltd\.?|limited|plc|ag|se|sa|s\.a\.|nv|n\.v\.|gmbh|kgaa|holding|holdings|group)$',
      caseSensitive: false);
  for (var i = 0; i < 3; i++) {
    final n = s.replaceAll(forms, '').trim();
    if (n == s) break;
    s = n;
  }
  return s.isEmpty ? name : s;
}

// ====================================================================== Kennzahlen

/// Letzte vier zusammenhängende Quartale mit Wert (Summe), sonst letztes Geschäftsjahr.
/// Liefert Wert und Stand (Ende des letzten Zeitraums).
(double, DateTime)? ttm(CompanyFacts f, String key, {DateTime? asOf}) {
  bool usable(Period p) => asOf == null || !p.end.isAfter(asOf);
  final qs = [for (final p in f.quarters) if (usable(p) && p[key] != null) p];
  if (qs.length >= 4) {
    final last4 = qs.sublist(qs.length - 4);
    var ok = true;
    for (var i = 1; i < 4; i++) {
      if (last4[i].index - last4[i - 1].index != 1) ok = false;
    }
    if (ok) {
      final y = [for (final p in f.years) if (usable(p) && p[key] != null) p];
      // Ist das Geschäftsjahr jünger als die Quartale, gilt das Jahr.
      if (y.isEmpty || !y.last.end.isAfter(last4.last.end)) {
        return (last4.fold<double>(0, (a, p) => a + p[key]!), last4.last.end);
      }
    }
  }
  final y = [for (final p in f.years) if (usable(p) && p[key] != null) p];
  if (y.isEmpty) return null;
  return (y.last[key]!, y.last.end);
}

/// Jüngster Stichtagswert (Quartal oder Jahr).
(double, DateTime)? latest(CompanyFacts f, String key, {DateTime? asOf}) {
  (double, DateTime)? best;
  for (final p in [...f.years, ...f.quarters]) {
    final v = p[key];
    if (v == null || (asOf != null && p.end.isAfter(asOf))) continue;
    if (best == null || p.end.isAfter(best.$2)) best = (v, p.end);
  }
  return best;
}

/// Wachstum p. a. über [years] Geschäftsjahre (beide Werte positiv), sonst null.
double? cagr(CompanyFacts f, String key, int years) {
  final ys = [for (final p in f.years) if (p[key] != null) p];
  if (ys.length < years + 1) return null;
  final a = ys[ys.length - 1 - years][key]!, b = ys.last[key]!;
  if (a <= 0 || b <= 0) return null;
  return pow(b / a, 1 / years).toDouble() - 1;
}

/// Veränderung zum Vorjahr (Geschäftsjahr).
double? yoy(CompanyFacts f, String key) {
  final ys = [for (final p in f.years) if (p[key] != null) p];
  if (ys.length < 2) return null;
  final a = ys[ys.length - 2][key]!, b = ys.last[key]!;
  return a == 0 ? null : b / a.abs() - 1;
}

double? _div(double? a, double? b) => a == null || b == null || b == 0 ? null : a / b;

/// Kennzahlen am Tag [t] mit Kurs [price] in der Berichtswährung.
class CompanyMetrics {
  final double? price, sharesOut, marketCap, epsTtm, pe, ps, pb, fcfTtm, fcfYield, dpsTtm, divYield, payout;
  final double? roe, opMargin, netMargin, revenueTtm, netIncomeTtm, ev, evEbit, equityRatio, netCash;
  final double? revCagr3, revCagr5, epsCagr5, revYoy, sharesChange1y;
  final DateTime? asOf;
  const CompanyMetrics({
    this.price,
    this.sharesOut,
    this.marketCap,
    this.epsTtm,
    this.pe,
    this.ps,
    this.pb,
    this.fcfTtm,
    this.fcfYield,
    this.dpsTtm,
    this.divYield,
    this.payout,
    this.roe,
    this.opMargin,
    this.netMargin,
    this.revenueTtm,
    this.netIncomeTtm,
    this.ev,
    this.evEbit,
    this.equityRatio,
    this.netCash,
    this.revCagr3,
    this.revCagr5,
    this.epsCagr5,
    this.revYoy,
    this.sharesChange1y,
    this.asOf,
  });
}

CompanyMetrics companyMetrics(CompanyFacts f, double? price, {DateTime? asOf}) {
  final shares = latest(f, 'sharesOut', asOf: asOf)?.$1 ?? latest(f, 'shares', asOf: asOf)?.$1;
  final mcap = price == null || shares == null ? null : price * shares;
  final eps = ttm(f, 'eps', asOf: asOf);
  final rev = ttm(f, 'revenue', asOf: asOf);
  final ni = ttm(f, 'netIncome', asOf: asOf);
  final op = ttm(f, 'opIncome', asOf: asOf);
  final ocf = ttm(f, 'ocf', asOf: asOf);
  final capex = ttm(f, 'capex', asOf: asOf);
  final dps = ttm(f, 'dps', asOf: asOf);
  final eq = latest(f, 'equity', asOf: asOf)?.$1;
  final assets = latest(f, 'assets', asOf: asOf)?.$1;
  final cash = latest(f, 'cash', asOf: asOf)?.$1;
  final debt = latest(f, 'debt', asOf: asOf)?.$1;
  final fcf = ocf == null ? null : ocf.$1 - (capex?.$1 ?? 0);
  final ev = mcap == null ? null : mcap + (debt ?? 0) - (cash ?? 0);
  // Aktienzahl vor einem Jahr (gleiche Kennzahl wie heute)
  double? sh1;
  final key = latest(f, 'sharesOut', asOf: asOf) != null ? 'sharesOut' : 'shares';
  final now = latest(f, key, asOf: asOf);
  if (now != null) {
    final before = latest(f, key, asOf: now.$2.subtract(const Duration(days: 330)));
    if (before != null && before.$1 > 0 && now.$2.difference(before.$2).inDays <= 400) sh1 = now.$1 / before.$1 - 1;
  }
  return CompanyMetrics(
    price: price,
    sharesOut: shares,
    marketCap: mcap,
    epsTtm: eps?.$1,
    pe: price == null || eps == null || eps.$1 <= 0 ? null : price / eps.$1,
    ps: _div(mcap, rev?.$1),
    pb: eq == null || eq <= 0 ? null : _div(mcap, eq),
    fcfTtm: fcf,
    fcfYield: _div(fcf, mcap),
    dpsTtm: dps?.$1,
    divYield: _div(dps?.$1, price),
    payout: eps == null || eps.$1 <= 0 ? null : _div(dps?.$1, eps.$1),
    roe: eq == null || eq <= 0 ? null : _div(ni?.$1, eq),
    opMargin: _div(op?.$1, rev?.$1),
    netMargin: _div(ni?.$1, rev?.$1),
    revenueTtm: rev?.$1,
    netIncomeTtm: ni?.$1,
    ev: ev,
    evEbit: op == null || op.$1 <= 0 ? null : _div(ev, op.$1),
    equityRatio: _div(eq, assets),
    netCash: cash == null ? null : cash - (debt ?? 0),
    revCagr3: cagr(f, 'revenue', 3),
    revCagr5: cagr(f, 'revenue', 5),
    epsCagr5: cagr(f, 'eps', 5),
    revYoy: yoy(f, 'revenue'),
    sharesChange1y: sh1,
    asOf: rev?.$2 ?? ni?.$2,
  );
}

/// KGV je Tag (Kurs ÷ EPS der letzten vier Quartale bis zu diesem Tag); nur bei positivem Gewinn.
/// Ein Zeitraum zählt ab seinem Ende (die Veröffentlichung folgt einige Wochen später).
List<PricePoint> peHistory(CompanyFacts f, List<PricePoint> prices) {
  final ends = {for (final p in [...f.years, ...f.quarters]) p.end}.toList()..sort();
  final epsAt = <(DateTime, double?)>[for (final e in ends) (e, ttm(f, 'eps', asOf: e)?.$1)];
  final out = <PricePoint>[];
  var k = -1;
  for (final p in prices) {
    while (k + 1 < epsAt.length && !epsAt[k + 1].$1.isAfter(p.date)) {
      k++;
    }
    if (k < 0) continue;
    final eps = epsAt[k].$2;
    if (eps != null && eps > 0) out.add(PricePoint(p.date, p.value / eps));
  }
  return out;
}

double? meanOf(Iterable<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;

// ====================================================================== Ampel

class RatingItem {
  final String key, label;
  final String level; // G, Y, R, N (keine Daten / neutral)
  final String text;
  const RatingItem(this.key, this.label, this.level, this.text);
}

String _pct(double v) => '${(v * 100).toStringAsFixed(v.abs() < 0.1 ? 1 : 0).replaceAll('.', ',')} %';
String _num(double v, [int d = 1]) => v.toStringAsFixed(d).replaceAll('.', ',');

/// Gesamtbewertung nach Standardregeln (siehe Wiki „Ampel Firmenbewertung“). Keine Anlageberatung.
List<RatingItem> companyRating(CompanyMetrics m, {double? peMean5, List<double> closes = const []}) {
  final out = <RatingItem>[];
  // Wachstum: Umsatz p. a. über 5 (sonst 3) Jahre
  final g = m.revCagr5 ?? m.revCagr3;
  out.add(g == null
      ? const RatingItem('growth', 'Wachstum', 'N', 'zu wenige Jahre')
      : RatingItem('growth', 'Wachstum', g >= 0.10 ? 'G' : (g >= 0 ? 'Y' : 'R'),
          'Umsatz ${m.revCagr5 != null ? '5' : '3'} J ${_pct(g)} p. a.${m.epsCagr5 == null ? '' : ', EPS 5 J ${_pct(m.epsCagr5!)} p. a.'}'));
  // Profitabilität: Nettomarge TTM
  final nm = m.netMargin;
  out.add(nm == null
      ? const RatingItem('profit', 'Profitabilität', 'N', 'keine Umsatz-/Gewinnzahlen')
      : RatingItem('profit', 'Profitabilität', nm >= 0.10 ? 'G' : (nm >= 0 ? 'Y' : 'R'),
          'Nettomarge ${_pct(nm)}${m.roe == null ? '' : ', ROE ${_pct(m.roe!)}'}'));
  // Bewertung: KGV gegen eigenes 5-Jahres-Mittel, sonst feste Grenzen
  final pe = m.pe;
  if (pe == null) {
    out.add(RatingItem('valuation', 'Bewertung', m.epsTtm != null && m.epsTtm! <= 0 ? 'R' : 'N',
        m.epsTtm != null && m.epsTtm! <= 0 ? 'Verlust – kein KGV' : 'kein KGV'));
  } else if (peMean5 != null && peMean5 > 0) {
    final r = pe / peMean5 - 1;
    out.add(RatingItem('valuation', 'Bewertung', r <= 0.20 ? 'G' : (r <= 0.50 ? 'Y' : 'R'),
        'KGV ${_num(pe)} zu 5-J-Mittel ${_num(peMean5)} (${r >= 0 ? '+' : ''}${_pct(r)})'));
  } else {
    out.add(RatingItem('valuation', 'Bewertung', pe <= 15 ? 'G' : (pe <= 30 ? 'Y' : 'R'), 'KGV ${_num(pe)} (ohne 5-J-Verlauf)'));
  }
  // Bilanz: Eigenkapitalquote
  final er = m.equityRatio;
  out.add(er == null
      ? const RatingItem('balance', 'Bilanz', 'N', 'keine Bilanzzahlen')
      : RatingItem('balance', 'Bilanz', er >= 0.40 ? 'G' : (er >= 0.20 ? 'Y' : 'R'),
          'Eigenkapitalquote ${_pct(er)}${m.netCash == null ? '' : ', ${m.netCash! >= 0 ? 'Nettoliquidität' : 'Nettoverschuldung'}'}'));
  // Dividende
  final dy = m.divYield, po = m.payout;
  if (dy == null || dy <= 0) {
    out.add(const RatingItem('dividend', 'Dividende', 'N', 'keine Dividende'));
  } else {
    final lvl = po != null && po > 1.0 ? 'R' : (dy >= 0.02 ? 'G' : 'Y');
    out.add(RatingItem('dividend', 'Dividende', lvl, 'Rendite ${_pct(dy)}${po == null ? '' : ', Ausschüttung ${_pct(po)} des Gewinns'}'));
  }
  // Trend: Kurs zur 200-Tage-Linie, RSI
  if (closes.length < 200) {
    out.add(const RatingItem('trend', 'Trend (Chart)', 'N', 'unter 200 Kurstage'));
  } else {
    final s = sma(closes, 200).last;
    final r = rsi(closes).last;
    final above = s != null && closes.last >= s;
    var lvl = above ? 'G' : 'R';
    if (above && r != null && r > 70) lvl = 'Y';
    if (!above && r != null && r < 30) lvl = 'Y';
    out.add(RatingItem('trend', 'Trend (Chart)', lvl,
        '${above ? 'über' : 'unter'} 200-Tage-Linie${r == null ? '' : ', RSI ${r.toStringAsFixed(0)}'}'));
  }
  return out;
}

// ====================================================================== Chartebenen

/// Fibonacci-Stufen aus Hoch und Tief im Ausschnitt. Aufwärts (Tief vor Hoch): Rücksetzer vom Hoch aus,
/// abwärts: Erholung vom Tief aus.
class FibLevels {
  final int hiIndex, loIndex;
  final double hi, lo;
  final List<(double, double)> levels; // (Anteil, Kurs)
  const FibLevels(this.hiIndex, this.loIndex, this.hi, this.lo, this.levels);
  bool get up => loIndex < hiIndex;
  int get fromIndex => max(hiIndex, loIndex);
}

const fibRatios = [0.236, 0.382, 0.5, 0.618, 0.786];

FibLevels? fibonacci(List<double?> values) {
  var hi = -double.infinity, lo = double.infinity;
  var hiI = -1, loI = -1;
  for (var i = 0; i < values.length; i++) {
    final v = values[i];
    if (v == null || !v.isFinite) continue;
    if (v > hi) {
      hi = v;
      hiI = i;
    }
    if (v < lo) {
      lo = v;
      loI = i;
    }
  }
  if (hiI < 0 || loI < 0 || hi <= lo) return null;
  final up = loI < hiI;
  return FibLevels(hiI, loI, hi, lo, [
    for (final r in fibRatios) (r, up ? hi - (hi - lo) * r : lo + (hi - lo) * r),
  ]);
}

/// Stundenkerzen eines Handelstags zu Blöcken aus je [hours] Kerzen zusammenfassen (4-Stunden-Chart).
List<Candle> aggregateCandles(List<Candle> hourly, {int hours = 4}) {
  final out = <Candle>[];
  final byDay = <String, List<Candle>>{};
  final order = <String>[];
  for (final c in hourly) {
    final k = isoDay(c.date);
    if (!byDay.containsKey(k)) order.add(k);
    byDay.putIfAbsent(k, () => []).add(c);
  }
  for (final k in order) {
    final cs = byDay[k]!..sort((a, b) => a.date.compareTo(b.date));
    for (var i = 0; i < cs.length; i += hours) {
      final g = cs.sublist(i, min(i + hours, cs.length));
      out.add(Candle(g.first.date, g.first.open, g.map((c) => c.high).reduce(max), g.map((c) => c.low).reduce(min),
          g.last.close));
    }
  }
  return out;
}

/// Eigene Chartmarke je Wert (ab 0.10.0): Linie zwischen zwei Punkten, waagerechte Linie, Zone oder Text.
class ChartMark implements ChartMarkLike {
  String id;
  String instrumentId;
  String kind; // LINIE, WAAGERECHT, ZONE, TEXT
  DateTime d1;
  double v1;
  DateTime? d2;
  double? v2;
  String text;
  String color; // #RRGGBB
  ChartMark({
    required this.id,
    required this.instrumentId,
    required this.kind,
    required this.d1,
    required this.v1,
    this.d2,
    this.v2,
    this.text = '',
    this.color = '#F2B35B',
  });

  @override
  DateTime get start => d1;
  @override
  DateTime? get end => d2;

  Map<String, dynamic> toJson() => {
        'id': id,
        'instrumentId': instrumentId,
        'kind': kind,
        'd1': isoDay(d1),
        'v1': v1,
        if (d2 != null) 'd2': isoDay(d2!),
        if (v2 != null) 'v2': v2,
        'text': text,
        'color': color,
      };
  static ChartMark fromJson(Map<String, dynamic> j) => ChartMark(
        id: j['id'] as String,
        instrumentId: j['instrumentId'] as String? ?? '',
        kind: j['kind'] as String? ?? 'TEXT',
        d1: parseDay(j['d1'] as String),
        v1: (j['v1'] as num).toDouble(),
        d2: j['d2'] == null ? null : parseDay(j['d2'] as String),
        v2: (j['v2'] as num?)?.toDouble(),
        text: j['text'] as String? ?? '',
        color: j['color'] as String? ?? '#F2B35B',
      );
}

const chartMarkKinds = {
  'LINIE': 'Linie (zwei Punkte)',
  'WAAGERECHT': 'Waagerechte Linie',
  'ZONE': 'Zone (Kursbereich)',
  'TEXT': 'Beschriftung (z. B. Welle 1–5, A–C)',
};

// ====================================================================== Eigene Angaben je Firma

/// Eigener Wert für eine Kennzahl in einem Zeitraum (q = 0 Jahr).
class ManualFact {
  int fy;
  int q;
  String key;
  double value;
  ManualFact(this.fy, this.q, this.key, this.value);
  Map<String, dynamic> toJson() => {'fy': fy, 'q': q, 'key': key, 'value': value};
  static ManualFact fromJson(Map<String, dynamic> j) => ManualFact(
      (j['fy'] as num).toInt(), (j['q'] as num?)?.toInt() ?? 0, j['key'] as String, (j['value'] as num).toDouble());
}

/// Eigener Bericht (Link oder gespeicherte PDF-Datei).
class OwnReport {
  String id;
  String kind; // GESCHAEFTSBERICHT, QUARTALSBERICHT, PRAESENTATION, SONSTIGES
  String title;
  int fy;
  int q;
  DateTime date;
  String url; // http(s)-Link
  String file; // Dateiname im Datenordner (berichte/<id>), leer = nur Link
  OwnReport({
    required this.id,
    required this.kind,
    required this.title,
    required this.fy,
    this.q = 0,
    required this.date,
    this.url = '',
    this.file = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'fy': fy,
        'q': q,
        'date': isoDay(date),
        'url': url,
        'file': file,
      };
  static OwnReport fromJson(Map<String, dynamic> j) => OwnReport(
        id: j['id'] as String,
        kind: j['kind'] as String? ?? 'SONSTIGES',
        title: j['title'] as String? ?? '',
        fy: (j['fy'] as num?)?.toInt() ?? 0,
        q: (j['q'] as num?)?.toInt() ?? 0,
        date: parseDay(j['date'] as String),
        url: j['url'] as String? ?? '',
        file: j['file'] as String? ?? '',
      );
}

const ownReportKinds = {
  'GESCHAEFTSBERICHT': 'Geschäftsbericht',
  'QUARTALSBERICHT': 'Quartalsbericht',
  'PRAESENTATION': 'Präsentation',
  'SONSTIGES': 'Sonstiges',
};

/// Eigene Angaben einer Firma – gehen in die Sicherung (gespeicherte PDF-Dateien nicht).
class CompanyManual {
  String instrumentId;
  String irUrl; // Investor-Relations-Seite
  String lei; // gepflegte LEI (leer = über ISIN suchen)
  String wikiTitle; // gepflegter Wikipedia-Artikel (leer = suchen)
  String profileText; // eigener Profiltext
  Map<int, double> peEstimates; // Geschäftsjahr → geschätztes KGV
  List<ManualFact> facts;
  List<OwnReport> reports;
  CompanyManual({
    required this.instrumentId,
    this.irUrl = '',
    this.lei = '',
    this.wikiTitle = '',
    this.profileText = '',
    Map<int, double>? peEstimates,
    List<ManualFact>? facts,
    List<OwnReport>? reports,
  })  : peEstimates = peEstimates ?? {},
        facts = facts ?? [],
        reports = reports ?? [];

  bool get isEmpty =>
      irUrl.isEmpty && lei.isEmpty && wikiTitle.isEmpty && profileText.isEmpty && peEstimates.isEmpty && facts.isEmpty && reports.isEmpty;

  Map<String, dynamic> toJson() => {
        'instrumentId': instrumentId,
        'irUrl': irUrl,
        'lei': lei,
        'wikiTitle': wikiTitle,
        'profileText': profileText,
        'peEstimates': peEstimates.map((k, v) => MapEntry('$k', v)),
        'facts': facts.map((f) => f.toJson()).toList(),
        'reports': reports.map((r) => r.toJson()).toList(),
      };
  static CompanyManual fromJson(Map<String, dynamic> j) => CompanyManual(
        instrumentId: j['instrumentId'] as String,
        irUrl: j['irUrl'] as String? ?? '',
        lei: j['lei'] as String? ?? '',
        wikiTitle: j['wikiTitle'] as String? ?? '',
        profileText: j['profileText'] as String? ?? '',
        peEstimates: ((j['peEstimates'] as Map<String, dynamic>?) ?? {})
            .map((k, v) => MapEntry(int.parse(k), (v as num).toDouble())),
        facts: ((j['facts'] as List<dynamic>?) ?? []).map((e) => ManualFact.fromJson(e as Map<String, dynamic>)).toList(),
        reports:
            ((j['reports'] as List<dynamic>?) ?? []).map((e) => OwnReport.fromJson(e as Map<String, dynamic>)).toList(),
      );
}

/// Eigene Werte einmischen: sie haben Vorrang vor geladenen Werten. Ohne geladene Zahlen entsteht
/// eine Firma nur aus eigenen Werten (Quelle MANUELL).
CompanyFacts mergeManual(CompanyFacts? base, List<ManualFact> manual,
    {String name = '', String currency = 'EUR', int fyEndMonth = 12}) {
  final f = base ??
      CompanyFacts('MANUELL', '', name, currency, fyEndMonth, [], [], DateTime.now());
  if (manual.isEmpty) return f;
  final years = {for (final p in f.years) p.fy: p.copy()};
  final quarters = {for (final p in f.quarters) p.index: p.copy()};
  DateTime endOf(int fy, int q) {
    final m = f.fyEndMonth;
    if (q == 0) return DateTime.utc(fy, m + 1, 0);
    final monthsBack = (4 - q) * 3;
    return DateTime.utc(fy, m + 1 - monthsBack, 0);
  }

  for (final x in manual) {
    final p = x.q == 0
        ? years.putIfAbsent(x.fy, () => Period(x.fy, 0, endOf(x.fy, 0), {}))
        : quarters.putIfAbsent(x.fy * 4 + x.q, () => Period(x.fy, x.q, endOf(x.fy, x.q), {}));
    p.values[x.key] = x.value;
    p.manual.add(x.key);
    p.derived.remove(x.key);
  }
  return CompanyFacts(
    f.source,
    f.id,
    f.name.isEmpty ? name : f.name,
    f.currency,
    f.fyEndMonth,
    years.values.toList()..sort((a, b) => a.end.compareTo(b.end)),
    quarters.values.toList()..sort((a, b) => a.index.compareTo(b.index)),
    f.fetchedAt,
    f.notes,
  );
}

// ====================================================================== Zuordnung der Quelle

/// Länder mit ESEF-Pflicht (EU/EWR) nach ISIN-Präfix.
const esefCountries = {
  'AT', 'BE', 'BG', 'CY', 'CZ', 'DE', 'DK', 'EE', 'ES', 'FI', 'FR', 'GR', 'HR', 'HU', 'IE', 'IT', 'LT', 'LU',
  'LV', 'MT', 'NL', 'PL', 'PT', 'RO', 'SE', 'SI', 'SK', 'IS', 'LI', 'NO',
};

/// Quelle für eine Aktie: SEC (US-Kürzel), ESEF (ISIN aus EU/EWR) oder MANUELL.
String companySourceFor({required String isin, required String? usTicker}) {
  if (usTicker != null && usTicker.isNotEmpty) return 'SEC';
  final i = isin.trim().toUpperCase();
  if (i.length == 12 && esefCountries.contains(i.substring(0, 2))) return 'ESEF';
  if (i.startsWith('US') && i.length == 12) return 'SEC';
  return 'MANUELL';
}
