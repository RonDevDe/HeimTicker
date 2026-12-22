// Geschäftszahlen-Auswertungen ab 0.13.0 (B137–B142, U187–U191; Mockup-Zeichenfläche 18):
// Fluss vom Umsatz zum Gewinn (Sankey), Wasserfälle, Margen, Kostenquoten, Wachstum, Rendite, Aktionär,
// Bilanzstruktur, Piotroski F-Score und Altman Z-Score. Reine Rechenfunktionen ohne Flutter.
// Gegenstück: reference/statements_core.py.

import 'dart:math';

import 'company.dart';

double? _abs(double? v) => v?.abs();
double? _div(double? a, double? b) => a == null || b == null || b == 0 ? null : a / b;

// ====================================================================== Abschnitte (B137)

/// Abschnitte der Geschäftszahlen in der Standard-Reihenfolge mit Frage als Überschrift.
const figureSections = <String, (String, String)>{
  'WACHSTUM': ('Wachstum', 'Wächst das Geschäft?'),
  'GEWINN': ('Vom Umsatz zum Gewinn', 'Wo bleibt das Geld?'),
  'CASH': ('Cash', 'Wird Gewinn zu Geld?'),
  'AKTIE': ('Je Aktie', 'Was kommt beim Aktionär an?'),
  'BILANZ': ('Bilanz', 'Wie robust ist die Firma?'),
  'BEWERTUNG': ('Bewertung', 'Was zahlt man dafür?'),
};

/// Gespeicherte Reihenfolge bereinigen: unbekannte entfernen, fehlende hinten anfügen.
List<String> normalizeSectionOrder(List<String> saved) {
  final out = [for (final s in saved) if (figureSections.containsKey(s)) s];
  final seen = <String>{};
  out.retainWhere(seen.add);
  for (final k in figureSections.keys) {
    if (!out.contains(k)) out.add(k);
  }
  return out;
}

// ====================================================================== Werte je Zeitraum

/// Werte eines Zeitraums inkl. Free Cashflow.
Map<String, double> periodValues(Period p) => {...p.values, if (p['fcf'] != null) 'fcf': p['fcf']!};

/// Letzte vier Quartale (Zeitraumgrößen) bzw. jüngster Stichtag (Bestandsgrößen).
Map<String, double> ttmValues(CompanyFacts f) {
  final keys = <String>{for (final p in [...f.years, ...f.quarters]) ...p.values.keys};
  final out = <String, double>{};
  for (final k in keys) {
    final v = instantKeys.contains(k) || k == 'shares' ? latest(f, k)?.$1 : ttm(f, k)?.$1;
    if (v != null) out[k] = v;
  }
  final o = out['ocf'];
  if (o != null) out['fcf'] = o - (out['capex'] ?? 0);
  return out;
}

// ====================================================================== Fluss (Sankey, B139)

/// Art eines Knotens – bestimmt die Farbe (B138).
enum FlowKind { revenue, result, cost, loss, income }

class FlowNode {
  final String id;
  final String label;
  final double value; // Betrag (immer ≥ 0, bestimmt die Breite)
  final FlowKind kind;
  final int col;
  final bool residual; // „Sonstiges“: als Rest berechnet (U189)
  final String key; // Berichtsposten für die Quellenangabe ('' = berechnet)
  const FlowNode(this.id, this.label, this.value, this.kind, this.col, {this.residual = false, this.key = ''});
}

class FlowLink {
  final String from, to;
  final double value;
  const FlowLink(this.from, this.to, this.value);
}

class IncomeFlow {
  final String mode; // FUNKTION (Umsatzkostenverfahren), ART (Gesamtkostenverfahren), EINFACH
  final double revenue;
  final List<FlowNode> nodes;
  final List<FlowLink> links;
  final List<String> notes;
  const IncomeFlow(this.mode, this.revenue, this.nodes, this.links, this.notes);
  int get columns => nodes.isEmpty ? 0 : nodes.map((n) => n.col).reduce(max) + 1;
  FlowNode? node(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }
}

