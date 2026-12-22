// Firmenbewertung (ab 0.10.0) – gleiche Fälle wie reference/test_company.py.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/analysis.dart';
import 'package:tvlight/core/company.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/security.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

Map<String, dynamic> row(num val, String end, {String? start, String filed = '2025-03-01', String form = '10-K'}) =>
    {'val': val, 'end': end, 'filed': filed, 'form': form, if (start != null) 'start': start};

final secJson = {
  'entityName': 'Beispiel Corp',
  'facts': {
    'us-gaap': {
      'Revenues': {
        'units': {
          'USD': [
            row(100, '2024-01-28', start: '2023-01-30', filed: '2024-02-20'),
            row(160, '2025-01-26', start: '2024-01-29', filed: '2025-02-20'),
            row(30, '2024-04-28', start: '2024-01-29', filed: '2024-05-20', form: '10-Q'),
            row(40, '2024-07-28', start: '2024-04-29', filed: '2024-08-20', form: '10-Q'),
            row(42, '2024-10-27', start: '2024-07-29', filed: '2024-11-20', form: '10-Q'),
            row(50, '2025-04-27', start: '2025-01-27', filed: '2025-05-20', form: '10-Q'),
            row(70, '2024-07-28', start: '2024-01-29', filed: '2024-08-20', form: '10-Q'),
          ]
        }
      },
      'NetIncomeLoss': {
        'units': {
          'USD': [
            row(20, '2024-01-28', start: '2023-01-30', filed: '2024-02-20'),
            row(64, '2025-01-26', start: '2024-01-29', filed: '2025-02-20'),
            row(10, '2024-04-28', start: '2024-01-29', filed: '2024-05-20', form: '10-Q'),
            row(15, '2024-07-28', start: '2024-04-29', filed: '2024-08-20', form: '10-Q'),
            row(17, '2024-10-27', start: '2024-07-29', filed: '2024-11-20', form: '10-Q'),
            row(25, '2025-04-27', start: '2025-01-27', filed: '2025-05-20', form: '10-Q'),
          ]
        }
      },
      'EarningsPerShareDiluted': {
        'units': {
          'USD/shares': [
            row(0.8, '2024-01-28', start: '2023-01-30', filed: '2024-02-20'),
            row(2.56, '2025-01-26', start: '2024-01-29', filed: '2025-02-20'),
          ]
        }
      },
      'StockholdersEquity': {
        'units': {
          'USD': [
            row(200, '2025-01-26', filed: '2025-02-20'),
            row(220, '2025-04-27', filed: '2025-05-20', form: '10-Q'),
          ]
        }
      },
      'Assets': {
        'units': {
          'USD': [row(400, '2025-04-27', filed: '2025-05-20', form: '10-Q')]
        }
      },
    },
    'dei': {
      'EntityCommonStockSharesOutstanding': {
        'units': {
          'shares': [
            row(25, '2025-02-15', filed: '2025-02-20'),
            row(25, '2025-05-15', filed: '2025-05-20', form: '10-Q'),
          ]
        }
      }
    },
  },
};

CompanyFacts facts() => parseSecCompanyFacts(jsonEncode(secJson), 'BSPL');

