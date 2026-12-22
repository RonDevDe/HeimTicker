// Berichte als neutrales Dokument (Kennzahlen, Tabellen, Hinweise) – daraus entstehen
// Bildschirmvorschau, PDF und CSV. Ab 0.5.1.

import 'csv_io.dart';
import 'models.dart';
import 'reports.dart';

class Kpi {
  final String label, value, hint;
  final bool? up; // Farbe: true = Gewinn, false = Verlust, null = neutral
  const Kpi(this.label, this.value, {this.hint = '', this.up});
}

class Cell {
  final String text;
  final bool? up;
  final bool muted;
  final String sub; // zweite Zeile (klein)
  const Cell(this.text, {this.up, this.muted = false, this.sub = ''});
}

class ReportTable {
  final List<String> headers;
  final Set<int> numeric; // rechtsbündige Spalten
  final List<List<Cell>> rows;
  final List<Cell>? footer;
  final Map<int, double> flex; // relative Spaltenbreiten (PDF)
  const ReportTable(this.headers, this.rows, {this.numeric = const {}, this.footer, this.flex = const {}});
}

class Bar {
  final String label;
  final double value;
  const Bar(this.label, this.value);
}

class ReportSection {
  final String heading;
  final List<Kpi> kpis;
  final ReportTable? table;
  final List<Bar> bars;
  final List<String> notes;
  const ReportSection(this.heading, {this.kpis = const [], this.table, this.bars = const [], this.notes = const []});
}

class ReportDoc {
  final String title, subtitle, fileStem;
  final List<Kpi> summary;
  final List<ReportSection> sections;
  const ReportDoc(this.title, this.subtitle, this.fileStem, this.summary, this.sections);
}

const reportKinds = {
  'BESCHAFFUNG': ('Beschaffungsbericht', 'Alle Käufe mit Datum, Preis, Menge und Verkäufer/Herkunft'),
  'ENTWICKLUNG': ('Portfolio-Entwicklung', 'Gesamt, Kategorien, Einzelwerte, Verkäufe'),
  'BESTAND': ('Bestandsliste', 'Stichtagsbestand, z. B. für Versicherung oder Nachlass'),
  'VERKAEUFE': ('Verkaufsbericht', 'Realisierte Gewinne und Verluste mit Haltedauer'),
};

String _eur0(double v) => '${v < 0 ? '−' : ''}${fmtNum(v.abs(), digits: 0)} €';
String _eur(double? v) => v == null ? '–' : '${v < 0 ? '−' : ''}${fmtNum(v.abs())} €';
String _sgn(double v) => '${v > 0.004 ? '+' : (v < -0.004 ? '−' : '')}${fmtNum(v.abs())} €';
String _sgn0(double v) => '${v > 0.5 ? '+' : (v < -0.5 ? '−' : '')}${fmtNum(v.abs(), digits: 0)} €';
String _pct(double? v) => v == null ? '–' : '${v >= 0 ? '+' : '−'}${fmtNum((v * 100).abs(), digits: 1)} %';
String _qty(double q) => fmtNum(q, digits: q == q.roundToDouble() ? 0 : 4);

/// Gesamtgewicht je Metall der offenen Positionen als Kennzahlen (ab 0.6.1).
List<Kpi> _metalKpis(List<OpenLine> open) {
  final g = <String, double>{};
  for (final o in open) {
    if (o.grams > 0) g[o.inst.metal] = (g[o.inst.metal] ?? 0) + o.grams;
  }
  return [for (final e in g.entries) Kpi('${metalLabels[e.key] ?? e.key} fein', fmtWeight(e.value), hint: 'Gesamtgewicht')];
}

/// Gesamtgewicht je Metall als Text, z. B. „20 g Gold · 300 g Silber“ (ab 0.6.2).
String _weightSum(Iterable<(Instrument, double)> items) {
  final g = <String, double>{};
  for (final (i, grams) in items) {
    if (i.metal.isNotEmpty && grams > 0) g[i.metal] = (g[i.metal] ?? 0) + grams;
  }
  return [for (final e in g.entries) '${fmtWeight(e.value)} ${metalLabels[e.key] ?? e.key}'].join(' · ');
}