/// Verteilt Quellen anteilig auf Ziele (Summe beider Seiten gleich); eine Quelle → je Ziel ein Band.
List<FlowLink> _split(List<(String, double)> sources, List<(String, double)> targets) {
  final s = [for (final x in sources) if (x.$2 > 1e-9) x];
  final t = [for (final x in targets) if (x.$2 > 1e-9) x];
  final total = s.fold(0.0, (a, x) => a + x.$2);
  if (total <= 0) return const [];
  return [
    for (final a in s)
      for (final b in t)
        if (a.$2 * b.$2 / total > total * 1e-6) FlowLink(a.$1, b.$1, a.$2 * b.$2 / total)
  ];
}

/// Stufe vom Betriebsergebnis zum Nettoergebnis in Spalte [col] (Quellen in Spalte col − 1).
void _toNet(List<FlowNode> nodes, List<FlowLink> links, List<String> notes, double op, double ni, double? tax, int col) {
  final t = tax ?? 0;
  final fin = ni + t - op; // Finanz- und übriges Ergebnis (Rest, U189)
  if (op < 0) {
    // Bei Betriebsverlust nur die Knoten zeigen (Wasserfall ist übersichtlicher).
    nodes.add(FlowNode('ni', ni >= 0 ? 'Nettoergebnis' : 'Nettoverlust', ni.abs(), ni >= 0 ? FlowKind.result : FlowKind.loss, col,
        key: 'netIncome'));
    if (tax != null && t != 0) {
      nodes.add(FlowNode('tax', t > 0 ? 'Ertragsteuern' : 'Steuererstattung', t.abs(), t > 0 ? FlowKind.cost : FlowKind.income, col,
          key: 'tax'));
    }
    if (fin.abs() > 1e-9) {
      nodes.add(FlowNode('fin', fin < 0 ? 'Finanzergebnis & Übriges' : 'Finanzerträge & Übriges', fin.abs(),
          fin < 0 ? FlowKind.cost : FlowKind.income, col, residual: true));
    }
    notes.add('Betriebsverlust: die letzte Stufe ist ohne Bänder dargestellt – der Wasserfall zeigt sie Schritt für Schritt.');
    return;
  }
  final sources = <(String, double)>[('op', op)];
  final targets = <(String, double)>[];
  if (ni >= 0) {
    nodes.add(FlowNode('ni', 'Nettoergebnis', ni, FlowKind.result, col, key: 'netIncome'));
    targets.add(('ni', ni));
  } else {
    nodes.add(FlowNode('ni', 'Nettoverlust', -ni, FlowKind.loss, col - 1, key: 'netIncome'));
    sources.add(('ni', -ni));
  }
  if (tax != null && t.abs() > 1e-9) {
    if (t > 0) {
      nodes.add(FlowNode('tax', 'Ertragsteuern', t, FlowKind.cost, col, key: 'tax'));
      targets.add(('tax', t));
    } else {
      nodes.add(FlowNode('tax', 'Steuererstattung', -t, FlowKind.income, col - 1, key: 'tax'));
      sources.add(('tax', -t));
    }
  }
  if (fin.abs() > 1e-9) {
    if (fin < 0) {
      nodes.add(FlowNode('fin', tax == null ? 'Finanzergebnis, Steuern & Übriges' : 'Finanzergebnis & Übriges', -fin,
          FlowKind.cost, col, residual: true));
      targets.add(('fin', -fin));
    } else {
      nodes.add(FlowNode('fin', 'Finanzerträge & Übriges', fin, FlowKind.income, col - 1, residual: true));
      sources.add(('fin', fin));
    }
  }
  links.addAll(_split(sources, targets));
}