void main() {
  test('Geschäftsjahr und Quartal', () {
    expect(fiscalYearOf(d(2025, 4, 27), 1), 2026);
    expect(fiscalQuarterOf(d(2025, 4, 27), 1), 1);
    expect(fiscalQuarterOf(d(2025, 7, 27), 1), 2);
    expect(fiscalQuarterOf(d(2025, 10, 26), 1), 3);
    expect(fiscalYearOf(d(2026, 1, 25), 1), 2026);
    expect(fiscalQuarterOf(d(2026, 1, 25), 1), 4);
    expect(fiscalQuarterOf(d(2025, 3, 31), 12), 1);
    expect(fiscalQuarterOf(d(2025, 12, 31), 12), 4);
    expect(fiscalYearOf(d(2023, 9, 30), 9), 2023);
    expect(fiscalYearOf(d(2022, 10, 1), 9), 2022);
    expect(fiscalQuarterOf(d(2022, 10, 1), 9), 4);
    expect(fiscalQuarterOf(d(2022, 12, 31), 9), 1);
  });

  test('Jahre, Quartale, abgeleitetes Q4', () {
    final f = facts();
    expect(f.fyEndMonth, 1);
    expect(f.years.map((p) => p.fy), [2024, 2025]);
    expect(f.quarters.map((p) => (p.fy, p.q)), [(2025, 1), (2025, 2), (2025, 3), (2025, 4), (2026, 1)]);
    final q4 = f.quarters[3];
    expect(q4.values['revenue'], 160 - 30 - 40 - 42);
    expect(q4.derived.contains('revenue'), isTrue);
    expect(q4.values.containsKey('eps'), isFalse);
  });

  test('Stichtage und Deckblatt-Aktienzahl', () {
    final f = facts();
    expect(f.years.last.values['equity'], 200);
    expect(f.years.last.values['sharesOut'], 25);
    expect(f.quarters.last.values['equity'], 220);
  });

  test('TTM und Kennzahlen', () {
    final f = facts();
    final r = ttm(f, 'revenue')!;
    expect(r.$1, 40 + 42 + 48 + 50);
    expect(r.$2, d(2025, 4, 27));
    expect(ttm(f, 'eps')!.$1, 2.56);
    final m = companyMetrics(f, 51.2);
    expect(m.marketCap, closeTo(51.2 * 25, 1e-9));
    expect(m.pe, closeTo(20.0, 1e-9));
    expect(m.netMargin, closeTo((15 + 17 + 22 + 25) / 180, 1e-12));
    expect(m.pb, closeTo(51.2 * 25 / 220, 1e-9));
    expect(m.equityRatio, closeTo(220 / 400, 1e-12));
  });

  test('Aktiensplit erkannt', () {
    final raw = <RawFact>[
      for (var i = 0; i < 4; i++) RawFact('revenue', d(2020 + i, 1, 1), d(2020 + i, 12, 31), 100, 'x'),
      for (final (i, s) in [(0, 10.0), (1, 10.0), (2, 40.0), (3, 40.0)])
        RawFact('shares', d(2020 + i, 1, 1), d(2020 + i, 12, 31), s, 'x'),
      for (final (i, e) in [(0, 8.0), (1, 9.0), (2, 2.5), (3, 3.0)]) RawFact('eps', d(2020 + i, 1, 1), d(2020 + i, 12, 31), e, 'x'),
    ];
    final f = buildFacts('SEC', 'X', 'X', 'USD', raw);
    expect(f.years.map((p) => p.values['shares']), [40, 40, 40, 40]);
    expect(f.years.map((p) => p.values['eps']), [2, 2.25, 2.5, 3]);
    expect(f.notes, isNotEmpty);
  });

  test('Wachstum p. a. und Jahresgrenze', () {
    final raw = [
      for (var i = 0; i < 12; i++) RawFact('revenue', d(2015 + i, 1, 1), d(2015 + i, 12, 31), 100 * _pow(1.1, i), 'x'),
    ];
    final f = buildFacts('SEC', 'X', 'X', 'USD', raw, maxYears: 10);
    expect(f.years.length, 10);
    expect(cagr(f, 'revenue', 5), closeTo(0.10, 1e-9));
    expect(buildFacts('SEC', 'X', 'X', 'USD', raw, maxYears: 0).years.length, 12);
  });

  test('ESEF xBRL-JSON: Konzernwerte ohne Segmente, bevorzugter Begriff', () {
    final body = jsonEncode({
      'facts': {
        'f1': {
          'value': '1000',
          'dimensions': {
            'concept': 'ifrs-full:Revenue',
            'entity': 'lei:X',
            'period': '2023-01-01T00:00:00/2024-01-01T00:00:00',
            'unit': 'iso4217:EUR'
          }
        },
        'f2': {
          'value': '400',
          'dimensions': {
            'concept': 'ifrs-full:Revenue',
            'entity': 'lei:X',
            'period': '2023-01-01T00:00:00/2024-01-01T00:00:00',
            'unit': 'iso4217:EUR',
            'ifrs-full:SegmentsAxis': 'x:A'
          }
        },
        'f3': {
          'value': '5000',
          'dimensions': {'concept': 'ifrs-full:Equity', 'entity': 'lei:X', 'period': '2024-01-01T00:00:00', 'unit': 'iso4217:EUR'}
        },
        'f4': {
          'value': '4800',
          'dimensions': {
            'concept': 'ifrs-full:EquityAttributableToOwnersOfParent',
            'entity': 'lei:X',
            'period': '2024-01-01T00:00:00',
            'unit': 'iso4217:EUR'
          }
        },
      }
    });
    final raw = parseXbrlJson(body, filed: '2024-03-01');
    expect(raw.length, 3);
    expect(xbrlCurrency(body), 'EUR');
    final f = buildFacts('ESEF', 'X', 'X', 'EUR', raw);
    final y = f.years.first;
    expect(y.fy, 2023);
    expect(y.end, d(2023, 12, 31));
    expect(y.values['revenue'], 1000);
    expect(y.values['equity'], 4800);
  });

  test('Ampel nach Standardregeln', () {
    String lvl(List<RatingItem> r, String k) => r.firstWhere((x) => x.key == k).level;
    final r1 = companyRating(const CompanyMetrics(revCagr5: 0.12, netMargin: 0.2, pe: 35, equityRatio: 0.5, divYield: 0.03, payout: 0.5),
        peMean5: 48);
    expect(lvl(r1, 'growth'), 'G');
    expect(lvl(r1, 'profit'), 'G');
    expect(lvl(r1, 'valuation'), 'G');
    expect(lvl(r1, 'balance'), 'G');
    expect(lvl(r1, 'dividend'), 'G');
    expect(lvl(r1, 'trend'), 'N');
    final r2 = companyRating(const CompanyMetrics(revCagr3: 0.02, netMargin: -0.01, pe: 60, equityRatio: 0.25, divYield: 0.005, payout: 0.1),
        peMean5: 48);
    expect(lvl(r2, 'growth'), 'Y');
    expect(lvl(r2, 'profit'), 'R');
    expect(lvl(r2, 'valuation'), 'Y');
    expect(lvl(r2, 'balance'), 'Y');
    expect(lvl(r2, 'dividend'), 'Y');
    final r3 = companyRating(const CompanyMetrics(pe: 80, equityRatio: 0.1, divYield: 0.05, payout: 1.3), peMean5: 48);
    expect(lvl(r3, 'valuation'), 'R');
    expect(lvl(r3, 'balance'), 'R');
    expect(lvl(r3, 'dividend'), 'R');
    expect(lvl(companyRating(const CompanyMetrics(pe: 14)), 'valuation'), 'G');
    expect(lvl(companyRating(const CompanyMetrics(pe: 40)), 'valuation'), 'R');
    final up = [for (var i = 0; i < 260; i++) 100.0 + i];
    expect(lvl(companyRating(const CompanyMetrics(), closes: up), 'trend'), 'Y'); // über der Linie, RSI 100
  });

  test('Fibonacci auf- und abwärts', () {
    final f = fibonacci([10, 8, 12, 20, 18])!;
    expect(f.up, isTrue);
    expect(f.levels[2].$2, closeTo(14, 1e-9));
    final g = fibonacci([20, 15, 10, 12])!;
    expect(g.up, isFalse);
    expect(g.levels[0].$2, closeTo(10 + 10 * 0.236, 1e-9));
  });

  test('4-Stunden-Kerzen je Handelstag', () {
    final h = [for (var i = 0; i < 7; i++) Candle(DateTime.utc(2026, 12, 7, 14 + i, 30), 10.0 + i, 11.0 + i, 9.0 + i, 10.5 + i)];
    final out = aggregateCandles(h);
    expect(out.length, 2);
    expect(out[0].open, 10);
    expect(out[0].high, 14);
    expect(out[0].low, 9);
    expect(out[0].close, 13.5);
    expect(out[1].close, 16.5);
  });

  test('Wikipedia-Suchname und Quelle je Firma', () {
    expect(wikiQueryName('NVIDIA Corp'), 'NVIDIA');
    expect(wikiQueryName('Muster Holding AG'), 'Muster');
    expect(wikiQueryName('Apple Inc.'), 'Apple');
    expect(companySourceFor(isin: 'DE0007164600', usTicker: null), 'ESEF');
    expect(companySourceFor(isin: 'US67066G1040', usTicker: 'NVDA'), 'SEC');
    expect(companySourceFor(isin: 'CH0012032048', usTicker: null), 'MANUELL');
  });

  test('Eigene Werte haben Vorrang und ergänzen Zeiträume', () {
    final f = mergeManual(facts(), [ManualFact(2025, 0, 'revenue', 170), ManualFact(2026, 2, 'revenue', 55)]);
    expect(f.years.last.values['revenue'], 170);
    expect(f.years.last.manual.contains('revenue'), isTrue);
    expect(f.quarters.last.fy, 2026);
    expect(f.quarters.last.q, 2);
    final only = mergeManual(null, [ManualFact(2024, 0, 'revenue', 10)], name: 'Muster', currency: 'CHF');
    expect(only.source, 'MANUELL');
    expect(only.years.single.end, d(2024, 12, 31));
  });

  test('SEC submissions: Berichte, 8-K-Punkte, Profil', () {
    final body = jsonEncode({
      'cik': '1045810',
      'name': 'BEISPIEL CORP',
      'sic': '3674',
      'sicDescription': 'Semiconductors & Related Devices',
      'fiscalYearEnd': '0126',
      'tickers': ['BSPL'],
      'exchanges': ['Nasdaq'],
      'filings': {
        'recent': {
          'accessionNumber': ['0001-25-000001', '0001-25-000002', '0001-25-000003'],
          'filingDate': ['2025-11-20', '2025-08-27', '2025-05-28'],
          'reportDate': ['2025-10-26', '', '2025-04-27'],
          'form': ['10-Q', '8-K', '4'],
          'primaryDocument': ['q3.htm', 'ek.htm', 'f4.xml'],
          'primaryDocDescription': ['10-Q', '8-K', ''],
          'items': ['', '2.02,9.01', ''],
        },
        'files': [
          {'name': 'CIK0001045810-submissions-001.json'}
        ],
      }
    });
    final (p, fs, files) = parseSecSubmissions(body);
    expect(p.sicDescription, startsWith('Semiconductors'));
    expect(fs.length, 2); // Formular 4 nicht
    expect(fs.first.form, '10-Q');
    expect(fs.first.url, 'https://www.sec.gov/Archives/edgar/data/1045810/000125000001/q3.htm');
    expect(describe8k(fs[1].items), 'Geschäftszahlen');
    expect(files.single, contains('submissions-001'));
  });

  test('GLEIF, filings.xbrl.org und Wikipedia lesen', () {
    expect(parseGleif(jsonEncode({
      'data': [
        {
          'id': '529900ABCDEFGHIJKL12',
          'attributes': {
            'entity': {
              'legalName': {'name': 'Muster SE'}
            }
          }
        }
      ]
    }))!.$1, '529900ABCDEFGHIJKL12');
    final es = uniqueEsef(parseEsefFilings(jsonEncode({
      'data': [
        {
          'attributes': {'period_end': '2024-12-31', 'json_url': '/x/en.json', 'processed': '2025-04-01', 'country': 'DE'}
        },
        {
          'attributes': {'period_end': '2024-12-31', 'json_url': '/x/de.json', 'processed': '2025-04-02', 'country': 'DE'}
        },
        {
          'attributes': {'period_end': '2023-12-31', 'json_url': 'https://filings.xbrl.org/y.json', 'processed': '2024-04-01'}
        },
      ]
    })));
    expect(es.length, 2);
    expect(es.first.jsonUrl, 'https://filings.xbrl.org/x/de.json');
    final w = parseWikiSummary(
        jsonEncode({
          'title': 'Nvidia',
          'extract': 'Nvidia ist ein Halbleiterhersteller.',
          'content_urls': {
            'desktop': {'page': 'https://de.wikipedia.org/wiki/Nvidia'}
          }
        }),
        'de')!;
    expect(w.url, 'https://de.wikipedia.org/wiki/Nvidia');
    expect(parseWikiSearch(jsonEncode({
      'query': {
        'search': [
          {'title': 'Nvidia'}
        ]
      }
    })), 'Nvidia');
  });

  test('Chartmarke und eigene Angaben hin und zurück (Sicherung)', () {
    final m = ChartMark(id: 'm', instrumentId: 'i', kind: 'ZONE', d1: d(2026, 1, 2), v1: 100, v2: 120, text: 'Kaufzone');
    final m2 = ChartMark.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
    expect(m2.kind, 'ZONE');
    expect(m2.v2, 120);
    expect(m2.d2, isNull);
    final c = CompanyManual(instrumentId: 'i', peEstimates: {2027: 30.5}, facts: [ManualFact(2026, 1, 'eps', 1.2)], reports: [
      OwnReport(id: 'r', kind: 'GESCHAEFTSBERICHT', title: 'GB 2025', fy: 2025, date: d(2026, 3, 1), url: 'https://x/gb.pdf')
    ]);
    final c2 = CompanyManual.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(c2.peEstimates[2027], 30.5);
    expect(c2.facts.single.key, 'eps');
    expect(c2.reports.single.title, 'GB 2025');
    expect(CompanyManual(instrumentId: 'x').isEmpty, isTrue);
  });

  test('Sichere Dateinamen und größere Download-Grenze nur für SEC/ESEF', () {
    expect(safeFileName('../../etc/passwd'), '_.._etc_passwd');
    expect(safeFileName('Geschäftsbericht 2025.pdf'), 'Gesch_ftsbericht 2025.pdf');
    expect(safeFileName(''), 'datei');
    expect(largeDataHosts, containsAll(['data.sec.gov', 'filings.xbrl.org']));
    expect(largeDownloadBytes, greaterThan(maxDownloadBytes));
  });

  test('KGV-Verlauf nutzt das EPS bis zum jeweiligen Tag', () {
    final f = facts();
    final prices = [PricePoint(d(2024, 6, 3), 20), PricePoint(d(2025, 3, 3), 51.2)];
    final pe = peHistory(f, prices);
    expect(pe.first.value, closeTo(20 / 0.8, 1e-9)); // FY2024-EPS
    expect(pe.last.value, closeTo(20.0, 1e-9)); // FY2025-EPS 2,56
  });
}

double _pow(double b, int e) {
  var r = 1.0;
  for (var i = 0; i < e; i++) {
    r *= b;
  }
  return r;
}
