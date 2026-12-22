import 'dart:math';

// Dieselben Fälle wie reference/test_core.py. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/analysis.dart';
import 'package:tvlight/core/csv_io.dart';
import 'package:tvlight/core/dealer_import.dart';
import 'package:tvlight/core/wiki_content.dart';
import 'package:tvlight/core/engine.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/fundamentals.dart';
import 'package:tvlight/core/news.dart';
import 'package:tvlight/core/reports.dart';
import 'package:tvlight/core/style.dart';

DateTime d(int y, int m, int dd) => DateTime.utc(y, m, dd);

final coin = Instrument(
    id: 'muenze-1oz', name: 'Goldmünze 1 oz', kind: 'EDELMETALL', metal: 'GOLD', fineGrams: 31.1035, valuation: 'METALL');
final spot = {
  'GOLD': [PricePoint(d(2021, 3, 1), 50.0), PricePoint(d(2025, 6, 15), 89.0), PricePoint(d(2026, 11, 13), 100.0)]
};
final txs = [Txn(id: 't1', date: d(2021, 3, 1), type: 'KAUF', instrumentId: coin.id, quantity: 1, price: 1650.0)];
final manual = [
  ManualPrice(id: 'm1', date: d(2025, 6, 15), instrumentId: coin.id, kind: 'ANKAUF', price: 2700.0, source: 'Händler'),
  ManualPrice(id: 'm2', date: d(2025, 6, 15), instrumentId: coin.id, kind: 'VERKAUF', price: 2850.0, source: 'Händler'),
];

