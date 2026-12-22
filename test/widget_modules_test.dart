import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/analysis.dart';
import 'package:tvlight/core/company.dart';
import 'package:tvlight/core/news.dart';
import 'package:tvlight/core/simulation.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/store.dart';
import 'package:tvlight/core/widget_modules.dart';

void main() {
  final now = DateTime.utc(2026, 12, 31);
  late AppStore s;
  setUp(() {
    s = AppStore();
    s.instruments['i'] = Instrument(id: 'i', name: 'Firma A');
  });

  Map<String, dynamic> tile(String module,
      {String type = 'FIRMA', String indicators = '', String scenario = '', String range = '1J', DateTime? from}) {
    final t = TileConfig(
        id: 'a',
        type: type,
        instrumentId: 'i',
        module: module,
        indicators: indicators,
        scenarioId: scenario,
        range: range);
    final base = <String, dynamic>{'headline': '–'};
    fillWidgetModule(s, t, base, now, from ?? DateTime.utc(2026));
    jsonEncode(base);
    return base;
  }

  test('Firmenchart zeigt für einen Tag nur das letzte Kurspaar', () {
    s.series['i'] = [for (var d = 27; d <= 31; d++) PricePoint(DateTime.utc(2026, 12, d), d.toDouble())];
    final b = tile('CHART', range: '1T');
    expect(b['headline'], fmtEur(31));
    expect(b['chart']['lines'].single, [30, 31]);
    expect(b['spark'], [30, 31]);
  });

  test('Ausgewählte Linien nutzen Vorlauf, Kerzen werden als Linie gekennzeichnet', () {
    final points = [for (var d = 1; d <= 240; d++) PricePoint(DateTime.utc(2026, 1, d), d.toDouble())];
    s.series['i'] = points;
    final b = tile('SMA', type: 'SPEZIAL', from: points[230].date, indicators: 'KURS,SMA200,BOLLINGER,KERZEN');
    expect(b['sub'], contains('Linie'));
    final c = b['chart'];
    expect(c['labels'], ['Kurs', 'SMA 200', 'Band oben', 'SMA 20', 'Band unten']);
    expect(c['lines'][1].first, sma(points.map((p) => p.value).toList(), 200)[230]);
    expect(c['dates'], hasLength(10));
    expect(tile('BOLLINGER', type: 'SPEZIAL', indicators: 'KURS,SMA50')['chart']['labels'], ['Kurs', 'SMA 50']);
    expect(tile('BOLLINGER', type: 'SPEZIAL')['chart']['lines'], hasLength(4));
  });

  test('RSI und MACD bleiben beim Abtasten synchron und behalten fehlende Startwerte', () {
    final values = [for (var i = 1; i <= 160; i++) (100 + i % 7).toDouble()];
    s.series['i'] = [for (var i = 0; i < values.length; i++) PricePoint(DateTime.utc(2026, 1, i + 1), values[i])];
    for (final m in ['RSI', 'MACD']) {
      final c = tile(m, type: 'SPEZIAL')['chart'];
      expect(c['dates'], hasLength(80));
      expect(c['lines'].first.first, isNull);
      expect(c['lines'].first.last, m == 'RSI' ? rsi(values).last : macd(values).macd.last);
      expect(c['lines'], everyElement(hasLength(80)));
    }
  });

  test('Drawdown, Fibonacci und Saisonalität beziehen sich auf die Auswahl', () {
    s.series['i'] = [
      PricePoint(DateTime.utc(2025), 500),
      PricePoint(DateTime.utc(2026), 100),
      PricePoint(DateTime.utc(2026, 2), 80)
    ];
    expect(tile('DRAWDOWN', type: 'SPEZIAL')['headline'], fmtPct(-0.2));
    expect(tile('FIB', type: 'SPEZIAL')['rows'][2]['value'], fmtEur(90));
    expect(tile('SAISON', type: 'SPEZIAL')['rows'][1]['value'], fmtPct(-0.2));
    expect(tile('RSI', type: 'SPEZIAL')['headline'], '–');
    expect(tile('RSI', type: 'SPEZIAL')['sub'], isNotEmpty);
  });

  test('Übersicht, Kennzahlen und Bewertung verwenden manuelle Zahlen und passende Kurswährung', () {
    s.instruments['i']!.currency = 'USD';
    s.series['i'] = [PricePoint(now, 20)];
    s.companyManual['i'] = CompanyManual(instrumentId: 'i', facts: [
      ManualFact(2025, 0, 'eps', 2),
      ManualFact(2025, 0, 'revenue', 100),
      ManualFact(2025, 0, 'netIncome', 10)
    ]);
    expect(tile('UEBERSICHT')['headline'], fmtEur(20));
    String pe() => tile('KENNZAHLEN')['rows'].firstWhere((r) => r['label'] == 'KGV')['value'];
    expect(pe(), '–');
    s.companyPrices['i|USD'] = [PricePoint(now, 24)];
    expect(pe(), fmtNum(12));
    expect(tile('BEWERTUNG')['rows'][1]['up'], true);
  });

  test('Berichte und Nachrichten bleiben firmenspezifisch und enthalten nur Weblinks', () {
    s.companyFilings['i'] = [Filing('10-K', DateTime.utc(2025), null, 'https://example.org/a', '')];
    s.companyManual['i'] = CompanyManual(instrumentId: 'i', reports: [
      OwnReport(id: 'r', kind: 'SONSTIGES', title: 'Eigener Bericht', fy: 2026, date: now, file: 'privat.pdf')
    ]);
    final b = tile('BERICHTE');
    expect(b['rows'].first['label'], 'Eigener Bericht');
    expect(b['links'], ['', 'https://example.org/a']);
    expect(jsonEncode(b), isNot(contains('privat.pdf')));
    for (final id in ['i', 'other']) {
      s.news.add(NewsItem(
          id: id,
          title: 'Meldung $id',
          link: 'https://example.org/$id',
          source: 'Quelle',
          providers: {},
          published: now,
          instrumentIds: {id}));
    }
    expect(tile('NACHRICHTEN')['links'], ['https://example.org/i']);
    s.instruments.clear();
    expect(tile('NACHRICHTEN')['sub'], 'Position nicht gefunden');
  });

  test('Restbestand und gespeichertes Szenario berücksichtigen Gebühren ohne Buchung', () {
    s.transactions
        .add(Txn(id: 't', date: DateTime.utc(2025), type: 'KAUF', instrumentId: 'i', quantity: 2, price: 10, fees: 1));
    s.settings.saleFeeFixed = 1;
    s.series['i'] = [PricePoint(now, 15)];
    expect(tile('BESTAND')['headline'], fmtEur(29));
    s.simScenarios.add(SimScenario(
        id: 'buy',
        instrumentId: 'i',
        name: 'Nachkauf',
        buyZoneId: '#',
        ownPrice: 10,
        qty: 1,
        sellZoneId: '#',
        ownSellPrice: 15));
    final b = tile('SIMULATION', scenario: 'buy');
    expect(b['rows'].last['value'], fmtEur(12));
    expect(tile('SIMULATION', scenario: 'deleted')['headline'], '–');
    expect(s.transactions, hasLength(1));
  });
}