/// Fluss vom Umsatz zum Nettoergebnis aus den Werten eines Zeitraums. null, wenn Umsatz oder Ergebnis fehlen.
IncomeFlow? incomeFlow(Map<String, double> v) {
  final rev = v['revenue'];
  final op = v['opIncome'];
  final ni = v['netIncome'];
  if (rev == null || rev <= 0 || (op == null && ni == null)) return null;
  final nodes = <FlowNode>[FlowNode('rev', 'Umsatz', rev, FlowKind.revenue, 0, key: 'revenue')];
  final links = <FlowLink>[];
  final notes = <String>[];
  var cogs = _abs(v['cogs']);
  var gp = v['grossProfit'];
  if (gp == null && cogs != null) gp = rev - cogs;
  if (gp != null && cogs == null) cogs = rev - gp;
  final material = _abs(v['material']), personnel = _abs(v['personnel']), da = _abs(v['da']);
  String mode;
  if (gp != null && cogs != null && gp > 0 && cogs >= 0) {
    mode = 'FUNKTION';
  } else if (op != null && (material != null || personnel != null)) {
    mode = 'ART';
  } else {
    mode = 'EINFACH';
  }

  if (mode == 'FUNKTION') {
    final gp0 = gp!, cogs0 = cogs!;
    nodes.add(FlowNode('gp', 'Bruttoergebnis', gp0, FlowKind.result, 1, key: v.containsKey('grossProfit') ? 'grossProfit' : ''));
    nodes.add(FlowNode('cogs', 'Herstellkosten', cogs0, FlowKind.cost, 1, key: v.containsKey('cogs') ? 'cogs' : ''));
    links
      ..add(FlowLink('rev', 'gp', gp0))
      ..add(FlowLink('rev', 'cogs', cogs0));
    if (op == null) {
      notes.add('Kein Betriebsergebnis gemeldet – Fluss endet beim Bruttoergebnis.');
      return IncomeFlow(mode, rev, nodes, links, notes);
    }
    final items = <(String, String, double, String)>[];
    final rnd = _abs(v['rnd']);
    if (rnd != null && rnd > 0) items.add(('rnd', 'Forschung & Entwicklung', rnd, 'rnd'));
    final sga = _abs(v['sga']);
    if (sga != null && sga > 0) {
      items.add(('sga', 'Vertrieb & Verwaltung', sga, 'sga'));
    } else {
      final sm = _abs(v['sm']), ga = _abs(v['ga']);
      if (sm != null && sm > 0) items.add(('sm', 'Vertrieb', sm, 'sm'));
      if (ga != null && ga > 0) items.add(('ga', 'Verwaltung', ga, 'ga'));
    }
    final rest = gp0 - op - items.fold(0.0, (a, x) => a + x.$3);
    for (final x in items) {
      nodes.add(FlowNode(x.$1, x.$2, x.$3, FlowKind.cost, 2, key: x.$4));
    }
    final sources = <(String, double)>[('gp', gp0)];
    final targets = <(String, double)>[for (final x in items) (x.$1, x.$3)];
    if (rest > gp0 * 1e-4) {
      nodes.add(FlowNode('oth', items.isEmpty ? 'Betriebskosten' : 'Sonstige betriebl. Kosten', rest, FlowKind.cost, 2,
          residual: true));
      targets.add(('oth', rest));
    } else if (rest < -gp0 * 1e-4) {
      nodes.add(FlowNode('othInc', 'Sonstige betriebl. Erträge', -rest, FlowKind.income, 1, residual: true));
      sources.add(('othInc', -rest));
    }
    if (op >= 0) {
      nodes.add(FlowNode('op', 'Betriebsergebnis (EBIT)', op, FlowKind.result, 2, key: 'opIncome'));
      targets.add(('op', op));
    } else {
      nodes.add(FlowNode('op', 'Betriebsverlust (EBIT)', -op, FlowKind.loss, 1, key: 'opIncome'));
      sources.add(('op', -op));
    }
    links.addAll(_split(sources, targets));
    if (ni != null) _toNet(nodes, links, notes, op, ni, v['tax'], 3);
  } else if (mode == 'ART') {
    final items = <(String, String, double, String)>[
      if (material != null && material > 0) ('mat', 'Materialaufwand', material, 'material'),
      if (personnel != null && personnel > 0) ('pers', 'Personalaufwand', personnel, 'personnel'),
      if (da != null && da > 0) ('da', 'Abschreibungen', da, 'da'),
    ];
    final o = op!;
    final rest = rev - o - items.fold(0.0, (a, x) => a + x.$3);
    for (final x in items) {
      nodes.add(FlowNode(x.$1, x.$2, x.$3, FlowKind.cost, 1, key: x.$4));
    }
    final sources = <(String, double)>[('rev', rev)];
    final targets = <(String, double)>[for (final x in items) (x.$1, x.$3)];
    if (rest > rev * 1e-4) {
      nodes.add(FlowNode('oth', 'Sonstige betriebl. Aufwendungen', rest, FlowKind.cost, 1, residual: true));
      targets.add(('oth', rest));
    } else if (rest < -rev * 1e-4) {
      nodes.add(FlowNode('othInc', 'Sonstige betriebl. Erträge', -rest, FlowKind.income, 0, residual: true));
      sources.add(('othInc', -rest));
    }
    if (o >= 0) {
      nodes.add(FlowNode('op', 'Betriebsergebnis (EBIT)', o, FlowKind.result, 1, key: 'opIncome'));
      targets.add(('op', o));
    } else {
      nodes.add(FlowNode('op', 'Betriebsverlust (EBIT)', -o, FlowKind.loss, 0, key: 'opIncome'));
      sources.add(('op', -o));
    }
    links.addAll(_split(sources, targets));
    notes.add('Gesamtkostenverfahren: Kosten nach Arten (Material, Personal, Abschreibungen) statt nach Funktionen.');
    if (ni != null) _toNet(nodes, links, notes, o, ni, v['tax'], 2);
  } else {
    if (op != null) {
      final costs = rev - op;
      if (op >= 0) {
        nodes.add(FlowNode('op', 'Betriebsergebnis (EBIT)', op, FlowKind.result, 1, key: 'opIncome'));
        nodes.add(FlowNode('oth', 'Betriebskosten', costs, FlowKind.cost, 1, residual: true));
        links.addAll(_split([('rev', rev)], [('op', op), ('oth', costs)]));
      } else {
        nodes.add(FlowNode('op', 'Betriebsverlust (EBIT)', -op, FlowKind.loss, 0, key: 'opIncome'));
        nodes.add(FlowNode('oth', 'Betriebskosten', costs, FlowKind.cost, 1, residual: true));
        links.addAll(_split([('rev', rev), ('op', -op)], [('oth', costs)]));
      }
      notes.add('Keine Aufteilung der Betriebskosten gemeldet (bei Banken und Versicherungen üblich).');
      if (ni != null) _toNet(nodes, links, notes, op, ni, v['tax'], 2);
    } else {
      final n = ni!;
      if (n >= 0) {
        nodes.add(FlowNode('ni', 'Nettoergebnis', n, FlowKind.result, 1, key: 'netIncome'));
        nodes.add(FlowNode('oth', 'Kosten, Zinsen & Steuern', rev - n, FlowKind.cost, 1, residual: true));
        links.addAll(_split([('rev', rev)], [('ni', n), ('oth', rev - n)]));
      } else {
        nodes.add(FlowNode('ni', 'Nettoverlust', -n, FlowKind.loss, 0, key: 'netIncome'));
        nodes.add(FlowNode('oth', 'Kosten, Zinsen & Steuern', rev - n, FlowKind.cost, 1, residual: true));
        links.addAll(_split([('rev', rev), ('ni', -n)], [('oth', rev - n)]));
      }
    }
  }
  if (nodes.any((n) => n.residual)) {
    notes.add('„Sonstiges“ und „Übriges“ sind als Rest berechnet, damit sich der Fluss schließt.');
  }
  return IncomeFlow(mode, rev, nodes, links, notes);
}