void main() {
  // ------------------------------------------------------------------ Edelmetall ab 0.6.0
  const g = 31.1035;
  final fSell0 = 1650 / g / 50, fSell1 = 2850 / g / 89;
  const ratio = 2700 / 2850;

  test('Heute: letzter Stichtag fortgeschrieben', () {
    final r = priceAt(coin, d(2026, 11, 13), txs, manual, const [], spot, Settings());
    expect(r.price, closeTo(3033.71, 0.01));
    expect(r.method, 'FORTGESCHRIEBEN');
  });

  test('Stichtag exakt', () {
    final r = priceAt(coin, d(2025, 6, 15), txs, manual, const [], spot, Settings());
    expect(r.price, closeTo(2700.0, 1e-6));
    expect(r.method, 'STICHTAG');
  });

  test('Kauftag: Ankauf aus Spanne der Stichtage', () {
    final r = priceAt(coin, d(2021, 3, 1), txs, manual, const [], spot, Settings());
    expect(r.price, closeTo(1650 * ratio, 1e-6));
    expect(r.method, 'STICHTAG');
  });

  test('Verkaufsbasis zwischen Kauf und Stichtag interpoliert', () {
    final t = d(2023, 4, 23);
    final r = priceAt(coin, t, txs, manual, const [], spot, Settings(metalBasis: 'VERKAUF'));
    final frac = daysBetween(d(2021, 3, 1), t) / daysBetween(d(2021, 3, 1), d(2025, 6, 15));
    expect(r.price, closeTo((fSell0 + (fSell1 - fSell0) * frac) * 50 * g, 1e-6));
    expect(r.method, 'INTERPOLIERT');
  });

  test('Mitte ist Mittel beider Seiten', () {
    final r = priceAt(coin, d(2025, 6, 15), txs, manual, const [], spot, Settings(metalBasis: 'MITTE'));
    expect(r.price, closeTo(2775.0, 1e-6));
  });

  test('Nur Kauf: Pauschalverhältnis', () {
    final r = priceAt(coin, d(2021, 3, 1), txs, const [], const [], spot, Settings());
    expect(r.price, closeTo(1650 * 0.97 / 1.04, 1e-6));
  });

  test('Kauf nicht als Stichtag: Pauschal', () {
    final tx = [Txn(id: 't', date: d(2021, 3, 1), type: 'KAUF', instrumentId: coin.id, quantity: 1, price: 1650, asQuote: false)];
    final r = priceAt(coin, d(2026, 11, 13), tx, const [], const [], spot, Settings(pauschalBuy: {'GOLD': 0.96}));
    expect(r.price, closeTo(0.96 * 100 * g, 1e-6));
    expect(r.method, 'PAUSCHAL');
  });

  test('Spot-Basis', () {
    final r = priceAt(coin, d(2026, 11, 13), txs, manual, const [], spot, Settings(metalBasis: 'SPOT'));
    expect(r.price, closeTo(3110.35, 1e-6));
    expect(r.method, 'SPOT');
  });

  test('Online-Beschaffung nutzt Online-Preis', () {
    final konto = Instrument(id: 'konto', name: 'Goldkonto', kind: 'EDELMETALL', metal: 'GOLD', fineGrams: 1,
        valuation: 'METALL', procurement: 'ONLINE');
    final r = priceAt(konto, d(2026, 11, 13), const [], manual, const [], spot, Settings());
    expect(r.price, closeTo(100, 1e-9));
    expect(r.method, 'ONLINE');
  });

  test('Gespeicherter Online-Preis und eigenes Gewicht des Stichtags', () {
    final mp = [
      ManualPrice(id: 'a', date: d(2025, 6, 15), instrumentId: coin.id, kind: 'ANKAUF', price: 85, fineGrams: 1,
          onlineEurPerGram: 90)
    ];
    final r = priceAt(coin, d(2025, 6, 15), const [], mp, const [], spot, Settings());
    expect(r.price, closeTo(85 / 90 * 89 * g, 1e-6));
  });

  test('Messpunkte quartalsweise', () {
    expect(measurementDates(d(2024, 2, 10), d(2025, 1, 15), 4),
        [d(2024, 2, 10), d(2024, 3, 31), d(2024, 6, 30), d(2024, 9, 30), d(2024, 12, 31), d(2025, 1, 15)]);
    expect(measurementDates(d(2020, 5, 1), d(2022, 3, 1), 1),
        [d(2020, 5, 1), d(2020, 12, 31), d(2021, 12, 31), d(2022, 3, 1)]);
    expect(measurementDates(d(2024, 1, 1), d(2024, 12, 31), 12).length, 13);
    expect(measurementDates(d(2006, 1, 15), d(2026, 11, 14), 4).length <= 86, isTrue);
  });

  test('Aktie: letzter bekannter Kurs und manueller Vorrang', () {
    final a = Instrument(id: 'abc', name: 'ABC AG', symbol: 'ABC.DE');
    final ser = [PricePoint(d(2024, 1, 2), 10.0), PricePoint(d(2024, 3, 28), 12.0)];
    final t = [Txn(id: 'x', date: d(2024, 1, 2), type: 'KAUF', instrumentId: 'abc', quantity: 10, price: 10, fees: 1)];
    final m = [ManualPrice(id: 'y', date: d(2024, 6, 30), instrumentId: 'abc', kind: 'KURS', price: 15)];
    expect(priceAt(a, d(2024, 3, 31), t, m, ser, const {}, Settings()).price, 12.0);
    final r = priceAt(a, d(2024, 6, 30), t, m, ser, const {}, Settings());
    expect(r.price, 15.0);
    expect(r.method, 'MANUELL');
  });

  test('Portfolio mit Verkauf und Dividende', () {
    final a = Instrument(id: 'abc', name: 'ABC AG', symbol: 'ABC.DE');
    final ser = {
      'abc': [PricePoint(d(2024, 1, 2), 10.0), PricePoint(d(2024, 6, 28), 15.0), PricePoint(d(2024, 12, 30), 20.0)]
    };
    final t = [
      Txn(id: '1', date: d(2024, 1, 2), type: 'KAUF', instrumentId: 'abc', quantity: 10, price: 10, fees: 1),
      Txn(id: '2', date: d(2024, 7, 1), type: 'VERKAUF', instrumentId: 'abc', quantity: 4, price: 15, fees: 1),
      Txn(id: '3', date: d(2024, 8, 1), type: 'DIVIDENDE', instrumentId: 'abc', quantity: 1, price: 3),
    ];
    final h = portfolioHistory(
        instruments: {'abc': a},
        transactions: t,
        manual: const [],
        series: ser,
        spotSeries: const {},
        settings: Settings(pointsPerYear: 2),
        until: d(2025, 1, 10));
    expect(h.map((p) => p.date).toList(), [d(2024, 1, 2), d(2024, 6, 30), d(2024, 12, 31), d(2025, 1, 10)]);
    expect(h.last.value, closeTo(120, 1e-9));
    expect(h.last.invested, closeTo(42, 1e-9));
    expect(h.last.income, closeTo(3, 1e-9));
    expect(h.last.gain, closeTo(81, 1e-9));
  });

  test('CSV hin und zurück', () {
    final text = exportTransactions({coin.id: coin}, txs);
    expect(text.startsWith('﻿datum;typ;position_id'), isTrue);
    var n = 0;
    final r = importTransactions(text, {}, () => 'id${n++}');
    expect(r.errors, isEmpty);
    expect(r.transactions.single.price, 1650.0);
    expect(r.newInstruments.single.fineGrams, closeTo(31.1035, 1e-9));
    expect(r.newInstruments.single.valuation, 'METALL');
    expect(r.transactions.single.fineGrams, closeTo(31.1035, 1e-9));
    final errs = <String>[];
    final mp = importManualPrices(exportManualPrices(manual), () => 'm${n++}', errs);
    expect(errs, isEmpty);
    expect(mp.map((p) => p.price).toList(), [2700.0, 2850.0]);
  });

  test('Historie-Export enthält Gesamtzeilen', () {
    final h = portfolioHistory(
        instruments: {coin.id: coin},
        transactions: txs,
        manual: manual,
        series: const {},
        spotSeries: spot,
        settings: Settings(pointsPerYear: 1),
        until: d(2026, 11, 13));
    final text = exportHistory({coin.id: coin}, h);
    expect('GESAMT'.allMatches(text).length, h.length);
    expect(text.contains('3033,71'), isTrue);
  });

  test('Zahlen lesen', () {
    expect(parseCsvNum('1.234,56'), closeTo(1234.56, 1e-9));
    expect(parseCsvNum('1234.56'), closeTo(1234.56, 1e-9));
    expect(parseCsvNum(''), 0.0);
  });

  test('Quoting im CSV', () {
    final rows = readCsv(writeCsv(['a', 'b'], [['x;y', 'sag "hallo"']]));
    expect(rows.single['a'], 'x;y');
    expect(rows.single['b'], 'sag "hallo"');
  });

  // ------------------------------------------------------------------ 0.2

  final bar = Instrument(
      id: 'ag-100g', name: 'Silberbarren 100 g', kind: 'EDELMETALL', metal: 'SILBER', fineGrams: 100, valuation: 'METALL');
  final agSpot = {
    'SILBER': [PricePoint(d(2024, 1, 2), 2.5), PricePoint(d(2026, 11, 13), 3.0)]
  };
  final agTx = [
    Txn(id: 'b1', date: d(2024, 1, 2), type: 'KAUF', instrumentId: bar.id, quantity: 3, price: 290, fees: 5,
        article: 'Barren 100 g', fineGrams: 100)
  ];
  final coinQ = DealerQuote(id: 'q1', date: d(2024, 1, 2), metal: 'SILBER', article: 'Maple Leaf 1 oz',
      fineGrams: 31.1035, buy: 70, sell: 90, dealer: 'Händler B');

  test('Andere Gewichtsklasse liefert nur das Verhältnis', () {
    final r = priceAt(bar, d(2026, 11, 13), agTx, const [], const [], agSpot, Settings(), [coinQ]);
    expect(r.price, closeTo(290 / 100 / 2.5 * (70 / 90) * 3.0 * 100, 1e-6));
    expect(r.method, 'FORTGESCHRIEBEN');
  });

  test('Eigener Händlerkurs schlägt Metallkurs am selben Tag', () {
    final own = DealerQuote(id: 'q2', date: d(2025, 1, 2), metal: 'SILBER', article: 'Barren 100 g',
        fineGrams: 100, buy: 240, instrumentId: bar.id);
    final met = DealerQuote(id: 'q3', date: d(2025, 1, 2), metal: 'SILBER', article: 'Barren 100 g',
        fineGrams: 100, buy: 250, dealer: 'X');
    final sp = {
      'SILBER': [PricePoint(d(2024, 1, 2), 2.5), PricePoint(d(2025, 1, 2), 2.6), PricePoint(d(2026, 11, 13), 3.0)]
    };
    final r = priceAt(bar, d(2026, 11, 13), agTx, const [], const [], sp, Settings(), [met, own]);
    expect(r.price, closeTo(240 / 260 * 3.0 * 100, 1e-6));
  });

  test('Plausibilität', () {
    final c = metalCurve(coin, txs, const [], const [], spot['GOLD']!, Settings());
    expect(metalWarnings(coin, txs, c).any((w) => w.contains('Ankauf')), isTrue);
    final c2 = metalCurve(coin, txs, manual, const [], spot['GOLD']!, Settings());
    expect(metalWarnings(coin, txs, c2), isEmpty);
  });

  test('Positionsergebnis mit und ohne Gebühren', () {
    final a = Instrument(id: 'abc', name: 'ABC AG', symbol: 'ABC.DE');
    final t = [
      Txn(id: '1', date: d(2024, 1, 2), type: 'KAUF', instrumentId: 'abc', quantity: 10, price: 10, fees: 2),
      Txn(id: '2', date: d(2024, 7, 1), type: 'VERKAUF', instrumentId: 'abc', quantity: 4, price: 15, fees: 1.5),
      Txn(id: '3', date: d(2024, 8, 1), type: 'DIVIDENDE', instrumentId: 'abc', quantity: 1, price: 3, fees: 0.5),
    ];
    final ser = [PricePoint(d(2024, 1, 2), 10.0), PricePoint(d(2024, 12, 30), 20.0)];
    final r = positionResult(a, d(2025, 1, 10), t, const [], ser, const {}, Settings());
    expect([r.buyNet, r.buyGross, r.saleGross, r.saleNet], [100, 102, 60, 58.5]);
    expect(r.value, closeTo(120, 1e-9));
    expect(r.gain, closeTo(120 + 58.5 + 2.5 - 102, 1e-9));
  });

  test('Historie mit Käufen und Verkäufen ab Startdatum', () {
    final a = Instrument(id: 'abc', name: 'ABC AG', symbol: 'ABC.DE');
    final t = [
      Txn(id: '1', date: d(2024, 1, 2), type: 'KAUF', instrumentId: 'abc', quantity: 10, price: 10, fees: 1),
      Txn(id: '2', date: d(2024, 7, 1), type: 'VERKAUF', instrumentId: 'abc', quantity: 4, price: 15, fees: 1),
    ];
    final h = portfolioHistory(
        instruments: {'abc': a},
        transactions: t,
        manual: const [],
        series: {'abc': [PricePoint(d(2024, 1, 2), 10.0)]},
        spotSeries: const {},
        settings: Settings(),
        until: d(2025, 1, 10),
        from: d(2024, 6, 1),
        pointsPerYear: 12);
    expect(h.first.date, d(2024, 6, 1));
    expect([h.last.bought, h.last.sold, h.last.invested], [101, 59, 42]);
  });

  test('Messpunktdichte je Zeitraum', () {
    expect(chartPointsPerYear('1M', 4), 365);
    expect(chartPointsPerYear('1J', 4), 52);
    expect(chartPointsPerYear('5J', 4), 12);
    expect(chartPointsPerYear('10J', 4), 4);
  });

  test('Händlerkurse CSV hin und zurück', () {
    var n = 0;
    final errs = <String>[];
    final back = importDealerQuotes(exportDealerQuotes([coinQ]), () => 'x${n++}', errs);
    expect(errs, isEmpty);
    expect(back.single.buy, 70);
    expect(back.single.sell, 90);
    expect(back.single.fineGrams, closeTo(31.1035, 1e-9));
  });

  test('CSV-Format wird an der Kopfzeile erkannt', () {
    expect(detectCsvKind('\uFEFFdatum;position_id;preisart;preis;quelle\n'), 'STICHTAG');
    expect(detectCsvKind('datum;metall;artikel;feingewicht_g;ankauf;verkauf;haendler;position_id\n'), 'HAENDLER');
    expect(detectCsvKind('foo;bar\n'), 'UNBEKANNT');
  });

  // ------------------------------------------------------------ ab 0.3.0
  test('RSS und Atom werden gelesen, Ad-hoc erkannt', () {
    const rss = '<rss><channel><item><title>SAP hebt Prognose an - Handelsblatt</title>'
        '<link>https://news.google.com/a1</link><pubDate>Wed, 18 Nov 2026 10:15:00 GMT</pubDate>'
        '<source url="https://hb.de">Handelsblatt</source></item>'
        '<item><title><![CDATA[EQS-Adhoc: Muster AG &amp; Co senkt Ausblick]]></title>'
        '<link>https://eqs-news.com/b</link><pubDate>Tue, 17 Nov 2026 18:00:00 +0100</pubDate></item>'
        '</channel></rss>';
    final e = parseFeed(rss);
    expect(e.length, 2);
    expect(stripSourceSuffix(e[0].title, e[0].source), 'SAP hebt Prognose an');
    expect(e[0].published, DateTime.utc(2026, 11, 18, 10, 15));
    expect(e[1].title, 'EQS-Adhoc: Muster AG & Co senkt Ausblick');
    expect(e[1].published, DateTime.utc(2026, 11, 17, 17));
    expect(isAdhoc(e[1].title, ''), isTrue);
    final a = parseFeed('<feed><entry><title>T</title><link href="https://x.org/a?b=1&amp;c=2"/>'
        '<updated>2026-11-18T08:00:00Z</updated></entry></feed>');
    expect(a.single.link, 'https://x.org/a?b=1&c=2');
  });

  test('TradingView-Symbole', () {
    Instrument i(String s) => Instrument(id: s, name: s, symbol: s);
    expect(tradingViewSymbol(i('SAP.DE')), 'XETR:SAP');
    expect(tradingViewSymbol(i('BRK-B')), 'BRK.B');
    expect(tradingViewSymbol(i('SI=F')), 'COMEX:SI1!');
  });

  test('Indikatoren', () {
    expect(sma([1, 2, 3, 4, 5], 3), [null, null, 2, 3, 4]);
    expect(rsi([for (var i = 0; i < 30; i++) i.toDouble()]).last, 100);
    final m = macd(List.filled(60, 5.0));
    expect(m.macd.last!.abs() < 1e-12, isTrue);
    expect(maxDrawdown([100, 120, 60, 90]).max, -0.5);
    final rising = [for (var i = 0; i < 260; i++) 100 * pow(1.002, i) + (i.isOdd ? 0.3 : -0.3)];
    expect(technicalSignal(rising.map((e) => e.toDouble()).toList()).verdict, 'KAUFEN');
  });

  test('Zeitgewichtete Rendite ignoriert Zu- und Verkäufe', () {
    final d = DateTime.utc(2026);
    final idx = twrIndex([
      HistoryPoint(d, 1000, 1000, 0, const [], 1000, 0),
      HistoryPoint(d.add(const Duration(days: 30)), 3100, 3000, 0, const [], 3000, 0),
      HistoryPoint(d.add(const Duration(days: 60)), 1550, 3000, 0, const [], 3000, 1550),
    ]);
    expect((idx[1].value - 110).abs() < 1e-9, isTrue);
    expect((idx[2].value - 110).abs() < 1e-9, isTrue);
  });

  test('Vergleichsgruppe: gemeinsamer Start und gleichgewichteter Index', () {
    DateTime m(int x) => DateTime.utc(2026, x, 1);
    final a = [PricePoint(m(1), 10), PricePoint(m(2), 20), PricePoint(m(3), 20)];
    final b = [PricePoint(m(2), 50), PricePoint(m(3), 25)];
    final start = commonStart([a, b], m(1))!;
    expect(start, m(2));
    final idx = equalWeightIndex([a, b], start, [m(1), m(2), m(3)]);
    expect(idx.map((p) => p.value).toList(), [100, 75]);
  });

  test('Vergleich ab 0.9.0: gewählter Zeitraum bleibt, jüngere Werte als unvollständig', () {
    final a = [PricePoint(DateTime.utc(2021, 1, 4), 10), PricePoint(DateTime.utc(2026, 1, 5), 20)];
    final young = [PricePoint(DateTime.utc(2025, 6, 2), 50), PricePoint(DateTime.utc(2026, 1, 5), 75)];
    final start = compareStart([a, young], DateTime.utc(2021, 12, 6))!;
    expect(start, DateTime.utc(2021, 12, 6));
    expect(coversFrom(a, start), isTrue);
    expect(coversFrom(young, start), isFalse);
    expect(compareStart([young], DateTime.utc(1900)), DateTime.utc(2025, 6, 2));
    expect(normalize(young, start).first.value, 100);
    final idx = equalWeightIndex([a], start, [DateTime.utc(2021, 12, 6), DateTime.utc(2026, 1, 5)]);
    expect(idx.map((p) => p.value).toList(), [100, 200]);
  });

  test('Listen-CSV: Art erkennen, Zeilen ohne Symbol behalten', () {
    const text = '\uFEFFliste;name;symbol;art;isin;notiz\n'
        'Rohstoffe;Gold;GC=F;;;\n'
        'Krypto;Bitcoin;btc-eur;;;\n'
        'KI-Aktien;OpenAI;;AKTIE;;nicht börsennotiert\n';
    expect(detectCsvKind(text), 'LISTEN');
    final rows = parseListsCsv(text);
    expect(rows.length, 3);
    expect(rows[0].kind, 'ROHSTOFF');
    expect(rows[1].symbol, 'BTC-EUR');
    expect(rows[1].kind, 'KRYPTO');
    expect(rows[2].symbol, '');
  });

  // ------------------------------------------------------------ 0.5.1

  test('Assetkategorie: Vorschlag aus der Art, gepflegter Wert hat Vorrang', () {
    expect(assetClassFromKind('AKTIE'), 'Aktien');
    expect(assetClassFromKind('ETF'), 'ETF/Fonds');
    expect(assetClassFromKind('ETC', metal: 'GOLD'), 'Edelmetalle');
    expect(assetClassOf(coin), 'Edelmetalle');
    expect(assetClassOf(Instrument(id: 'x', name: 'X', assetClass: 'Tech')), 'Tech');
  });

  test('Buchungen-CSV: Verkäufer/Herkunft hin und zurück', () {
    final t = Txn(id: 'a', date: d(2026, 1, 10), type: 'KAUF', instrumentId: coin.id, quantity: 20, price: 88.14, source: 'Ophirium');
    final text = exportTransactions({coin.id: coin}, [t]);
    expect(text.split('\n').first.contains('herkunft'), isTrue);
    final back = importTransactions(text, {coin.id: coin}, () => 'n');
    expect(back.transactions.single.source, 'Ophirium');
  });

  test('Veränderung 1T/1W/1J', () {
    final pts = [for (var i = 0; i < 366; i++) PricePoint(d(2025, 11, 20 + i), 100.0 + i)];
    final now = d(2026, 11, 20);
    expect(periodChange(pts, '1T', now), closeTo(465 / 464 - 1, 1e-12));
    expect(periodChange(pts, '1W', now), closeTo(465 / 458 - 1, 1e-12));
    expect(periodChange(pts, '1J', now), closeTo(465 / 100 - 1, 1e-12));
    expect(periodChange(pts.sublist(356), '1M', now), isNull);
  });

  test('Durchschnittskosten und Verkauf wie im Berichtsentwurf (AMD)', () {
    final amd = Instrument(id: 'amd', name: 'AMD');
    final t = [
      Txn(id: '1', date: d(2025, 3, 3), type: 'KAUF', instrumentId: 'amd', quantity: 20, price: 95, fees: 9.9),
      Txn(id: '2', date: d(2026, 8, 14), type: 'VERKAUF', instrumentId: 'amd', quantity: 20, price: 165, fees: 9.9),
    ];
    final (hold, sales) = avgCostLedger({'amd': amd}, t, d(2026, 11, 20));
    expect(hold['amd']!.qty, 0);
    expect(sales.single.cost, closeTo(1909.9, 1e-9));
    expect(sales.single.gain, closeTo(1380.2, 1e-9));
  });

  test('Modified Dietz', () {
    expect(modifiedDietz(100, 110, const [], d(2026, 1, 1), d(2026, 12, 31)), closeTo(0.10, 1e-12));
    expect(modifiedDietz(100, 0, [(d(2026, 12, 31), -110.0)], d(2026, 1, 1), d(2026, 12, 31)), closeTo(0.10, 1e-12));
  });

  test('Entwicklungsbericht: Ergebnis = Endwert − Anfang − Käufe + Erlöse + Erträge', () {
    final x = Instrument(id: 'x', name: 'X');
    final t = [
      Txn(id: '1', date: d(2025, 6, 1), type: 'KAUF', instrumentId: 'x', quantity: 10, price: 10),
      Txn(id: '2', date: d(2026, 3, 1), type: 'KAUF', instrumentId: 'x', quantity: 10, price: 20),
      Txn(id: '3', date: d(2026, 6, 1), type: 'VERKAUF', instrumentId: 'x', quantity: 5, price: 30),
      Txn(id: '4', date: d(2026, 7, 1), type: 'DIVIDENDE', instrumentId: 'x', quantity: 1, price: 4),
    ];
    (double?, String) price(Instrument i, DateTime at) => (at.year == 2025 ? 12.0 : 25.0, 'Kurs');
    final r = developmentReport(
      instruments: {'x': x},
      txsSorted: t,
      period: periodFor('JAHR', d(2026, 11, 20), year: 2026),
      price: price,
      category: assetClassOf,
    );
    expect(r.start, 120); // 10 × 12 am 31.12.2025
    expect(r.buys, 200);
    expect(r.out, 154); // 150 Erlös + 4 Dividende
    expect(r.end, 375); // 15 × 25
    expect(r.result, closeTo(375 - 120 - 200 + 154, 1e-9));
    expect(r.realized, closeTo(150 - 5 * 300 / 20, 1e-9)); // Ø 15 €
    expect(r.unrealized, closeTo(375 - 15 * 15, 1e-9));
  });

  test('Kontrast und Textfarbe der Widgets', () {
    expect(contrastRatio('#FFFFFF', '#000000'), closeTo(21, 1e-9));
    expect(autoText('#0B1A2E'), '#FFFFFF');
    expect(autoText('#F3F2F1'), '#111111');
    final t = TileConfig(id: 't', type: 'EINZELWERT', look: 'EIGEN', bgColor: '#FFFFFF', alpha: 1);
    expect(resolveTileStyle(t, Settings())['text'], '#111111');
  });

  test('SEC companyfacts: nur ganze Geschäftsjahre, jüngste Einreichung gewinnt', () {
    const body = '{"entityName":"Example","cik":1,"facts":{"us-gaap":{'
        '"Revenues":{"units":{"USD":['
        '{"start":"2019-01-28","end":"2020-01-26","val":110,"filed":"2020-03-01","form":"10-K"},'
        '{"start":"2019-01-28","end":"2020-01-26","val":111,"filed":"2021-03-01","form":"10-K"},'
        '{"start":"2019-10-28","end":"2020-01-26","val":30,"filed":"2020-03-01","form":"10-Q"}]}},'
        '"NetIncomeLoss":{"units":{"USD":[{"start":"2019-01-28","end":"2020-01-26","val":20,"filed":"2020-03-01","form":"10-K"}]}}'
        '}}}';
    final f = parseCompanyFacts(body, 'EX');
    expect(f.years.single.year, 2020);
    expect(f.years.single.values['revenue'], 111);
    expect(f.years.single.netMargin, closeTo(20 / 111, 1e-12));
    expect(usTickerGuess('NVDA'), 'NVDA');
    expect(usTickerGuess('NVD.DE'), isNull);
  });

  // ------------------------------------------------------------------ 0.6.0 Händlerseiten
  test('Feingewicht aus Artikelnamen', () {
    expect(gramsFromName('Goldbarren 1 g Heraeus'), 1);
    expect(gramsFromName('2,5 Gramm Goldbarren'), 2.5);
    expect(gramsFromName('1/10 oz Krügerrand'), closeTo(3.11034768, 1e-9));
    expect(gramsFromName('Maple Leaf Silbermünze 1 Unze'), closeTo(31.1034768, 1e-9));
    expect(gramsFromName('Silberbarren 1 kg'), 1000);
    expect(gramsFromName('CombiBar 50 x 1 g Gold'), 50);
    expect(gramsFromName('Goldmünze Wiener Philharmoniker'), isNull);
  });

  test('Preise lesen', () {
    expect(parsePrice('2.345,67 €'), 2345.67);
    expect(parsePrice('ab 129,90 EUR'), 129.9);
    expect(parsePrice('2345.67'), 2345.67);
    expect(parsePrice('1.234'), 1234);
  });

  test('Händlerseite mit JSON-LD', () {
    const html = '<script type="application/ld+json">{"@type":"ItemList","itemListElement":['
        '{"@type":"ListItem","item":{"@type":"Product","name":"1 g Goldbarren Heraeus","offers":{"price":"138.50"}}},'
        '{"@type":"ListItem","item":{"@type":"Product","name":"Silberbarren 1 kg","offers":[{"price":1450}]}},'
        '{"@type":"Product","name":"Goldbarren 10 g","offers":{"price":"5.00"}}]}</script>';
    final r = parseDealerPage(html);
    expect([for (final x in r) '${x.metal} ${x.grams} ${x.sell}'], ['GOLD 1.0 138.5', 'SILBER 1000.0 1450.0']);
  });

  test('Händlerseite als Text mit Ankauf', () {
    const html = '<div class="p"><a>Goldbarren 10 g Umicore</a><span>1.289,00 €</span>'
        '<span>Ankauf</span><span>1.218,40 €</span></div>'
        '<div><h3>Silbermünze Maple Leaf 1 oz</h3><div>Preis 44,90&nbsp;€</div></div>';
    final r = parseDealerPage(html);
    expect([r[0].grams, r[0].sell, r[0].buy], [10, 1289.0, 1218.4]);
    expect([r[1].metal, r[1].sell, r[1].buy], ['SILBER', 44.9, null]);
  });

  // ------------------------------------------------------------------ 0.6.1 Kupfer, Umstellung
  test('Kupfer: Pfund in Gramm', () {
    final pts = spotEurPerGram([PricePoint(d(2026, 11, 2), 5.0)], [PricePoint(d(2026, 11, 2), 1.25)],
        unitG: metalUnitG('KUPFER'));
    expect(pts.single.value, closeTo(5.0 / 1.25 / 453.59237, 1e-12));
    expect(metalUnitLabel('KUPFER'), 'lb');
  });

  test('Kupfer auf Händlerseite erkannt', () {
    final r = parseDealerPage('<div><a>Kupferbarren 1 kg</a><span>39,90 €</span></div>');
    expect([r.single.metal, r.single.grams, r.single.sell], ['KUPFER', 1000.0, 39.9]);
  });

  test('Gold auf Kurs GC=F mit Bestand: Hinweis zum Umstellen', () {
    final gc = Instrument(id: 'gc', name: 'Gold', kind: 'EDELMETALL', symbol: 'GC=F', metal: 'GOLD', valuation: 'KURS');
    final tx = [Txn(id: 'g1', date: d(2024, 1, 2), type: 'KAUF', instrumentId: 'gc', quantity: 1, price: 2000)];
    final c = metalCurve(gc, tx, const [], const [], const [], Settings());
    expect(metalWarnings(gc, tx, c).single, contains('umstellen'));
    expect(metalWarnings(gc, const [], c), isEmpty);
  });

  test('Gewicht lesbar', () {
    expect(fmtWeight(37.5), '37,50 g');
    expect(fmtWeight(2400), '2,40 kg');
    expect(fmtWeight(10), '10 g');
  });

  // ------------------------------------------------------------------ 0.6.2 Ankauf aus Aufschlag
  test('Fehlender Ankauf aus Aufschlag, Ankaufseite', () {
    final r = parseDealerPage('<div><a>Goldbarren 10 g</a><span>1.160,00 €</span></div>'
        '<div><a>Silberbarren 100 g</a><span>127,00 €</span></div>');
    double m(String metal) => defaultImportMarkup[metal]!;
    final c = completeOffers(r, m);
    expect(c[0].buy, closeTo(1000, 1e-9));
    expect(c[0].estimated, 'BUY');
    expect(c[1].buy, closeTo(100, 1e-9));
    final b = completeOffers(r, m, buyPage: true);
    expect([b[0].buy, b[0].estimated], [1160.0, 'SELL']);
    expect(b[0].sell, closeTo(1345.6, 1e-9));
  });

  // ------------------------------------------------------------------ 0.7.0 Bewertung je Kauf
  test('Gemischte Größen in einer Position = getrennte Positionen (alle Metalle)', () {
    for (final (metal, g1, g2) in [
      ('GOLD', 10.0, 5.0),
      ('SILBER', 1000.0, 31.1035),
      ('PLATIN', 31.1035, 10.0),
      ('PALLADIUM', 31.1035, 1.0),
      ('KUPFER', 1000.0, 31.1035),
    ]) {
      final t = d(2026, 11, 20);
      final sp = {metal: [PricePoint(d(2019, 1, 1), 1.0), PricePoint(t, 2.0)]};
      Instrument inst(String id, double g) =>
          Instrument(id: id, name: id, kind: 'EDELMETALL', metal: metal, fineGrams: g, valuation: 'METALL');
      final mix = inst('m', g1), a = inst('a', g1), b = inst('b', g2);
      Txn tx(String id, String iid, DateTime dt, double q, double p, double g) =>
          Txn(id: id, date: dt, type: 'KAUF', instrumentId: iid, quantity: q, price: p, fineGrams: g);
      final mixed = [tx('1', 'm', d(2020, 1, 1), 1, 1.1 * g1, g1), tx('2', 'm', d(2021, 1, 1), 2, 1.2 * g2, g2)];
      final sep = [tx('3', 'a', d(2020, 1, 1), 1, 1.1 * g1, g1), tx('4', 'b', d(2021, 1, 1), 2, 1.2 * g2, g2)];
      expect(metalGrams(mix, mixed, t), closeTo(g1 + 2 * g2, 1e-9), reason: metal);
      final vMix = priceAt(mix, t, mixed, const [], const [], sp, Settings()).price! * 3;
      final vSep = priceAt(a, t, sep, const [], const [], sp, Settings()).price! * 1 +
          priceAt(b, t, sep, const [], const [], sp, Settings()).price! * 2;
      expect(vMix, closeTo(vSep, 1e-6), reason: metal);
    }
  });

  test('Verkauf baut ältesten Kauf gleichen Gewichts ab', () {
    final mix = Instrument(id: 'm', name: 'Gold', kind: 'EDELMETALL', metal: 'GOLD', fineGrams: 10, valuation: 'METALL');
    final txs = [
      Txn(id: '1', date: d(2019, 8, 15), type: 'KAUF', instrumentId: 'm', quantity: 1, price: 437.96, fineGrams: 10),
      Txn(id: '2', date: d(2025, 5, 15), type: 'KAUF', instrumentId: 'm', quantity: 2, price: 477.39, fineGrams: 5),
      Txn(id: '3', date: d(2026, 1, 5), type: 'VERKAUF', instrumentId: 'm', quantity: 1, price: 480, fineGrams: 5),
    ];
    final lots = metalLots(mix, txs, d(2026, 11, 20));
    expect([for (final l in lots) '${l.grams}:${l.qty}'], ['10.0:1.0', '5.0:1.0']);
    expect(metalGrams(mix, txs, d(2026, 11, 20)), 15);
  });

  // ------------------------------------------------------------------ 0.7.0 Wiki
  test('Wiki: eindeutige Artikel und Zuordnung der Kennzahlen', () {
    final ids = {for (final a in builtInWiki) a.id};
    expect(ids.length, builtInWiki.length);
    expect(builtInWiki.length, greaterThanOrEqualTo(24));
    for (final label in ['RSI (14)', 'MACD (12/26/9)', 'Letztes Kreuzen 50/200', 'Abstand 200-Tage-Linie', 'Beta zu MSCI World',
      'Volatilität 1 Jahr', 'Indikator-Ampel', 'Gold/Silber-Verhältnis (10 Jahre)', 'Rendite (Modified Dietz)']) {
      final id = wikiIdFor(label);
      expect(id, isNotNull, reason: label);
      expect(ids.contains(id), isTrue, reason: label);
    }
    expect(wikiIdFor('Kurs'), isNull);
  });
}