/// Feingewicht je Stück einer Buchung (Buchung vor Position), 0 = kein Metall (ab 0.6.2).
double _txnGrams(Instrument? i, Txn t) {
  if (i == null || i.metal.isEmpty) return 0;
  return t.fineGrams > 0 ? t.fineGrams : i.fineGrams;
}

/// Betrag je Gramm fein des Bestands (ab 0.7.0: aus dem Gesamtgewicht, nicht Stück ÷ Positionsgewicht).
String _gramPrice(OpenLine o, double total) => o.grams > 0 ? '${fmtEur(total / o.grams)}/g' : '';

String _weight(OpenLine o) => o.grams > 0 ? '${fmtWeight(o.grams)} fein' : '';

bool? _tone(double v) => v > 0.005 ? true : (v < -0.005 ? false : null);
String _held(int days) => days < 62 ? '$days Tage' : (days < 730 ? '${(days / 30.44).round()} Monate' : '${fmtNum(days / 365.25, digits: 1)} Jahre');

// ------------------------------------------------------------------ Entwicklung

ReportDoc developmentDoc(DevelopmentReport r, String scope, String basisNote) {
  final p = r.period;
  final multi = r.mdAnnual != null;
  final sections = <ReportSection>[
    ReportSection('1 Gesamtbetrachtung', kpis: [
      Kpi('Anfangswert', _eur0(r.start), hint: r.start == 0 ? 'Beginn ohne Bestand' : 'Wert am ${deDay(p.from.subtract(const Duration(days: 1)))}'),
      Kpi('Käufe im Zeitraum', _eur0(r.buys), hint: 'inkl. Gebühren'),
      Kpi('Verkäufe + Erträge', _eur0(r.out), hint: 'Erlöse netto, Dividenden'),
      Kpi('Endwert, wenn verkauft', _eur0(r.end), hint: 'Stand ${deDay(p.to)}'),
      Kpi('Ergebnis im Zeitraum', _sgn0(r.result),
          hint: 'Rendite ${_pct(r.md)}${multi ? ' · p. a. ${_pct(r.mdAnnual)}' : ''}', up: _tone(r.result)),
      Kpi('davon realisiert', _sgn0(r.realized), hint: 'aus Verkäufen im Zeitraum', up: _tone(r.realized)),
      Kpi('Gewinn/Verlust offen', _sgn0(r.unrealized), hint: 'Wert − Einstand offener Positionen', up: _tone(r.unrealized)),
      ..._metalKpis(r.open),
    ], notes: [
      'Ergebnis = Endwert − Anfangswert − Käufe + Verkaufserlöse + Erträge. Rendite nach Modified Dietz: '
          'Käufe und Verkäufe zählen anteilig nach ihrem Zeitpunkt.'
    ]),
    ReportSection('2 Nach Assetkategorie',
        table: ReportTable(
          ['Kategorie', 'Anfangswert', 'Käufe', 'Verkäufe + Erträge', 'Endwert', 'Ergebnis', 'Anteil'],
          [
            for (final c in r.categories)
              [
                Cell(c.name),
                Cell(_eur0(c.start)),
                Cell(_eur0(c.buys)),
                Cell(_eur0(c.out)),
                Cell(_eur0(c.end)),
                Cell(_sgn0(c.result), up: _tone(c.result)),
                Cell(r.end > 0 ? '${fmtNum(c.end / r.end * 100, digits: 1)} %' : '–'),
              ],
          ],
          numeric: {1, 2, 3, 4, 5, 6},
          footer: [
            const Cell('Gesamt'),
            Cell(_eur0(r.start)),
            Cell(_eur0(r.buys)),
            Cell(_eur0(r.out)),
            Cell(_eur0(r.end)),
            Cell(_sgn0(r.result), up: _tone(r.result)),
            const Cell('100 %'),
          ],
          flex: {0: 2},
        ),
        bars: [for (final c in r.categories) Bar(c.name, c.result)]),
    ReportSection('3 Offene Positionen – Wert, wenn heute verkauft',
        table: ReportTable(
          ['Wert', 'Menge', 'Ø Kauf', 'Einstand', 'heute je Stück', 'Wert heute', 'Gewinn/Verlust'],
          [
            for (final o in r.open)
              [
                Cell(o.inst.name, sub: '${o.category}${o.since == null ? '' : ' · seit ${deDay(o.since!)}'} · ${o.basis}'),
                Cell(_qty(o.qty), sub: _weight(o)),
                Cell(_eur(o.avg), sub: _gramPrice(o, o.cost)),
                Cell(_eur(o.cost)),
                Cell(_eur(o.unit), sub: _gramPrice(o, o.value)),
                Cell(_eur(o.value)),
                Cell(_sgn(o.gain), up: _tone(o.gain), sub: _pct(o.gainPct)),
              ],
          ],
          numeric: {1, 2, 3, 4, 5, 6},
          footer: [
            const Cell('Summe offen'),
            const Cell(''),
            const Cell(''),
            Cell(_eur(r.open.fold<double>(0, (a, o) => a + o.cost))),
            const Cell(''),
            Cell(_eur(r.open.fold<double>(0, (a, o) => a + o.value))),
            Cell(_sgn(r.unrealized), up: _tone(r.unrealized)),
          ],
          flex: {0: 3},
        )),
    ReportSection('4 Käufe im Zeitraum mit heutiger Bewertung',
        table: ReportTable(
          ['Kauf am', 'Wert', 'Menge', 'Kaufpreis', 'heute bzw. Erlös', 'Ergebnis', 'Status'],
          [
            for (final l in r.lots)
              [
                Cell(deDay(l.txn.date)),
                Cell(l.inst.name, sub: l.txn.source),
                Cell(_qty(l.txn.quantity)),
                Cell(_eur(l.cost)),
                Cell(_eur(l.value)),
                Cell(_sgn(l.gain), up: _tone(l.gain), sub: _pct(l.gainPct)),
                Cell(l.status),
              ],
          ],
          numeric: {2, 3, 4, 5},
          flex: {1: 3},
        )),
    ReportSection('5 Realisierte Ergebnisse (Verkäufe)',
        table: ReportTable(
          ['Verkauf am', 'Wert', 'Menge', 'Einstand', 'Erlös', 'Gewinn/Verlust', 'Haltedauer'],
          [
            for (final s in [...r.salesInPeriod, ...r.salesBefore])
              [
                Cell(deDay(s.date), muted: s.date.isBefore(p.from)),
                Cell(s.inst.name, muted: s.date.isBefore(p.from), sub: s.note),
                Cell(_qty(s.qty), muted: s.date.isBefore(p.from)),
                Cell(_eur(s.cost), muted: s.date.isBefore(p.from)),
                Cell(_eur(s.proceeds), muted: s.date.isBefore(p.from)),
                Cell(_sgn(s.gain), up: _tone(s.gain), sub: _pct(s.gainPct), muted: s.date.isBefore(p.from)),
                Cell(_held(s.heldDays), muted: s.date.isBefore(p.from)),
              ],
          ],
          numeric: {2, 3, 4, 5},
          flex: {1: 3},
        ),
        notes: [
          if (r.salesBefore.isNotEmpty) 'Grau: Verkäufe vor dem Berichtszeitraum, zur Einordnung früherer Entscheidungen.',
          'Erträge (Dividenden, abzüglich Gebühren) seit Beginn: ${_eur(r.incomeAll)}.',
        ]),
    ReportSection('6 Hinweise', notes: [
      'Bewertung „wenn heute verkauft“: $basisNote',
      'Einstand nach Durchschnittskosten inklusive Gebühren; Steuern sind nicht berücksichtigt.',
      'Umfang: $scope.',
    ]),
  ];
  return ReportDoc(
    'Portfolio-Entwicklung: ${p.label}',
    '${deDay(p.from)} – ${deDay(p.to)} · alle Beträge in EUR',
    'portfolio-entwicklung_${isoDay(p.from)}_${isoDay(p.to)}',
    [
      Kpi('Endwert', _eur0(r.end)),
      Kpi('Ergebnis', _sgn0(r.result), up: _tone(r.result)),
      Kpi('offen', _sgn0(r.unrealized), up: _tone(r.unrealized)),
    ],
    sections,
  );
}

