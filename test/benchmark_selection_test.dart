import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvlight/core/key_store.dart';
import 'package:tvlight/core/market_data.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/providers.dart';
import 'package:tvlight/core/snapshot.dart';
import 'package:tvlight/core/store.dart';

class _Store extends AppStore {
  final Directory dir;
  _Store(this.dir, http.Client client) : super(provider: PriceProvider(client), secrets: MemoryBackend()) {
    settings.providerOn[providerYahoo] = true;
  }
  @override
  Future<Directory> dataDir() async => dir;
  @override
  Future<void> publishSnapshots({bool rebuild = true}) async {}
}

void main() {
  test('Fehlende EZB-Kurse: kein falscher EUR-Wert, unabhängige Benchmarks bleiben abrufbar', () async {
    final dir = Directory.systemTemp.createTempSync('bench-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = _Store(dir, MockClient((req) async {
      if (req.url.host == 'api.frankfurter.dev') return http.Response('{"base":"EUR","rates":{}}', 200);
      final sym = req.url.pathSegments.last;
      return http.Response(
          jsonEncode({
            'chart': {
              'result': [
                {
                  'meta': {'symbol': sym, 'currency': sym == 'ACWI' ? 'USD' : 'EUR', 'dataGranularity': '1d'},
                  'timestamp': [1704067200, 1704153600],
                  'indicators': {
                    'quote': [
                      {
                        'close': [10, 12]
                      }
                    ]
                  },
                }
              ]
            }
          }),
          200);
    }));
    s.settings.srcMetal = sourceOff;
    s.settings.benchmark = 'ACWI';
    final t = TileConfig(id: 'a', type: 'KURS_BENCH', benchmark: 'VWCE.DE');
    s.tiles.add(t);
    await s.refreshPrices();
    expect(s.lastError, contains('ACWI'));
    expect(s.benchmark, isEmpty);
    expect(s.benchmarkFor(t).last.value, 12);
    s.settings.benchmark = 'VWCE.DE';
    expect(s.benchmark.last.value, 12);
  });
  test('Alt-Cache gehört nur zum gespeicherten Symbol, Gruppen ohne Index bleiben vollständig', () async {
    final dir = Directory.systemTemp.createTempSync('bench-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prices = [PricePoint(DateTime.utc(2024), 10), PricePoint(DateTime.utc(2024, 1, 2), 20)];
    File('${dir.path}/price-cache.json').writeAsStringSync(jsonEncode({
      'benchmarkSymbol': 'EUNL.DE',
      'benchmark': prices.map((p) => p.toJson()).toList(),
    }));
    final s = _Store(dir, MockClient((req) async => throw StateError('offline')));
    await s.load();
    expect(s.settings.benchmark, 'VWCE.DE');
    expect(s.benchmark, isEmpty);
    s.compareGroups.add(CompareGroup(id: 'g', name: 'Test', instrumentIds: ['i']));
    s.instruments['i'] = Instrument(id: 'i', name: 'Aktie', kind: 'AKTIE', symbol: 'I');
    s.series['i'] = prices;
    final t = TileConfig(id: 'g', type: 'VERGLEICH', instrumentId: 'g', range: 'MAX', benchmark: 'EUNL.DE');
    expect(buildTile(s, t)['chart']['labels'], ['Aktie', 'Gruppe', benchmarkLabels['EUNL.DE']]);
    for (final (type, module) in [('SPEZIAL', 'SMA'), ('FIRMA', 'CHART')]) {
      final tile = TileConfig(id: type, type: type, module: module, instrumentId: 'i', range: 'MAX', benchmark: 'EUNL.DE');
      expect(buildTile(s, tile)['sub'], contains('EUNL.DE'));
      tile.benchmark = '-';
      expect(buildTile(s, tile)['sub'], isNot(contains('EUNL.DE')));
    }
    t.benchmark = '-';
    final result = buildTile(s, t);
    expect(result['chart']['labels'], ['Aktie', 'Gruppe']);
    expect(result['chart']['colors'], hasLength(2));
    expect(result['chart']['lines'], hasLength(2));
    expect(result['rows'], hasLength(1));
    expect(result['title'], isNot(contains('Index')));
    final portfolio = TileConfig(id: 'p', type: 'PORTFOLIO_BENCH', benchmark: '-');
    expect(buildTile(s, portfolio)['title'], isNot(contains('Benchmark')));
  });
  test('App und Android teilen EUR-Cache je Symbol; Yahoo nutzt close, nicht adjclose', () async {
    final dir = Directory.systemTemp.createTempSync('bench-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final requests = <String>[];
    final client = MockClient((req) async {
      if (req.url.host == 'api.frankfurter.dev') {
        return http.Response('{"base":"EUR","rates":{"2024-01-01":{"USD":2},"2024-01-02":{"USD":4}}}', 200);
      }
      final sym = req.url.pathSegments.last;
      requests.add(sym);
      return http.Response(
          jsonEncode({
            'chart': {
              'result': [
                {
                  'meta': {'symbol': sym, 'currency': sym == 'ACWI' ? 'USD' : 'EUR', 'dataGranularity': '1d'},
                  'timestamp': [
                    for (final d in [1, 2]) DateTime.utc(2024, 1, d).millisecondsSinceEpoch ~/ 1000
                  ],
                  'indicators': {
                    'quote': [
                      {
                        'close': [10, 12]
                      }
                    ],
                    'adjclose': [
                      {
                        'adjclose': [8, 12]
                      }
                    ],
                  },
                }
              ]
            }
          }),
          200);
    });
    final s = _Store(dir, client);
    final t = TileConfig(id: 'a', type: 'KURS_BENCH', range: 'MAX', instrumentId: 'i', benchmark: 'ACWI');
    s.tiles.add(t);
    s.androidTiles.addAll([
      TileConfig(id: 'b', type: 'PORTFOLIO_BENCH', benchmark: ' acwi '),
      TileConfig(id: 'c', type: 'PORTFOLIO_BENCH', benchmark: '-'),
      TileConfig(id: 'd', type: 'PORTFOLIO_BENCH', benchmark: 'VGWL.DE')
    ]);
    expect(await s.refreshInstruments([]), isNull);
    expect(await s.refreshInstruments([]), isNull);
    expect(requests, unorderedEquals(['VWCE.DE', 'ACWI', 'VGWL.DE']));
    final loaded = _Store(dir, client);
    await loaded.load();
    loaded.instruments['i'] = Instrument(id: 'i', name: 'Test', kind: 'ETF', symbol: 'I');
    loaded.series['i'] = [PricePoint(DateTime.utc(2024), 1), PricePoint(DateTime.utc(2024, 1, 2), 2)];
    Map chart() => buildTile(loaded, t)['chart'] as Map;
    expect(chart()['labels'], ['Test', benchmarkLabels['ACWI']]);
    expect(chart()['lines'].last, [100, 60]);
    t.benchmark = '';
    expect(chart()['lines'].last, [100, 120]);
    t.benchmark = '-';
    expect(chart()['labels'], ['Test']);
    expect(buildTile(loaded, t)['sub'], isNot(contains('Index')));
    t.benchmark = 'MISSING';
    expect(chart()['lines'], hasLength(1));
    expect(buildTile(loaded, t)['sub'], contains('MISSING'));
    loaded.settings.benchmark = 'OTHER';
    expect(loaded.benchmark, isEmpty);
  });
  test('Neue Vorgabe, bestehende Wahl und Jahresbeginn', () {
    expect(Settings().benchmark, 'VWCE.DE');
    for (final symbol in ['', 'EUNL.DE', 'XYZ']) {
      expect(Settings.fromJson({'benchmark': symbol}).benchmark, symbol);
    }
    expect(benchmarkLabels.keys, containsAll(['VGWL.DE', 'VWCE.DE', 'IUSQ.DE', 'EUNL.DE', 'SPYI.DE']));
    expect(widgetRangeLabels, contains('YTD'));
    expect(rangeStartFor('YTD', DateTime.utc(2024, 7)), DateTime.utc(2024));
  });
  test('Raster für Charts mit Zeilen und Module', () {
    for (final type in [
      'FIRMA',
      'SPEZIAL',
      'ANALYSE',
      'VERGLEICH',
      'KURSCHART',
      'PORTFOLIO_CHART',
      'PORTFOLIO_BENCH',
      'KURS_BENCH',
      'ONLINE'
    ]) {
      expect(rangedTileTypes, contains(type));
      expect(cellsFit(type, '4x2'), isFalse, reason: type);
    }
    for (final type in tileTypeLabels.keys) {
      expect(tileMinCells, contains(type));
      expect(cellsFit(type, tileRecommendedCells[type]!), isTrue, reason: type);
    }
  });
  test('Modul- und Benchmarkwahl bleiben beim Speichern erhalten', () {
    final data = {'id': 'w', 'type': 'FIRMA', 'benchmark': '-', 'module': 'm', 'indicators': 'a,b', 'scenarioId': 's'};
    final saved = TileConfig.fromJson(data).toJson();
    for (final entry in data.entries) {
      expect(saved[entry.key], entry.value, reason: entry.key);
    }
  });
}