// ====================================================================== Wasserfälle

class WaterStep {
  final String label;
  final double value; // Summe (total) oder Veränderung (vorzeichenbehaftet)
  final bool total;
  final FlowKind kind;
  const WaterStep(this.label, this.value, this.total, this.kind);
}

/// Treppe vom Umsatz zum Nettoergebnis aus dem Fluss (gleiche Zahlen, B139).
List<WaterStep> incomeWaterfall(IncomeFlow f) {
  final out = <WaterStep>[WaterStep('Umsatz', f.revenue, true, FlowKind.revenue)];
  double? val(String id) => f.node(id)?.value;
  void minus(String id) {
    final n = f.node(id);
    if (n != null) out.add(WaterStep(n.label, n.kind == FlowKind.income ? n.value : -n.value, false, n.kind));
  }

  if (f.mode == 'FUNKTION') {
    minus('cogs');
    out.add(WaterStep('Bruttoergebnis', val('gp')!, true, FlowKind.result));
    for (final id in ['rnd', 'sga', 'sm', 'ga', 'oth', 'othInc']) {
      minus(id);
    }
  } else if (f.mode == 'ART') {
    for (final id in ['mat', 'pers', 'da', 'oth', 'othInc']) {
      minus(id);
    }
  } else {
    minus('oth');
  }
  final op = f.node('op');
  if (op != null) {
    out.add(WaterStep('EBIT', op.kind == FlowKind.loss ? -op.value : op.value, true, op.kind == FlowKind.loss ? FlowKind.loss : FlowKind.result));
    minus('fin');
    minus('tax');
  }
  final ni = f.node('ni');
  if (ni != null) {
    out.add(WaterStep('Nettoergebnis', ni.kind == FlowKind.loss ? -ni.value : ni.value, true,
        ni.kind == FlowKind.loss ? FlowKind.loss : FlowKind.result));
  }
  return out;
}