// ------------------------------------------------------------------ Beschaffung

ReportDoc procurementDoc(ProcurementReport r, Map<String, Instrument> instruments, String Function(Instrument) category, String scope) {
  final p = r.period;
  final years = r.byYear.keys.toList()..sort();
  final src = r.bySource.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
  final cats = r.byCategory.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
  final total = r.total + r.fees;
  return ReportDoc(
    'Beschaffungsbericht: ${p.label}',
    '${deDay(p.from)} – ${deDay(p.to)} · alle Beträge in EUR',
    'beschaffung_${isoDay(p.from)}_${isoDay(p.to)}',
    [Kpi('Käufe', '${r.buys.length}'), Kpi('Kaufpreis', _eur0(r.total)), Kpi('Gebühren', _eur0(r.fees))],
    [
      ReportSection('Käufe nach Datum',
          table: ReportTable(
            ['Datum', 'Name', 'Preis/Stück', 'Menge', 'Gewicht', 'Kaufpreis', 'Gebühren', 'Verkäufer/Herkunft'],
            [
              for (final t in r.buys)
                [
                  Cell(deDay(t.date)),
                  Cell(instruments[t.instrumentId]?.name ?? t.instrumentId,
                      sub: [category(instruments[t.instrumentId]!), if (t.article.isNotEmpty) t.article].join(' · ')),
                  Cell(_eur(t.price), sub: _txnGrams(instruments[t.instrumentId], t) > 0 ? '${fmtEur(t.price / _txnGrams(instruments[t.instrumentId], t))}/g' : ''),
                  Cell(_qty(t.quantity)),
                  Cell(_txnGrams(instruments[t.instrumentId], t) > 0 ? fmtWeight(t.quantity * _txnGrams(instruments[t.instrumentId], t)) : '–'),
                  Cell(_eur(t.quantity * t.price)),
                  Cell(t.fees == 0 ? '–' : _eur(t.fees)),
                  Cell(t.source.isEmpty ? '(ohne Angabe)' : t.source, muted: t.source.isEmpty),
                ],
            ],
            numeric: {2, 3, 4, 5, 6},
            footer: [
              const Cell('Summe'),
              Cell('${r.buys.length} Käufe'),
              const Cell(''),
              const Cell(''),
              Cell(_weightSum([
                for (final t in r.buys)
                  if (instruments[t.instrumentId] != null)
                    (instruments[t.instrumentId]!, t.quantity * _txnGrams(instruments[t.instrumentId], t))
              ])),
              Cell(_eur(r.total)),
              Cell(_eur(r.fees)),
              Cell('gesamt ${_eur(total)}')
            ],
            flex: {1: 3, 7: 2},
          )),
      if (years.length > 1)
        ReportSection('Jahressummen',
            table: ReportTable(
              ['Jahr', 'Käufe', 'Kaufpreis', 'Gebühren', 'Gesamt'],
              [
                for (final y in years)
                  [
                    Cell('$y'),
                    Cell('${r.byYear[y]!.$1}'),
                    Cell(_eur(r.byYear[y]!.$2)),
                    Cell(_eur(r.byYear[y]!.$3)),
                    Cell(_eur(r.byYear[y]!.$2 + r.byYear[y]!.$3)),
                  ],
              ],
              numeric: {1, 2, 3, 4},
            )),
      ReportSection('Nach Verkäufer/Herkunft',
          table: ReportTable(
            ['Verkäufer/Herkunft', 'Käufe', 'Betrag inkl. Gebühren', 'Anteil'],
            [
              for (final e in src)
                [
                  Cell(e.key, muted: e.key.startsWith('(')),
                  Cell('${e.value.$1}'),
                  Cell(_eur(e.value.$2)),
                  Cell(total > 0 ? '${fmtNum(e.value.$2 / total * 100, digits: 1)} %' : '–'),
                ],
            ],
            numeric: {1, 2, 3},
            flex: {0: 3},
          ),
          bars: [for (final e in src) Bar(e.key, e.value.$2)]),
      ReportSection('Nach Assetkategorie',
          table: ReportTable(
            ['Kategorie', 'Käufe', 'Betrag inkl. Gebühren', 'Anteil'],
            [
              for (final e in cats)
                [
                  Cell(e.key),
                  Cell('${e.value.$1}'),
                  Cell(_eur(e.value.$2)),
                  Cell(total > 0 ? '${fmtNum(e.value.$2 / total * 100, digits: 1)} %' : '–'),
                ],
            ],
            numeric: {1, 2, 3},
            flex: {0: 3},
          )),
      if (r.disposals.isNotEmpty)
        ReportSection('Abgänge (Verkäufe) im Zeitraum',
            table: ReportTable(
              ['Datum', 'Name', 'Preis/Stück', 'Menge', 'Erlös', 'Gebühren', 'Käufer'],
              [
                for (final t in r.disposals)
                  [
                    Cell(deDay(t.date)),
                    Cell(instruments[t.instrumentId]?.name ?? t.instrumentId),
                    Cell(_eur(t.price)),
                    Cell(_qty(t.quantity)),
                    Cell(_eur(t.quantity * t.price)),
                    Cell(t.fees == 0 ? '–' : _eur(t.fees)),
                    Cell(t.source.isEmpty ? '–' : t.source),
                  ],
              ],
              numeric: {2, 3, 4, 5},
              flex: {1: 3, 6: 2},
            )),
      ReportSection('Hinweise', notes: [
        'Kaufpreis = Menge × Preis je Stück ohne Gebühren; Gebühren (Versand, Ordergebühr) separat.',
        'Verkäufer/Herkunft pflegst du in der Buchung (Feld „Verkäufer / Herkunft“) oder per CSV-Spalte „herkunft“.',
        'Umfang: $scope.',
      ]),
    ],
  );
}

