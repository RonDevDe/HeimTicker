import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/ui/history_page.dart';
import 'package:tvlight/ui/instrument_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvlight/core/providers.dart';
import 'package:tvlight/core/market_data.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/snapshot.dart';
import 'package:tvlight/core/store.dart';

http.Response fixture({String? currency = 'EUR', String symbol = 'VGWL.DE'}) => http.Response(jsonEncode({
  'chart': {'result': [{
    'meta': {'symbol': symbol, if (currency != null) 'currency': currency, 'dataGranularity': '1d'},
    'timestamp': [for (final y in [2020, 1999, 2001, 2001, 2002, 2003]) DateTime.utc(y).millisecondsSinceEpoch ~/ 1000],
    'indicators': {'quote': [{'close': [21, 9, 11, 14, null, 0]}]},
  }]},
}), 200);

class LocalStore extends AppStore {
  final Directory dir = Directory.systemTemp.createTempSync('ht03-');
  LocalStore(http.Client client) : super(provider: PriceProvider(client)) {
    settings.providerOn[providerYahoo] = true;
    addTearDown(() => dir.deleteSync(recursive: true));
  }
  @override
  Future<Directory> dataDir() async => dir;
  @override
  Future<void> publishSnapshots({bool rebuild = true}) async {}
}

void main() {
  final fund = Instrument(id: 'f', name: 'ETF', symbol: 'VGWL.DE', kind: 'ETF');
  final buy = DateTime.utc(1898, 3, 5);
  final old = DateTime.utc(1899, 3, 6);
  final recent = DateTime.utc(2020);
  late AppStore s;
  setUp(() {
    s = AppStore();
    s.instruments['f'] = fund;
    s.transactions.add(Txn(id: 't', date: buy, type: 'KAUF', instrumentId: 'f', quantity: 1, price: 8));
    s.manualPrices.add(ManualPrice(id: 'm', date: old, instrumentId: 'f', kind: 'KURS', price: 12));
    s.series['f'] = [PricePoint(old, 10), PricePoint(recent, 20)];
  });

  test('Max: alter Kauf, Stichtag vor Onlinekurs, keine erfundenen Zwischenwerte', () {
    final pts = s.chartSeries(fund, rangeStartFor('MAX', today()));
    expect(pts.map((p) => p.date), [buy, old, recent]);
    expect(pts.map((p) => p.value), [8, 12, 20]);
    expect(s.series['f']!.first.value, 10);
    expect(s.portfolioSeries('MAX').first.date, buy);
    s.series.clear();
    expect(s.chartSeries(fund, rangeStartFor('MAX', today())).length, 2);
    expect(s.chartSeries(fund, recent), isEmpty);
  });

  test('Yahoo Max: Tageskurse auch vor zehn Jahren, sortiert und ohne Leerwerte', () async {
    final urls = <Uri>[];
    final provider = PriceProvider(MockClient((req) async {
      urls.add(req.url);
      return fixture();
    }));
    final raw = await provider.yahooLong('VGWL.DE');
    expect(urls.single.queryParameters, {'interval': '1d', 'range': 'max'});
    expect(raw.points.map((p) => p.value), [9, 14, 21]);
  });

  test('Yahoo: kein Ersatz durch EUR und keine falsche Börse', () async {
    for (final response in [fixture(currency: null), fixture(symbol: 'VGWL.F')]) {
      final provider = PriceProvider(MockClient((req) async => response));
      await expectLater(provider.yahoo('VGWL.DE'), throwsException);
    }
  });

  test('Umrechnung ohne oder vor erstem EZB-Kurs liefert keine falschen EUR', () {
    final pts = s.series['f']!;
    expect(PriceProvider.toEur(pts, []), isEmpty);
    expect(PriceProvider.toEur(pts, [PricePoint(recent, 2)]).single.value, 10);
  });

  test('Normales Aktualisieren bewahrt ältere Yahoo-Kurse bei Teilantwort', () async {
    final store = LocalStore(MockClient((req) async => fixture()));
    store.instruments['f'] = fund;
    store.series['f'] = s.series['f']!;
    store.seriesInfo['f'] = SeriesInfo(providerYahoo, fund.symbol, 'EUR', recent);
    store.benchmark = [PricePoint(recent, 1)];
    store.benchmarkSymbol = store.settings.benchmark;
    expect(await store.refreshInstruments([fund]), isNull);
    expect(store.series['f']!.map((p) => p.value), [10, 9, 14, 21]);
  });

  test('Max-Schnappschüsse für Kurs und Portfolio beginnen mit Beschaffung', () {
    for (final type in ['KURSCHART', 'PORTFOLIO_CHART']) {
      final tile = TileConfig(id: type, type: type, title: type, instrumentId: 'f', range: 'MAX');
      final chart = buildTile(s, tile)['chart'] as Map;
      expect((chart['dates'] as List).first, isoDay(buy));
    }
  });

  test('Gezieltes Nachladen ergänzt nur Lücken und bleibt beim zweiten Mal stabil', () async {
    final urls = <Uri>[];
    final store = LocalStore(MockClient((req) async {
      urls.add(req.url);
      return fixture();
    }));
    store.instruments['f'] = fund;
    store.series['f'] = [PricePoint(DateTime.utc(2000), 13), PricePoint(recent, 20)];
    store.manualPrices.add(ManualPrice(id: 'm', date: DateTime.utc(2001), instrumentId: 'f', kind: 'KURS', price: 99));
    expect(await store.reloadYahooHistory(fund), 2);
    expect(await store.reloadYahooHistory(fund), 0);
    expect(urls.map((u) => u.path), List.filled(2, '/v8/finance/chart/VGWL.DE'));
    expect(store.series['f']!.map((p) => p.value), [9, 13, 14, 20]);
    expect(store.chartSeries(fund, buy).map((p) => p.value), [9, 13, 99, 20]);
    expect(store.priceOn(fund, DateTime.utc(2001)).price, 99);
    final cache = jsonDecode(File('${store.dir.path}/price-cache.json').readAsStringSync()) as Map;
    expect(cache['series']['f'], hasLength(4));
    expect(store.busy, isFalse);
  });

  test('Falsche Währung, Quelle oder deaktiviertes Yahoo: Cache unverändert', () async {
    var calls = 0;
    final store = LocalStore(MockClient((req) async {
      calls++;
      return fixture(currency: 'USD');
    }));
    store.instruments['f'] = fund;
    store.series['f'] = s.series['f']!;
    await expectLater(store.reloadYahooHistory(fund), throwsA(isA<SourceProblem>()));
    store.settings.providerOn[providerYahoo] = false;
    await expectLater(store.reloadYahooHistory(fund), throwsA(isA<SourceProblem>()));
    store.settings.providerOn[providerYahoo] = true;
    store.seriesInfo['f'] = SeriesInfo(providerYahoo, 'VGWL.F', 'EUR', recent);
    await expectLater(store.reloadYahooHistory(fund), throwsA(isA<SourceProblem>()));
    expect(calls, 1);
    expect(store.series['f'], same(s.series['f']));
    expect(store.busy, isFalse);
  });

  test('Manuelle Position: alte Stichtage statt künstlicher Monatswerte', () {
    final manual = Instrument(id: 'f', name: 'Sammlung', valuation: 'MANUELL');
    final pts = s.chartSeries(manual, rangeStartFor('MAX', today()));
    expect(pts.map((p) => p.date), [buy, old]);
    expect(pts.map((p) => p.value), [8, 12]);
  });

  test('Fremdwährung: nur mit passendem EUR-Bezug, keine Rückrechnung vor 1999', () async {
    final usd = Instrument(id: 'usd', name: 'US', currency: 'USD', symbol: 'ABC');
    var base = 'GBP';
    final store = LocalStore(MockClient((req) async {
      if (req.url.host == 'api.frankfurter.dev') {
        return http.Response(jsonEncode({'base': base, 'rates': {
          '2001-01-01': {'USD': 2}, '2020-01-01': {'USD': 3},
        }}), 200);
      }
      return fixture(currency: 'USD', symbol: 'ABC');
    }));
    store.instruments[usd.id] = usd;
    await expectLater(store.reloadYahooHistory(usd), throwsException);
    expect(store.series[usd.id], isNull);
    base = 'EUR';
    expect(await store.reloadYahooHistory(usd), 2);
    expect(store.series[usd.id]!.map((p) => p.value), [7, 7]);
    expect(store.seriesInfo[usd.id]!.note, contains('ohne EZB-Kurs'));
  });

  testWidgets('Beschaffungsbeginn, Kursbeginn, Lücken und Nachladen sind sichtbar', (tester) async {
    appStore.instruments['f'] = fund;
    appStore.transactions.addAll(s.transactions);
    appStore.series['f'] = s.series['f']!;
    appStore.settings.providerOn[providerYahoo] = true;
    addTearDown(() {
      appStore.instruments.clear();
      appStore.transactions.clear();
      appStore.series.clear();
      appStore.settings.providerOn.remove(providerYahoo);
    });
    await tester.binding.setSurfaceSize(const Size(1100, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: InstrumentPage(id: 'f')));
    expect(find.text('Yahoo-Historie nachladen'), findsOneWidget);
    expect(find.textContaining('Erstkauf: ${deDay(buy)}'), findsOneWidget);
    expect(find.textContaining('Onlinekurse: ${deDay(old)}'), findsOneWidget);
    expect(find.textContaining('Kurslücke'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HistoryPage())));
    expect(find.textContaining('Erste Beschaffung: ${deDay(buy)}'), findsOneWidget);
  });
}