/// Cashflow-Wasserfall (B141): Op. Cashflow → Investitionen → FCF → Dividenden, Rückkäufe, Tilgung → Rest.
List<WaterStep> cashWaterfall(Map<String, double> v) {
  final ocf = v['ocf'];
  if (ocf == null) return const [];
  final capex = _abs(v['capex']) ?? 0;
  final fcf = ocf - capex;
  final out = <WaterStep>[
    WaterStep('Op. Cashflow', ocf, true, ocf >= 0 ? FlowKind.revenue : FlowKind.loss),
    if (capex > 0) WaterStep('Investitionen', -capex, false, FlowKind.cost),
    WaterStep('Free Cashflow', fcf, true, fcf >= 0 ? FlowKind.result : FlowKind.loss),
  ];
  var rest = fcf;
  for (final (k, l) in [('divPaid', 'Dividenden'), ('buyback', 'Rückkäufe'), ('debtRepay', 'Tilgung')]) {
    final x = _abs(v[k]);
    if (x == null || x == 0) continue;
    out.add(WaterStep(l, -x, false, FlowKind.cost));
    rest -= x;
  }
  if (out.length > 3) out.add(WaterStep('verbleibt', rest, true, rest >= 0 ? FlowKind.result : FlowKind.loss));
  return out;
}

/// Cash-Conversion: Free Cashflow ÷ Nettoergebnis (nur bei positivem Gewinn).
double? cashConversion(Map<String, double> v) {
  final ni = v['netIncome'];
  final o = v['ocf'];
  if (ni == null || ni <= 0 || o == null) return null;
  return (o - (_abs(v['capex']) ?? 0)) / ni;
}

// ====================================================================== Margen, Quoten, Wachstum (B140)