// ------------------------------------------------------------------ Bestandsliste

ReportDoc holdingsDoc(DevelopmentReport r, DateTime at, String scope, String basisNote) {
  final cost = r.open.fold<double>(0, (a, o) => a + o.cost);
  return ReportDoc(
    'Bestandsliste zum ${deDay(at)}',
    'Positionen mit Menge, Einstand und Wert · alle Beträge in EUR',
    'bestandsliste_${isoDay(at)}',
    [Kpi('Positionen', '${r.open.length}'), Kpi('Wert', _eur0(r.end)), Kpi('Einstand', _eur0(cost)), ..._metalKpis(r.open)],
    [
      ReportSection('Positionen',
          table: ReportTable(
            ['Wert', 'Kategorie', 'Menge', 'seit', 'Einstand', 'Kurs/Preis', 'Wert', 'Bewertung'],
            [
              for (final o in r.open)
                [
                  Cell(o.inst.name,
                      sub: [if (o.inst.isin.isNotEmpty) o.inst.isin, if (o.inst.fineGrams > 0) '${fmtNum(o.inst.fineGrams, digits: 2)} g fein je Stück'].join(' · ')),
                  Cell(o.category),
                  Cell(_qty(o.qty), sub: _weight(o)),
                  Cell(o.since == null ? '–' : deDay(o.since!)),
                  Cell(_eur(o.cost), sub: o.grams > 0 ? 'Ø ${_gramPrice(o, o.cost)}' : ''),
                  Cell(_eur(o.unit), sub: _gramPrice(o, o.value)),
                  Cell(_eur(o.value)),
                  Cell(o.basis),
                ],
            ],
            numeric: {2, 4, 5, 6},
            footer: [
              const Cell('Summe'),
              const Cell(''),
              Cell(_weightSum([for (final o in r.open) (o.inst, o.grams)])),
              const Cell(''),
              Cell(_eur(cost)),
              const Cell(''),
              Cell(_eur(r.end)),
              const Cell('')
            ],
            flex: {0: 3, 7: 2},
          )),
      ReportSection('Nach Assetkategorie',
          table: ReportTable(
            ['Kategorie', 'Wert', 'Anteil'],
            [
              for (final c in r.categories.where((c) => c.end > 0))
                [Cell(c.name), Cell(_eur(c.end)), Cell(r.end > 0 ? '${fmtNum(c.end / r.end * 100, digits: 1)} %' : '–')],
            ],
            numeric: {1, 2},
          )),
      ReportSection('Hinweise', notes: [
        'Bewertung: $basisNote',
        'Einstand nach Durchschnittskosten inklusive Gebühren.',
        'Umfang: $scope.',
      ]),
    ],
  );
}