double? grossMargin(Map<String, double> v) {
  final rev = v['revenue'];
  final gp = v['grossProfit'] ?? (v['cogs'] == null || rev == null ? null : rev - v['cogs']!.abs());
  return _div(gp, rev);
}

double? opMargin(Map<String, double> v) => _div(v['opIncome'], v['revenue']);
double? netMargin(Map<String, double> v) => _div(v['netIncome'], v['revenue']);

/// Kostenquoten in % vom Umsatz (Anteil); Vertrieb & Verwaltung auch aus Vertrieb + Verwaltung.
Map<String, double?> costRatios(Map<String, double> v) {
  final rev = v['revenue'];
  final sga = _abs(v['sga']) ?? (v['sm'] == null && v['ga'] == null ? null : (_abs(v['sm']) ?? 0) + (_abs(v['ga']) ?? 0));
  return {
    'cogs': _div(_abs(v['cogs']), rev),
    'rnd': _div(_abs(v['rnd']), rev),
    'sga': _div(sga, rev),
    'material': _div(_abs(v['material']), rev),
    'personnel': _div(_abs(v['personnel']), rev),
  };
}

/// Veränderung ggü. dem gleichen Zeitraum des Vorjahres je Zeitraum (Jahr: Vorjahr; Quartal: Vorjahresquartal).
List<double?> growthSeries(List<Period> ps, String key) {
  final byIdx = {for (final p in ps) p.index: p};
  return [
    for (final p in ps)
      () {
        final prev = byIdx[p.index - 4];
        final a = prev?[key], b = p[key];
        if (a == null || b == null || a == 0) return null;
        return b / a.abs() - 1;
      }()
  ];
}

// ====================================================================== Rendite & Aktionär (B141)

double? _avg(double? a, double? b) => a == null ? b : (b == null ? a : (a + b) / 2);

/// Eigenkapitalrendite je Geschäftsjahr: Nettoergebnis ÷ Ø Eigenkapital (Anfang/Ende); nur bei positivem Eigenkapital.
List<double?> roeSeries(List<Period> years) => [
      for (var i = 0; i < years.length; i++)
        () {
          final eq = _avg(i > 0 ? years[i - 1]['equity'] : null, years[i]['equity']);
          return eq == null || eq <= 0 ? null : _div(years[i]['netIncome'], eq);
        }()
    ];

/// Gesamtkapitalrendite je Geschäftsjahr: Nettoergebnis ÷ Ø Bilanzsumme.
List<double?> roaSeries(List<Period> years) => [
      for (var i = 0; i < years.length; i++)
        _div(years[i]['netIncome'], _avg(i > 0 ? years[i - 1]['assets'] : null, years[i]['assets']))
    ];

/// Veränderung der Aktienzahl ggü. Vorjahr (negativ = Rückkauf, positiv = Verwässerung).
List<double?> shareChangeSeries(List<Period> years) => [
      for (var i = 0; i < years.length; i++)
        () {
          double? sh(Period p) => p['sharesOut'] ?? p['shares'];
          if (i == 0) return null;
          final a = sh(years[i - 1]), b = sh(years[i]);
          return a == null || b == null || a == 0 ? null : b / a - 1;
        }()
    ];

/// Ausschüttungsquote: gezahlte Dividenden ÷ Nettoergebnis (sonst Dividende je Aktie × Aktien ÷ Nettoergebnis).
double? payoutRatio(Map<String, double> v) {
  final ni = v['netIncome'];
  if (ni == null || ni <= 0) return null;
  final paid = _abs(v['divPaid']);
  if (paid != null) return paid / ni;
  final dps = v['dps'], sh = v['shares'] ?? v['sharesOut'];
  return dps == null || sh == null ? null : dps * sh / ni;
}

// ====================================================================== Bilanz (B142)

class BalanceSplit {
  final double assets;
  final List<(String, double)> aktiva;
  final List<(String, double)> passiva;
  final double? netDebt; // Schulden − liquide Mittel (negativ = Nettoliquidität)
  final double? netDebtToEbitda;
  final double? currentRatio;
  const BalanceSplit(this.assets, this.aktiva, this.passiva, this.netDebt, this.netDebtToEbitda, this.currentRatio);
}

/// Bilanzstruktur zum Stichtag; [ebitdaBase] liefert Betriebsergebnis und Abschreibungen eines Jahres/TTM.
BalanceSplit? balanceSplit(Map<String, double> v, {Map<String, double>? flow}) {
  final ta = v['assets'];
  if (ta == null || ta <= 0) return null;
  final ca = v['curAssets'], ppe = v['ppe'], gw = v['goodwill'];
  final aktiva = <(String, double)>[
    if (ca != null) ('Umlaufvermögen', ca),
    if (ppe != null) ('Sachanlagen', ppe),
    if (gw != null && gw > 0) ('Firmenwert', gw),
  ];
  final restA = ta - aktiva.fold(0.0, (a, x) => a + x.$2);
  if (restA > ta * 1e-3) aktiva.add((aktiva.isEmpty ? 'Bilanzsumme' : 'übriges Anlagevermögen', restA));
  final eq = v['equity'];
  final liab = v['liabilities'] ?? (eq == null ? null : ta - eq);
  final cl = v['curLiab'];
  final passiva = <(String, double)>[
    if (eq != null) (eq >= 0 ? 'Eigenkapital' : 'negatives Eigenkapital', eq.abs()),
    if (liab != null && cl != null) ('langfristige Verbindl.', max(0.0, liab - cl)),
    if (cl != null) ('kurzfristige Verbindl.', cl),
    if (liab != null && cl == null) ('Verbindlichkeiten', liab),
  ];
  final debt = v['debt'], cash = v['cash'];
  final nd = debt == null && cash == null ? null : (debt ?? 0) - (cash ?? 0);
  final f = flow ?? v;
  final ebitda = f['opIncome'] == null ? null : f['opIncome']! + (_abs(f['da']) ?? 0);
  return BalanceSplit(ta, aktiva, passiva, nd, ebitda == null || ebitda <= 0 || nd == null ? null : nd / ebitda,
      _div(ca, cl));
}

// ====================================================================== Scores (B142, U190)

class ScoreCheck {
  final String label;
  final bool? pass; // null = nicht prüfbar (Daten fehlen)
  final String detail;
  const ScoreCheck(this.label, this.pass, this.detail);
}

class Piotroski {
  final List<ScoreCheck> checks;
  const Piotroski(this.checks);
  int get score => checks.where((c) => c.pass == true).length;
  int get checked => checks.where((c) => c.pass != null).length;
  String get verdict => checked < 6
      ? 'zu wenig Daten'
      : score >= 7
          ? 'stark'
          : score >= 4
              ? 'mittel'
              : 'schwach';
}

String _pc(double? v) => v == null ? '–' : '${(v * 100).toStringAsFixed(1).replaceAll('.', ',')} %';
String _f2(double? v) => v == null ? '–' : v.toStringAsFixed(2).replaceAll('.', ',');