// ------------------------------------------------------------------ Verkäufe

ReportDoc salesDoc(DevelopmentReport r, String scope) {
  final p = r.period;
  final s = r.salesInPeriod.reversed.toList();
  final byYear = <int, (int, double, double, double)>{};
  for (final x in s) {
    final y = byYear[x.date.year] ?? (0, 0.0, 0.0, 0.0);
    byYear[x.date.year] = (y.$1 + 1, y.$2 + x.cost, y.$3 + x.proceeds, y.$4 + x.gain);
  }
  final proceeds = s.fold<double>(0, (a, x) => a + x.proceeds);
  final years = byYear.keys.toList()..sort();
  return ReportDoc(
    'Verkaufsbericht: ${p.label}',
    '${deDay(p.from)} – ${deDay(p.to)} · alle Beträge in EUR',
    'verkaeufe_${isoDay(p.from)}_${isoDay(p.to)}',
    [Kpi('Verkäufe', '${s.length}'), Kpi('Erlös', _eur0(proceeds)), Kpi('Ergebnis', _sgn0(r.realized), up: _tone(r.realized))],
    [
      ReportSection('Verkäufe mit Einstand und Erlös',
          table: ReportTable(
            ['Verkauf am', 'Wert', 'Menge', 'Einstand', 'Erlös', 'Gewinn/Verlust', 'Haltedauer'],
            [
              for (final x in s)
                [
                  Cell(deDay(x.date)),
                  Cell(x.inst.name, sub: [if (x.source.isNotEmpty) 'an ${x.source}', 'gekauft ab ${deDay(x.since)}'].join(' · ')),
                  Cell(_qty(x.qty)),
                  Cell(_eur(x.cost)),
                  Cell(_eur(x.proceeds)),
                  Cell(_sgn(x.gain), up: _tone(x.gain), sub: _pct(x.gainPct)),
                  Cell(_held(x.heldDays)),
                ],
            ],
            numeric: {2, 3, 4, 5},
            flex: {1: 3},
          )),
      ReportSection('Summe je Jahr',
          table: ReportTable(
            ['Jahr', 'Verkäufe', 'Einstand', 'Erlös', 'Ergebnis'],
            [
              for (final y in years)
                [
                  Cell('$y'),
                  Cell('${byYear[y]!.$1}'),
                  Cell(_eur(byYear[y]!.$2)),
                  Cell(_eur(byYear[y]!.$3)),
                  Cell(_sgn(byYear[y]!.$4), up: _tone(byYear[y]!.$4)),
                ],
            ],
            numeric: {1, 2, 3, 4},
          )),
      ReportSection('Hinweise', notes: [
        'Einstand nach Durchschnittskosten inklusive Gebühren, Erlös nach Gebühren; Steuern sind nicht berücksichtigt.',
        'Haltedauer ab dem ersten Kauf, seit dem die Position ununterbrochen bestand.',
        'Umfang: $scope.',
      ]),
    ],
  );
}

/// Alle Tabellen eines Berichts als eine CSV-Datei (Abschnitt als eigene Zeile).
String reportCsv(ReportDoc d) {
  final rows = <List<String>>[
    [d.title],
    [d.subtitle],
    for (final k in d.summary) [k.label, k.value],
  ];
  for (final s in d.sections) {
    rows.add([]);
    rows.add([s.heading]);
    for (final k in s.kpis) {
      rows.add([k.label, k.value, k.hint]);
    }
    final t = s.table;
    if (t != null) {
      rows.add(t.headers);
      for (final r in t.rows) {
        rows.add([for (final c in r) c.sub.isEmpty ? c.text : '${c.text} (${c.sub})']);
      }
      if (t.footer != null) rows.add([for (final c in t.footer!) c.text]);
    }
    for (final n in s.notes) {
      rows.add([n]);
    }
  }
  return writeCsv(const ['HeimTicker-Bericht'], rows);
}