/// Piotroski F-Score aus zwei aufeinanderfolgenden Geschäftsjahren (9 klassische Prüfpunkte).
Piotroski piotroski(Period cur, Period prev) {
  double? g(Period p, String k) => p[k];
  final ta = g(cur, 'assets'), taP = g(prev, 'assets');
  final ni = g(cur, 'netIncome'), niP = g(prev, 'netIncome');
  final ocf = g(cur, 'ocf');
  final roa = _div(ni, taP ?? ta), roaP = _div(niP, taP);
  double? lev(Period p) => g(p, 'debt') == null ? null : _div(g(p, 'debt'), g(p, 'assets'));
  final cr = _div(g(cur, 'curAssets'), g(cur, 'curLiab')), crP = _div(g(prev, 'curAssets'), g(prev, 'curLiab'));
  double? sh(Period p) => g(p, 'sharesOut') ?? g(p, 'shares');
  final gm = grossMargin(periodValues(cur)), gmP = grossMargin(periodValues(prev));
  final at = _div(g(cur, 'revenue'), ta), atP = _div(g(prev, 'revenue'), taP);
  bool? gt(double? a, double? b) => a == null || b == null ? null : a > b;
  return Piotroski([
    ScoreCheck('Gesamtkapitalrendite positiv', roa == null ? null : roa > 0, 'ROA ${_pc(roa)}'),
    ScoreCheck('Operativer Cashflow positiv', ocf == null ? null : ocf > 0, ocf == null ? '–' : (ocf > 0 ? 'ja' : 'nein')),
    ScoreCheck('Gesamtkapitalrendite gestiegen', gt(roa, roaP), '${_pc(roaP)} → ${_pc(roa)}'),
    ScoreCheck('Cashflow über Gewinn (Qualität)', gt(ocf, ni), ocf == null || ni == null ? '–' : 'Cashflow ${ocf > ni ? '>' : '≤'} Gewinn'),
    ScoreCheck('Verschuldung gesunken', lev(cur) == null || lev(prev) == null ? null : lev(cur)! <= lev(prev)!,
        'Schulden/Bilanzsumme ${_pc(lev(prev))} → ${_pc(lev(cur))}'),
    ScoreCheck('Liquidität gestiegen', gt(cr, crP), 'Umlauf ÷ kurzfr. Verb. ${_f2(crP)} → ${_f2(cr)}'),
    ScoreCheck('Keine neuen Aktien', sh(cur) == null || sh(prev) == null ? null : sh(cur)! <= sh(prev)! * 1.005,
        sh(cur) == null || sh(prev) == null ? '–' : 'Aktien ${_pc(sh(cur)! / sh(prev)! - 1)}'),
    ScoreCheck('Bruttomarge gestiegen', gt(gm, gmP), '${_pc(gmP)} → ${_pc(gm)}'),
    ScoreCheck('Kapitalumschlag gestiegen', gt(at, atP), 'Umsatz ÷ Bilanzsumme ${_f2(atP)} → ${_f2(at)}'),
  ]);
}

class AltmanZ {
  final double z;
  final List<(String, double, double)> parts; // (Teil, Verhältnis, Gewicht)
  const AltmanZ(this.z, this.parts);
  String get zone => z < 1.81
      ? 'Gefahrenzone (< 1,81)'
      : z <= 2.99
          ? 'Grauzone (1,81–2,99)'
          : 'sicher (> 2,99)';
}

/// Altman Z-Score für börsennotierte Industriefirmen (Fassung 1968, U190). null, wenn Posten fehlen
/// (z. B. Banken/Versicherungen ohne Umlaufvermögen).
AltmanZ? altmanZ(Map<String, double> v, double? marketCap) {
  final ta = v['assets'], ca = v['curAssets'], cl = v['curLiab'], re = v['retained'], ebit = v['opIncome'];
  final rev = v['revenue'];
  final tl = v['liabilities'] ?? (v['equity'] == null || ta == null ? null : ta - v['equity']!);
  if (ta == null || ta <= 0 || ca == null || cl == null || re == null || ebit == null || rev == null || tl == null ||
      tl <= 0 || marketCap == null) {
    return null;
  }
  final parts = <(String, double, double)>[
    ('Working Capital ÷ Bilanzsumme', (ca - cl) / ta, 1.2),
    ('Gewinnrücklagen ÷ Bilanzsumme', re / ta, 1.4),
    ('EBIT ÷ Bilanzsumme', ebit / ta, 3.3),
    ('Börsenwert ÷ Verbindlichkeiten', marketCap / tl, 0.6),
    ('Umsatz ÷ Bilanzsumme', rev / ta, 1.0),
  ];
  return AltmanZ(parts.fold(0.0, (a, x) => a + x.$2 * x.$3), parts);
}
