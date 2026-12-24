// Datenhaltung (lokal, JSON-Dateien im App-Datenordner) und Aktualisierungslogik.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'analysis.dart';
import 'csv_io.dart';
import 'engine.dart';
import 'company.dart';
import 'fundamentals.dart';
import 'key_store.dart';
import 'market_data.dart';
import 'models.dart';
import 'news.dart';
import 'providers.dart';
import 'reports.dart' show PortfolioWorth, TradeMark, portfolioWorth, tradeMarks, avgCostLedger;
import 'security.dart';
import 'simulation.dart';
import 'snapshot.dart';
import 'wiki_content.dart';
import 'startup_log.dart';

String appVersion = 'unbekannt';
String appBuild = '–';

Future<void> loadAppVersion() async {
  if (Platform.isAndroid) {
    try {
      final info = await const MethodChannel('de.tvlight.tvlight/version')
          .invokeMapMethod<String, String>('installed');
      if (info?['name'] != null && info?['build'] != null) {
        appVersion = info!['name']!;
        appBuild = info['build']!;
        return;
      }
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
    return;
  }
  final manifest = await rootBundle.loadString('pubspec.yaml');
  final match = RegExp(r'^version:\s*([^+\s]+)\+(\d+)', multiLine: true).firstMatch(manifest);
  if (match != null) {
    appVersion = match[1]!;
    appBuild = match[2]!;
  }
}
const dataFileName = 'hometicker-data.json';
const backupFormat = 'hometicker-sicherung-2';
// Sicherungen aus der Zeit vor der Umbenennung (tvlight) werden weiter gelesen.
const backupFormatsAccepted = {'hometicker-sicherung-2', 'tvlight-sicherung-1', 'tvlight-sicherung-2'};

/// Gemeinsamer Datenbestand der App.
final AppStore appStore = AppStore();

class AppStore extends ChangeNotifier {
  final Map<String, Instrument> instruments = {};
  final List<Txn> transactions = [];
  final List<ManualPrice> manualPrices = [];
  final List<DealerQuote> dealerQuotes = [];
  final List<TileConfig> tiles = [];
  // Eigenständige Android-Konfigurationen: nie automatisch auf Dashboards verteilen.
  final List<TileConfig> androidTiles = [];
  final List<Dashboard> dashboards = [];
  final List<CompareGroup> compareGroups = [];
  final List<WikiArticle> wikiArticles = []; // ab 0.7.0: eigene Wiki-Artikel
  final Map<String, String> wikiNotes = {}; // ab 0.7.0: Notizen je Artikel-ID
  final Map<String, CompanyManual> companyManual = {}; // ab 0.10.0: eigene Angaben je Firma (Instrument-ID)
  final List<ChartMark> chartMarks = []; // ab 0.10.0: eigene Chartmarken
  final List<SimScenario> simScenarios = []; // ab 0.12.0: Szenarien Nachkauf/Verkauf je Firma (U178)
  final Map<String, ChartPrefs> chartPrefs = {}; // ab 0.12.0: Zukunftsbereich und feste Skala je Firma
  final Map<String, double> simBreakEven = {}; // ab 0.12.0: Gewinnschwelle der letzten Simulation (nur Sitzung)
  Settings settings = Settings();
  List<HistoryPoint> history = [];
  DateTime? historyComputedAt;

  /// Kursreihen in EUR je Position (Schlüssel: Instrument-ID) und Metallpreise in EUR/g.
  final Map<String, List<PricePoint>> series = {};
  final Map<String, List<PricePoint>> spot = {};
  /// Quelle des Metallkurses je Metall (ab 0.8.1), z. B. „GC=F“ oder „GC=F, ab 01.12.2026 XAUUSD=X“.
  final Map<String, String> spotSource = {};
  DateTime? pricesUpdatedAt;

  /// Zuletzt berechneter Widget-Schnappschuss (für Übersicht, Mini-Fenster und Widgets).
  Map<String, dynamic>? snapshot;

  /// Jede Reihe enthält ausschließlich EUR-Kurse des zugehörigen Symbols.
  final Map<String, List<PricePoint>> _benchmarks = {};

  String benchmarkSymbolFor([TileConfig? tile]) {
    final choice = tile?.benchmark.trim() ?? '';
    final symbol = (choice.isEmpty ? settings.benchmark.trim() : choice).toUpperCase();
    return symbol == '-' ? '' : symbol;
  }

  List<PricePoint> benchmarkFor([TileConfig? tile]) {
    final symbol = benchmarkSymbolFor(tile);
    return symbol.isEmpty ? const [] : _benchmarks[symbol] ?? const [];
  }

  // Bestehende Analyse- und Vergleichsansichten verwenden die globale Auswahl.
  String get benchmarkSymbol => benchmarkSymbolFor();

  /// Hypothetischer Kurswert der noch gehaltenen Kaufbeträge, nicht zeitgewichtete Rendite.
  ({double value, DateTime date})? benchmarkInvestment(PortfolioWorth w, [TileConfig? tile]) {
    final prices = benchmarkFor(tile);
    if (w.invested <= 0 || prices.isEmpty) return null;
    final daily = {for (final p in prices) if (p.value.isFinite && p.value > 0) day(p.date): p.value};
    // Nur bereits bekannte Kurse verwenden. Maximal eine Woche überbrücken.
    DateTime? quoteDay(DateTime date) {
      for (var n = 0; n <= 7; n++) {
        final d = day(date).subtract(Duration(days: n));
        if (daily.containsKey(d)) return d;
      }
      return null;
    }
    final end = quoteDay(w.date);
    if (end == null) return null;
    final (hold, _) = avgCostLedger({for (final p in w.held) p.inst.id: p.inst}, sortedTxns, w.date,
        benchmarkPrice: (date) => daily[quoteDay(date)]);
    var units = 0.0;
    for (final p in w.held) {
      final count = hold[p.inst.id]?.benchmarkUnits;
      if (count == null) return null;
      units += count;
    }
    final value = units * daily[end]!;
    return value.isFinite ? (value: value, date: end) : null;
  }
  set benchmarkSymbol(String value) => settings.benchmark = value;
  List<PricePoint> get benchmark => benchmarkFor();
  set benchmark(List<PricePoint> value) => _benchmarks[benchmarkSymbol] = value;

  Set<String> get _selectedBenchmarks => {
    benchmarkSymbol,
    ...tiles.map(benchmarkSymbolFor),
    ...androidTiles.map(benchmarkSymbolFor),
  }..remove('');

  /// Nachrichten (ab 0.3.0): lokaler Speicher der Schlagzeilen, gelesene IDs, API-Schlüssel.
  List<NewsItem> news = [];
  final Set<String> newsRead = {};
  DateTime? newsUpdatedAt;
  bool newsBusy = false;
  String? newsError;

  /// API-Schlüssel (ab 0.11.0 aus dem Schlüsselspeicher, vorher secrets.json); nie in Sicherungen.
  Map<String, String> get apiKeys => keys.values;

  /// Tageskerzen in EUR je Position, nur im Speicher (Abruf bei Bedarf in der Analyse).
  final Map<String, List<Candle>> candles = {};

  bool busy = false;
  String? lastError;
  // ab 0.9.0 (Z7): Stand je Datenquelle für die Diagnose-Seite (nur im Speicher, nicht gesichert)
  final Map<String, SourceStatus> sources = {};
  void _src(String key, String label, String source, {DateTime? lastData, String? error}) {
    sources[key] = SourceStatus(label, source, DateTime.now(), lastData, error);
  }
  Directory? _dir;
  final PriceProvider provider;
  final NewsProvider newsProvider;
  final _rnd = Random();

  AppStore({PriceProvider? provider, NewsProvider? newsProvider, SecretBackend? secrets})
      : provider = provider ?? PriceProvider(),
        newsProvider = newsProvider ?? NewsProvider(),
        keys = KeyStore(secrets ?? SecureBackend());

  // ------------------------------------------------------------ Datenquellen (ab 0.11.0)

  /// Schlüssel im Schlüsselspeicher des Geräts (nie in der Sicherung).
  final KeyStore keys;

  /// Abrufgrenzen je Anbieter (provider-state.json, nicht in der Sicherung).
  final RateGate gate = RateGate();
  late final MarketData market = MarketData(provider.rawGet, gate);

  /// Quelle und Abrufzeit je Kursreihe (Instrument-ID, „benchmark:SYMBOL“).
  final Map<String, SeriesInfo> seriesInfo = {};

  bool get yahooActive => settings.isOn(providerYahoo);

  String keyOf(String providerId) => keys.get(keyNameOf(providerId));

  void _loadProviderState(Directory d) {
    final f = _file(d, 'provider-state.json');
    if (!f.existsSync()) return;
    try {
      (jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)
          .forEach((k, v) => gate.states[k] = ProviderState.fromJson(v as Map<String, dynamic>));
    } catch (_) {}
  }

  Future<void> saveProviderState() async {
    final d = await dataDir();
    _file(d, 'provider-state.json').writeAsStringSync(jsonEncode(gate.states.map((k, v) => MapEntry(k, v.toJson()))));
  }

  /// Yahoo-Abruf über die bisherige Funktion, mit Mindestabstand und Pause nach HTTP 429.
  Future<T> _yahoo<T>(Future<T> Function() f) async {
    final m = providerById(providerYahoo)!;
    await gate.before(m);
    try {
      final r = await f();
      gate.after(m, limited: false);
      return r;
    } catch (e) {
      if ('$e'.contains('HTTP 429')) {
        gate.after(m, limited: true);
        throw RateLimited(m.id, gate.stateOf(m.id).blockedUntil!, 'Abrufgrenze erreicht');
      }
      gate.after(m, limited: false, error: '$e');
      rethrow;
    }
  }

  void _needSource(String providerId, String what) {
    final m = providerById(providerId);
    if (m == null || providerId == sourceOff) throw SourceProblem('Keine Quelle für $what gewählt (Einstellungen › Datenquellen).');
    if (!settings.isOn(providerId)) {
      throw SourceProblem('${m.name} ist nicht eingerichtet – Einstellungen › Datenquellen ($what).');
    }
  }

  /// Kursreihe (Schlusskurse in Handelswährung) aus der gewählten Quelle. [overrides] = Symbol je Anbieter.
  Future<(RawSeries, SeriesInfo, List<Candle>?)> fetchQuoteSeries(String symbol,
      {Map<String, String> overrides = const {}, String fallbackCurrency = 'USD'}) async {
    final src = settings.srcQuotes;
    _needSource(src, 'Kurse');
    if (src == providerYahoo) {
      final raw = await _yahoo(() => provider.yahooLong(symbol));
      return (raw, SeriesInfo(src, symbol, raw.currency, DateTime.now()), null);
    }
    final sym = providerSymbolFor(src, symbol, overrides: overrides);
    if (sym == null) {
      throw SourceProblem('Für „$symbol“ gibt es bei ${providerById(src)!.name} keine automatische Zuordnung – '
          'bitte in der Position unter „Symbol je Anbieter“ eintragen.');
    }
    final ps = await market.history(src, sym, keyOf(src), fallbackCurrency: fallbackCurrency);
    final raw = ps.closes;
    if (raw.points.isEmpty) throw SourceProblem('${providerById(src)!.name}: keine Kurse für $sym');
    return (raw, SeriesInfo(src, sym, raw.currency, DateTime.now(), ps.note), ps.candlesNormalized);
  }

  /// Wertsuche in der gewählten Quelle.
  Future<List<SymbolHit>> searchSymbols(String q) async {
    final src = settings.srcSearch;
    _needSource(src, 'Suche');
    if (src == providerYahoo) return _yahoo(() => provider.yahooSearch(q));
    return market.search(src, q, keyOf(src));
  }

  /// Position zu einem Suchtreffer; bei anderen Anbietern wird deren Symbol je Wert gemerkt.
  Instrument instrumentForHit(SymbolHit hit) {
    final i = instrumentForSymbol(hit.symbol, hit.name);
    if (hit.provider != providerYahoo && hit.providerSymbol.isNotEmpty) {
      final auto = providerSymbolFor(hit.provider, hit.symbol);
      if (auto != hit.providerSymbol) i.providerSymbols[hit.provider] = hit.providerSymbol;
      if (i.currency.isEmpty && hit.currency.isNotEmpty) i.currency = hit.currency;
    }
    return i;
  }

  /// Schlüssel speichern; liefert true, wenn er dauerhaft im Schlüsselspeicher liegt.
  Future<bool> saveProviderKey(String providerId, String value) => saveApiKey(keyNameOf(providerId), value);

  /// „Verbindung testen“.
  Future<String> testProvider(String providerId) async {
    try {
      if (providerId == providerYahoo) {
        final r = await _yahoo(() => provider.yahoo('MSFT', range: '5d'));
        return 'Verbindung in Ordnung · ${r.points.length} Kurse für MSFT';
      }
      if (providerId == providerFrankfurter) {
        final r = await provider.ecb('USD', from: DateTime.now().subtract(const Duration(days: 10)));
        return 'Verbindung in Ordnung · ${r.length} Tageskurse EUR/USD';
      }
      return await market.test(providerId, keyOf(providerId));
    } finally {
      await saveProviderState();
      notifyListeners();
    }
  }

  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 20).toRadixString(36)}';

  Future<Directory> dataDir() async {
    if (_dir != null) return _dir!;
    Directory d;
    try {
      d = await getApplicationSupportDirectory();
    } catch (e) {
      // Rückfall (ab 0.3.2): Android-Datenordner der App direkt – derselbe Ordner, den
      // getApplicationSupportDirectory liefert (Context.getFilesDir). Vorhandene Daten bleiben erreichbar.
      if (!Platform.isAndroid) rethrow;
      startupLog.error('path_provider: $e – Rückfall auf /data/user/0/de.tvlight.tvlight/files');
      d = Directory('/data/user/0/de.tvlight.tvlight/files');
    }
    if (!d.existsSync()) d.createSync(recursive: true);
    // ab 0.7.1: Datenordner (Portfolio, Buchungen, API-Schlüssel) nur für den eigenen Benutzer.
    restrictToOwner(d.path, directory: true);
    _dir = d;
    return d;
  }

  File _file(Directory d, String name) => File('${d.path}${Platform.pathSeparator}$name');

  // ------------------------------------------------------------ Laden/Speichern

  Future<void> load() async {
    final d = await dataDir();
    final f = _file(d, dataFileName);
    // Umbenennung (0.4.2): Datei aus der Zeit als „tvlight“ übernehmen.
    final legacy = _file(d, 'tvlight-data.json');
    if (!f.existsSync() && legacy.existsSync()) {
      legacy.copySync(f.path);
      legacy.renameSync('${legacy.path}.vor-hometicker');
    }
    if (f.existsSync()) {
      try {
        applyBackup(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>, notify: false);
      } catch (e) {
        lastError = 'Daten konnten nicht gelesen werden: $e';
        f.copySync('${f.path}.defekt-${DateTime.now().millisecondsSinceEpoch}');
      }
    }
    if (tiles.isEmpty) {
      tiles.addAll([
        TileConfig(id: newId(), type: 'PORTFOLIO', title: 'Mein Portfolio', range: 'MAX'),
        TileConfig(id: newId(), type: 'PORTFOLIO_CHART', title: 'Portfolioentwicklung', range: '5J', size: 'L'),
        TileConfig(id: newId(), type: 'FAVORITEN', title: 'Favoriten'),
        TileConfig(id: newId(), type: 'POSITIONEN', title: 'Positionen', size: 'L'),
      ]);
    }
    ensureDashboards();
    final c = _file(d, 'price-cache.json');
    if (c.existsSync()) {
      try {
        final j = jsonDecode(c.readAsStringSync()) as Map<String, dynamic>;
        _readSeries(j['series'], series);
        _readSeries(j['spot'], spot);
        final u = j['updatedAt'] as String?;
        pricesUpdatedAt = u == null ? null : DateTime.tryParse(u);
        _benchmarks.clear();
        _readSeries(j['benchmarks'], _benchmarks);
        ((j['sources'] as Map<String, dynamic>?) ?? {}).forEach((k, v) {
          final si = SeriesInfo.fromJson(v);
          if (si != null) seriesInfo[k] = si;
        });
        // Alt-Cache nie der inzwischen geänderten Auswahl zuschreiben.
        final legacySymbol = (j['benchmarkSymbol'] as String? ?? '').trim().toUpperCase();
        if (legacySymbol.isNotEmpty && j['benchmark'] is List) {
          _readSeries({legacySymbol: j['benchmark']}, _benchmarks);
          final info = seriesInfo.remove('benchmark');
          if (info != null) seriesInfo['benchmark:$legacySymbol'] = info;
        }
      } catch (_) {}
    }
    _loadNews(d);
    _loadCompanyCache(d);
    // ab 0.11.0: Schlüssel aus dem Schlüsselspeicher; bisherige secrets.json einmal übernehmen (U167)
    _loadProviderState(d);
    try {
      await keys.init(['finnhub', 'alphavantage', 'eodhd', 'twelvedata', 'yahoo']);
      await keys.migrateFile(_file(d, 'secrets.json'));
    } catch (e) {
      startupLog.step('Schlüsselspeicher: ${redactSecrets('$e')}');
    }
    provider.yahooKey = keys.get('yahoo');
    snapshot = _buildSnapshotSafe();
    notifyListeners();
  }

  void _readSeries(dynamic j, Map<String, List<PricePoint>> into) {
    if (j is! Map<String, dynamic>) return;
    j.forEach((k, v) {
      into[k] = (v as List<dynamic>).map((e) => PricePoint.fromJson(e as List<dynamic>)).toList();
    });
  }

  Map<String, dynamic> toBackup() => {
        'format': backupFormat,
        'appVersion': appVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'settings': settings.toJson(),
        'instruments': instruments.values.map((i) => i.toJson()).toList(),
        'transactions': transactions.map((t) => t.toJson()).toList(),
        'manualPrices': manualPrices.map((p) => p.toJson()).toList(),
        'dealerQuotes': dealerQuotes.map((q) => q.toJson()).toList(),
        'tiles': tiles.map((t) => t.toJson()).toList(),
        'androidTiles': androidTiles.map((t) => t.toJson()).toList(),
        'dashboards': dashboards.map((d) => d.toJson()).toList(),
        'compareGroups': compareGroups.map((g) => g.toJson()).toList(),
        'wikiArticles': wikiArticles.map((a) => a.toJson()).toList(),
        'wikiNotes': wikiNotes,
        'companyManual': [for (final m in companyManual.values) if (!m.isEmpty) m.toJson()],
        'chartMarks': chartMarks.map((m) => m.toJson()).toList(),
        'simScenarios': simScenarios.map((x) => x.toJson()).toList(),
        'chartPrefs': chartPrefs.map((k, v) => MapEntry(k, v.toJson())),
        'history': history.map((h) => h.toJson()).toList(),
        'historyComputedAt': historyComputedAt?.toIso8601String(),
      };

  void applyBackup(Map<String, dynamic> j, {bool notify = true}) {
    instruments.clear();
    transactions.clear();
    manualPrices.clear();
    dealerQuotes.clear();
    tiles.clear();
    androidTiles.clear();
    dashboards.clear();
    compareGroups.clear();
    wikiArticles.clear();
    wikiNotes.clear();
    companyManual.clear();
    chartMarks.clear();
    simScenarios.clear();
    chartPrefs.clear();
    simBreakEven.clear();
    settings = Settings.fromJson((j['settings'] as Map<String, dynamic>?) ?? {});
    for (final e in (j['instruments'] as List<dynamic>? ?? [])) {
      final i = Instrument.fromJson(e as Map<String, dynamic>);
      instruments[i.id] = i;
    }
    transactions.addAll((j['transactions'] as List<dynamic>? ?? [])
        .map((e) => Txn.fromJson(e as Map<String, dynamic>)));
    manualPrices.addAll((j['manualPrices'] as List<dynamic>? ?? [])
        .map((e) => ManualPrice.fromJson(e as Map<String, dynamic>)));
    dealerQuotes.addAll((j['dealerQuotes'] as List<dynamic>? ?? [])
        .map((e) => DealerQuote.fromJson(e as Map<String, dynamic>)));
    tiles.addAll((j['tiles'] as List<dynamic>? ?? []).map((e) => TileConfig.fromJson(e as Map<String, dynamic>)));
    androidTiles.addAll((j['androidTiles'] as List<dynamic>? ?? []).map((e) => TileConfig.fromJson(e as Map<String, dynamic>)));
    dashboards.addAll((j['dashboards'] as List<dynamic>? ?? [])
        .map((e) => Dashboard.fromJson(e as Map<String, dynamic>)));
    compareGroups.addAll((j['compareGroups'] as List<dynamic>? ?? [])
        .map((e) => CompareGroup.fromJson(e as Map<String, dynamic>)));
    wikiArticles.addAll((j['wikiArticles'] as List<dynamic>? ?? [])
        .map((e) => WikiArticle.fromJson(e as Map<String, dynamic>)));
    wikiNotes.addAll(((j['wikiNotes'] as Map<String, dynamic>?) ?? {}).map((k, v) => MapEntry(k, v as String)));
    for (final e in (j['companyManual'] as List<dynamic>? ?? [])) {
      final m = CompanyManual.fromJson(e as Map<String, dynamic>);
      companyManual[m.instrumentId] = m;
    }
    chartMarks.addAll((j['chartMarks'] as List<dynamic>? ?? []).map((e) => ChartMark.fromJson(e as Map<String, dynamic>)));
    simScenarios.addAll((j['simScenarios'] as List<dynamic>? ?? []).map((e) => SimScenario.fromJson(e as Map<String, dynamic>)));
    for (final e in ((j['chartPrefs'] as Map<String, dynamic>?) ?? {}).entries) {
      chartPrefs[e.key] = ChartPrefs.fromJson(e.value as Map<String, dynamic>);
    }
    ensureDashboards();
    history = (j['history'] as List<dynamic>? ?? [])
        .map((e) => HistoryPoint.fromJson(e as Map<String, dynamic>))
        .toList();
    final hc = j['historyComputedAt'] as String?;
    historyComputedAt = hc == null ? null : DateTime.tryParse(hc);
    if (notify) notifyListeners();
  }

  Future<void> save() async {
    final d = await dataDir();
    final f = _file(d, dataFileName);
    final tmp = _file(d, '$dataFileName.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(toBackup()));
    tmp.renameSync(f.path);
  }

  Future<void> _saveCache() async {
    final d = await dataDir();
    final j = {
      'updatedAt': pricesUpdatedAt?.toIso8601String(),
      'series': series.map((k, v) => MapEntry(k, v.map((p) => p.toJson()).toList())),
      'spot': spot.map((k, v) => MapEntry(k, v.map((p) => p.toJson()).toList())),
      'benchmarks': _benchmarks.map((k, v) => MapEntry(k, v.map((p) => p.toJson()).toList())),
      'sources': seriesInfo.map((k, v) => MapEntry(k, v.toJson())),
    };
    _file(d, 'price-cache.json').writeAsStringSync(jsonEncode(j));
  }

  // ------------------------------------------------------------ Nachrichten

  void _loadNews(Directory d) {
    final f = _file(d, 'news-cache.json');
    if (!f.existsSync()) return;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      news = ((j['items'] as List<dynamic>?) ?? [])
          .map((e) => NewsItem.fromJson(e as Map<String, dynamic>))
          .toList();
      newsRead
        ..clear()
        ..addAll(((j['read'] as List<dynamic>?) ?? []).cast<String>());
      final u = j['updatedAt'] as String?;
      newsUpdatedAt = u == null ? null : DateTime.tryParse(u);
    } catch (_) {}
  }

  Future<void> _saveNews() async {
    final d = await dataDir();
    final ids = news.map((n) => n.id).toSet();
    newsRead.removeWhere((id) => !ids.contains(id));
    _file(d, 'news-cache.json').writeAsStringSync(jsonEncode({
      'updatedAt': newsUpdatedAt?.toIso8601String(),
      'items': news.map((n) => n.toJson()).toList(),
      'read': newsRead.toList(),
    }));
  }

  /// Ab 0.11.0 nur noch im Schlüsselspeicher; ohne Schlüsselbund nur für diese Sitzung (B126).
  Future<bool> saveApiKey(String name, String value) async {
    final ok = await keys.set(name, value);
    if (name == 'yahoo') provider.yahooKey = keys.get('yahoo');
    notifyListeners();
    return ok;
  }

  /// Positionen, zu denen Nachrichten geholt werden (Einstellung "Umfang").
  List<Instrument> newsInstruments() {
    final held = instruments.values.where((i) => quantityOf(i.id).abs() > 1e-12);
    final favs = instruments.values.where((i) => i.favorite);
    final set = <String, Instrument>{};
    if (settings.newsScope != 'FAVORITEN') {
      for (final i in held) {
        set[i.id] = i;
      }
    }
    if (settings.newsScope != 'PORTFOLIO') {
      for (final i in favs) {
        set[i.id] = i;
      }
    }
    return set.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Holt Nachrichten aller eingeschalteten Quellen; ohne force höchstens alle 15 Minuten.
  /// [only]: nur diese Positionen (z. B. aus der Positionsseite, auch außerhalb des Umfangs).
  Future<void> refreshNews({bool force = false, List<Instrument>? only}) async {
    if (newsBusy) return;
    if (!force && only == null && newsUpdatedAt != null && DateTime.now().difference(newsUpdatedAt!).inMinutes < 15) {
      return;
    }
    newsBusy = true;
    newsError = null;
    notifyListeners();
    try {
      await _fetchNews(only);
      _src('news', 'Nachrichten', settings.newsSources.join(', '), lastData: DateTime.now().toUtc(), error: newsError);
    } catch (e) {
      newsError = 'Nachrichten: $e';
      _src('news', 'Nachrichten', settings.newsSources.join(', '), error: redactSecrets('$e'));
    } finally {
      newsBusy = false;
      notifyListeners();
    }
  }

  Future<void> _fetchNews(List<Instrument>? only) async {
    final errors = <String>[];
    final incoming = <NewsItem>[];
    final src = settings.newsSources.toSet();
    var avCalls = 0;
    for (final i in only ?? newsInstruments()) {
      final q = NewsQuery(i.id, newsSymbolOf(i), newsTermOf(i));
      Future<void> run(String name, Future<List<NewsItem>> Function() f) async {
        try {
          incoming.addAll(await f());
        } catch (e) {
          errors.add('${i.name} ($name): $e');
        }
      }

      // ab 0.11.0 (U166): Yahoo-Schlagzeilen nur, wenn Yahoo persönlich eingerichtet ist
      if (src.contains('YAHOO') && yahooActive) await run('Yahoo', () => newsProvider.yahoo(q));
      if (src.contains('EQS') && i.valuation != 'METALL') await run('EQS', () => newsProvider.eqs(q));
      if (src.contains('GOOGLE')) await run('Google News', () => newsProvider.google(q));
      final fk = apiKeys['finnhub'] ?? '';
      if (src.contains('FINNHUB') && fk.isNotEmpty) {
        await run('Finnhub', () => newsProvider.finnhub(q, fk, days: settings.newsDays));
      }
      final ak = apiKeys['alphavantage'] ?? '';
      if (src.contains('ALPHAVANTAGE') && ak.isNotEmpty && avCalls < 20 && q.symbol.isNotEmpty) {
        avCalls++;
        await run('Alpha Vantage', () => newsProvider.alphaVantage(q, ak));
      }
    }
    news = mergeNews(news, incoming, keepDays: settings.newsDays);
    newsUpdatedAt = DateTime.now();
    if (errors.isNotEmpty) newsError = errors.take(12).join('\n');
    await _saveNews();
    snapshot = _buildSnapshotSafe();
    await publishSnapshots(rebuild: false);
  }

  int get unreadNews => news.where((n) => !newsRead.contains(n.id)).length;

  Future<void> markNewsRead(Iterable<String> ids) async {
    newsRead.addAll(ids);
    await _saveNews();
    notifyListeners();
  }

  // ------------------------------------------------------------ Analysen

  /// Lädt Tageskerzen (2 Jahre) einer Börsenposition und rechnet sie in EUR um.
  Future<List<Candle>> loadCandles(Instrument inst) async {
    final cached = candles[inst.id];
    if (cached != null) return cached;
    final sym = inst.symbol.trim();
    if (inst.valuation != 'KURS' || sym.isEmpty) return const [];
    if (settings.srcQuotes != providerYahoo) {
      // ab 0.11.0: Kerzen aus der gewählten Quelle (beim Kursabruf schon mitgeladen, sonst jetzt)
      final (raw, si, cs) = await fetchQuoteSeries(sym,
          overrides: inst.providerSymbols, fallbackCurrency: inst.currency.isEmpty ? 'USD' : inst.currency);
      seriesInfo[inst.id] = si;
      final list = cs ?? const <Candle>[];
      final eur = raw.currency == 'EUR'
          ? list
          : PriceProvider.candlesToEur(list, await provider.ecb(raw.currency, from: list.isEmpty ? null : list.first.date));
      candles[inst.id] = eur;
      return eur;
    }
    _needSource(providerYahoo, 'Kurse');
    final (cur, raw) = await _yahoo(() => provider.yahooOhlc(sym));
    final eur = cur == 'EUR' ? raw : PriceProvider.candlesToEur(raw, await provider.ecb(cur, from: raw.isEmpty ? null : raw.first.date));
    candles[inst.id] = eur;
    return eur;
  }

  /// Tägliche Reihe für Indikatoren: Börsenkurs, bei Metallprodukten der reine Metallwert
  /// (Spot €/g × Feingewicht, ohne Händleraufschlag), sonst die bewerteten Stichtage.
  /// Käufe und Verkäufe einer Position für die Charts (ab 0.7.3, vorher nur Käufe).
  List<TradeMark> tradesOf(Instrument inst) => tradeMarks(inst, sortedTxns);

  /// Kurs je Einheit der Position zum Buchungspreis: Edelmetall mit eigenem Gewicht je Kauf wird auf das
  /// Feingewicht der Position umgerechnet, damit der Punkt zur Kurslinie passt.
  double tradeUnitPrice(Instrument inst, TradeMark m) =>
      inst.valuation == 'METALL' && m.grams > 0 && inst.fineGrams > 0 ? m.price / m.grams * inst.fineGrams : m.price;

  List<PricePoint> analysisSeries(Instrument inst) {
    if (inst.valuation == 'KURS' && (series[inst.id]?.isNotEmpty ?? false)) return series[inst.id]!;
    if (inst.valuation == 'METALL' && inst.fineGrams > 0 && (spot[inst.metal]?.isNotEmpty ?? false)) {
      return [for (final p in spot[inst.metal]!) PricePoint(p.date, p.value * inst.fineGrams)];
    }
    return chartSeries(inst, rangeStartFor('MAX', today()));
  }

  // ------------------------------------------------------------ Geschäftszahlen SEC (ab 0.5.1)

  final Map<String, Fundamentals> fundamentals = {};
  Map<String, (int, String)>? _secTickers;

  Map<String, String> get _secHeaders => {
        // Die SEC verlangt einen User-Agent mit Kontaktangabe, sonst HTTP 403.
        'User-Agent': 'HeimTicker/$appVersion ${settings.secContact}',
        'Accept': 'application/json',
      };

  /// US-Kürzel einer Position: gepflegt oder aus dem Yahoo-Symbol (ohne Börsenendung).
  String? secTickerOf(Instrument i) => i.secTicker.trim().isNotEmpty ? i.secTicker.trim().toUpperCase() : usTickerGuess(i.symbol);

  Future<Map<String, (int, String)>> _tickerMap() async {
    if (_secTickers != null) return _secTickers!;
    final d = await dataDir();
    final f = _file(d, 'sec-tickers.json');
    if (f.existsSync() && DateTime.now().difference(f.lastModifiedSync()).inDays < 30) {
      try {
        return _secTickers = parseTickerMap(f.readAsStringSync());
      } catch (_) {}
    }
    final body = await provider.getText(Uri.https('www.sec.gov', '/files/company_tickers.json'), _secHeaders);
    f.writeAsStringSync(body);
    return _secTickers = parseTickerMap(body);
  }

  /// Geschäftszahlen laden (Cache 7 Tage im Datenordner).
  Future<Fundamentals> loadFundamentals(String ticker, {bool force = false}) async {
    final t = ticker.trim().toUpperCase();
    if (settings.secContact.trim().isEmpty) {
      throw Exception('Bitte zuerst unter Einstellungen › Analysen eine E-Mail für SEC-Abrufe eintragen.');
    }
    final d = await dataDir();
    final cacheFile = _file(d, 'fundamentals-cache.json');
    if (fundamentals.isEmpty && cacheFile.existsSync()) {
      try {
        (jsonDecode(cacheFile.readAsStringSync()) as Map<String, dynamic>)
            .forEach((k, v) => fundamentals[k] = Fundamentals.fromJson(v as Map<String, dynamic>));
      } catch (_) {}
    }
    final cached = fundamentals[t];
    if (!force && cached != null && DateTime.now().difference(cached.fetchedAt).inDays < 7) return cached;
    final map = await _tickerMap();
    final hit = map[t] ?? map[t.replaceAll('-', '.')];
    if (hit == null) throw Exception('$t ist bei der SEC nicht bekannt (nur US-Firmen mit 10-K/20-F-Berichten).');
    final cik = hit.$1.toString().padLeft(10, '0');
    final body = await provider.getText(Uri.https('data.sec.gov', '/api/xbrl/companyfacts/CIK$cik.json'), _secHeaders);
    final f = parseCompanyFacts(body, t);
    fundamentals[t] = f;
    cacheFile.writeAsStringSync(jsonEncode({for (final e in fundamentals.entries) e.key: e.value.toJson()}));
    return f;
  }


  // ------------------------------------------------------------ Firmenbewertung (ab 0.10.0)

  /// Geladene Zahlen, Berichte und Profile je Instrument-ID (Cache company-cache.json, nicht in der Sicherung).
  final Map<String, CompanyFacts> companyFacts = {};
  final Map<String, List<Filing>> companyFilings = {};
  final Map<String, SecProfile> companyProfiles = {};
  final Map<String, WikiProfile> companyWiki = {};
  final Map<String, String> companyLei = {};
  final Map<String, String> companyErrors = {};
  final Map<String, DateTime> companyLoadedAt = {};
  final Set<String> companyBusy = {};

  /// Kurs in der Berichtswährung (für KGV usw.) und 4-Stunden-Kerzen in EUR – nur im Speicher.
  final Map<String, List<PricePoint>> companyPrices = {};
  final Map<String, List<Candle>> candles4h = {};

  void _loadCompanyCache(Directory d) {
    final f = _file(d, 'company-cache.json');
    if (!f.existsSync()) return;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      ((j['facts'] as Map<String, dynamic>?) ?? {})
          .forEach((k, v) => companyFacts[k] = CompanyFacts.fromJson(v as Map<String, dynamic>));
      ((j['filings'] as Map<String, dynamic>?) ?? {}).forEach((k, v) => companyFilings[k] =
          (v as List<dynamic>).map((e) => Filing.fromJson(e as Map<String, dynamic>)).toList());
      ((j['profiles'] as Map<String, dynamic>?) ?? {})
          .forEach((k, v) => companyProfiles[k] = SecProfile.fromJson(v as Map<String, dynamic>));
      ((j['wiki'] as Map<String, dynamic>?) ?? {})
          .forEach((k, v) => companyWiki[k] = WikiProfile.fromJson(v as Map<String, dynamic>));
      ((j['lei'] as Map<String, dynamic>?) ?? {}).forEach((k, v) => companyLei[k] = '$v');
      ((j['loadedAt'] as Map<String, dynamic>?) ?? {}).forEach((k, v) {
        final t = DateTime.tryParse('$v');
        if (t != null) companyLoadedAt[k] = t;
      });
    } catch (_) {}
  }

  Future<void> _saveCompanyCache() async {
    final d = await dataDir();
    final j = {
      'facts': companyFacts.map((k, v) => MapEntry(k, v.toJson())),
      'filings': companyFilings.map((k, v) => MapEntry(k, v.map((f) => f.toJson()).toList())),
      'profiles': companyProfiles.map((k, v) => MapEntry(k, v.toJson())),
      'wiki': companyWiki.map((k, v) => MapEntry(k, v.toJson())),
      'lei': companyLei,
      'loadedAt': companyLoadedAt.map((k, v) => MapEntry(k, v.toIso8601String())),
    };
    _file(d, 'company-cache.json').writeAsStringSync(jsonEncode(j));
  }

  /// Nur Aktien; eingeschaltet je Wert, über eine Liste („für alle Aktien dieser Liste“) oder die Favoriten.
  bool companyEnabled(Instrument i) =>
      i.kind == 'AKTIE' &&
      (i.companyAnalysis ||
          (settings.companyFavorites && i.favorite) ||
          compareGroups.any((g) => g.companyAll && g.instrumentIds.contains(i.id)));

  /// Eingeschaltet über eine Liste oder die Favoriten (dann ist der Schalter am Wert nicht nötig).
  bool companyViaList(Instrument i) =>
      (settings.companyFavorites && i.favorite) ||
      compareGroups.any((g) => g.companyAll && g.instrumentIds.contains(i.id));

  List<Instrument> get companyInstruments =>
      instruments.values.where(companyEnabled).toList()..sort((a, b) => a.name.compareTo(b.name));

  String companySource(Instrument i) => companySourceFor(isin: i.isin, usTicker: secTickerOf(i));

  CompanyManual companyManualFor(String instrumentId) =>
      companyManual.putIfAbsent(instrumentId, () => CompanyManual(instrumentId: instrumentId));

  /// Geladene Zahlen mit eigenen Werten (eigene haben Vorrang).
  CompanyFacts? companyDataOf(Instrument i) {
    final base = companyFacts[i.id];
    final man = companyManual[i.id]?.facts ?? const <ManualFact>[];
    if (base == null && man.isEmpty) return null;
    return mergeManual(base, man, name: i.name, currency: i.currency.isEmpty ? 'EUR' : i.currency);
  }

  Map<String, String> get _webHeaders => {
        'User-Agent': 'HeimTicker/$appVersion (Open-Source-Portfolio-App${settings.secContact.trim().isEmpty ? '' : '; ${settings.secContact.trim()}'})',
        'Accept': 'application/json',
      };

  /// Zahlen, Berichtsliste und Profil laden (nur auf Knopfdruck, B114).
  Future<void> loadCompany(Instrument i) async {
    if (companyBusy.contains(i.id)) return;
    companyBusy.add(i.id);
    companyErrors.remove(i.id);
    notifyListeners();
    final errors = <String>[];
    try {
      final src = companySource(i);
      if (src == 'SEC') {
        await _loadCompanySec(i, errors);
      } else if (src == 'ESEF') {
        await _loadCompanyEsef(i, errors);
      } else {
        errors.add('Keine offene Quelle für diese Firma – eigene Werte und Berichte unter „Kennzahlen“ und „Berichte“ eintragen.');
      }
      try {
        await _loadCompanyWiki(i);
      } catch (e) {
        errors.add('Profil (Wikipedia): ${redactSecrets('$e')}');
      }
      companyLoadedAt[i.id] = DateTime.now();
      await _saveCompanyCache();
    } catch (e) {
      errors.add(redactSecrets('$e'));
    } finally {
      companyBusy.remove(i.id);
      if (errors.isNotEmpty) companyErrors[i.id] = errors.join('\n');
      _src('company:${i.id}', 'Firmenbewertung ${i.name}', companySource(i),
          lastData: companyFacts[i.id]?.lastEnd, error: errors.isEmpty ? null : errors.first);
      notifyListeners();
    }
  }

  Future<void> _loadCompanySec(Instrument i, List<String> errors) async {
    if (settings.secContact.trim().isEmpty) {
      throw Exception('Bitte zuerst unter Einstellungen › Analysen eine E-Mail für SEC-Abrufe eintragen (Pflicht der SEC).');
    }
    final t = secTickerOf(i);
    if (t == null) throw Exception('Kein US-Kürzel – bitte in der Position „US-Kürzel“ eintragen.');
    final map = await _tickerMap();
    final hit = map[t] ?? map[t.replaceAll('-', '.')];
    if (hit == null) throw Exception('$t ist bei der SEC nicht bekannt (nur Firmen mit SEC-Berichten).');
    final cik = hit.$1.toString().padLeft(10, '0');
    final body = await provider.getText(Uri.https('data.sec.gov', '/api/xbrl/companyfacts/CIK$cik.json'), _secHeaders,
        max: largeDownloadBytes);
    companyFacts[i.id] = parseSecCompanyFacts(body, t, maxYears: settings.companyYears);
    try {
      final sub = await provider.getText(Uri.https('data.sec.gov', '/submissions/CIK$cik.json'), _secHeaders,
          max: largeDownloadBytes);
      final (profile, filings, files) = parseSecSubmissions(sub);
      companyProfiles[i.id] = profile;
      final years = settings.companyYears <= 0 ? 30 : settings.companyYears;
      final since = DateTime.now().subtract(Duration(days: 366 * years));
      // Ältere Berichte stehen in Zusatzdateien (höchstens drei laden).
      var older = [...filings];
      for (final name in files.take(3)) {
        final oldestAnnual = older.where((f) => f.annual).map((f) => f.filed).fold<DateTime?>(
            null, (a, b) => a == null || b.isBefore(a) ? b : a);
        if (oldestAnnual != null && oldestAnnual.isBefore(since)) break;
        try {
          final more = await provider.getText(Uri.https('data.sec.gov', '/submissions/$name'), _secHeaders,
              max: largeDownloadBytes);
          older.addAll(parseSecFilingBlock(jsonDecode(more) as Map<String, dynamic>, hit.$1));
        } catch (_) {
          break;
        }
      }
      older = older.where((f) => !f.filed.isBefore(since)).toList()..sort((a, b) => b.filed.compareTo(a.filed));
      companyFilings[i.id] = older;
    } catch (e) {
      errors.add('Berichtsliste (SEC): ${redactSecrets('$e')}');
    }
  }

  Future<void> _loadCompanyEsef(Instrument i, List<String> errors) async {
    var lei = companyManual[i.id]?.lei.trim() ?? '';
    if (lei.isEmpty) lei = companyLei[i.id] ?? '';
    if (lei.isEmpty) {
      final isin = i.isin.trim().toUpperCase();
      if (isin.isEmpty) throw Exception('Keine ISIN – bitte in der Position eintragen oder die LEI unter „Berichte“ angeben.');
      final g = await provider.getText(
          Uri.https('api.gleif.org', '/api/v1/lei-records', {'filter[isin]': isin}), _webHeaders);
      final hit = parseGleif(g);
      if (hit == null) throw Exception('Zur ISIN $isin ist bei GLEIF keine LEI hinterlegt.');
      lei = hit.$1;
      companyLei[i.id] = lei;
    }
    final list = await provider.getText(
        Uri.https('filings.xbrl.org', '/api/filings', {'filter[entity.identifier]': lei, 'page[size]': '100'}),
        _webHeaders);
    final all = parseEsefFilings(list);
    final unique = uniqueEsef(all);
    if (unique.isEmpty) {
      throw Exception('filings.xbrl.org führt keine ESEF-Berichte zu dieser Firma (LEI $lei). Eigene Werte sind möglich.');
    }
    companyFilings[i.id] = [
      for (final f in unique)
        Filing('ESEF', f.periodEnd!, f.periodEnd, f.viewerUrl.isNotEmpty ? f.viewerUrl : f.packageUrl,
            'Jahresfinanzbericht (ESEF${f.country.isEmpty ? '' : ', ${f.country}'})'),
    ];
    // Jeder Bericht enthält auch das Vorjahr – für N Jahre reichen etwa N/2 + 1 Berichte.
    final years = settings.companyYears <= 0 ? 30 : settings.companyYears;
    final raw = <RawFact>[];
    var currency = 'EUR';
    var n = 0;
    for (final f in unique) {
      if (n >= (years + 1) ~/ 2 + 1) break;
      try {
        final body = await provider.getText(Uri.parse(f.jsonUrl), _webHeaders, max: largeDownloadBytes);
        if (n == 0) currency = xbrlCurrency(body);
        raw.addAll(parseXbrlJson(body, filed: isoDay(f.periodEnd!)));
        n++;
      } catch (e) {
        errors.add('ESEF ${isoDay(f.periodEnd!)}: ${redactSecrets('$e')}');
      }
    }
    if (raw.isEmpty) throw Exception('Keine Zahlen aus den ESEF-Berichten lesbar.');
    companyFacts[i.id] = buildFacts('ESEF', lei, i.name, currency, raw, maxYears: settings.companyYears);
  }

  Future<void> _loadCompanyWiki(Instrument i) async {
    final man = companyManual[i.id];
    var title = man?.wikiTitle.trim() ?? '';
    final name = companyProfiles[i.id]?.name.isNotEmpty == true ? companyProfiles[i.id]!.name : i.name;
    for (final lang in ['de', 'en']) {
      var t = title;
      if (t.isEmpty) {
        final q = await provider.getText(
            Uri.https('$lang.wikipedia.org', '/w/api.php', {
              'action': 'query',
              'list': 'search',
              'srsearch': wikiQueryName(name),
              'srlimit': '1',
              'format': 'json',
            }),
            _webHeaders);
        t = parseWikiSearch(q) ?? '';
      }
      if (t.isEmpty) continue;
      final body = await provider.getText(
          Uri.https('$lang.wikipedia.org', '/api/rest_v1/page/summary/${t.replaceAll(' ', '_')}'), _webHeaders);
      final w = parseWikiSummary(body, lang);
      if (w != null) {
        companyWiki[i.id] = w;
        return;
      }
      if (title.isNotEmpty) title = ''; // gepflegter Titel nur in der ersten Sprache
    }
  }

  /// Kurs in der Berichtswährung (EUR-Reihe × EZB-Kurs), für KGV, Marktwert usw.
  Future<List<PricePoint>> companyPriceSeries(Instrument i, String currency) async {
    final key = '${i.id}|$currency';
    final cached = companyPrices[key];
    if (cached != null) return cached;
    final eur = analysisSeries(i);
    if (currency == 'EUR' || eur.isEmpty) return companyPrices[key] = eur;
    final fx = await provider.ecb(currency, from: eur.first.date);
    if (fx.isEmpty) return const [];
    return companyPrices[key] = [
      for (final p in eur)
        if ((lastOnOrBefore(fx, p.date) ?? fx.first).value case final r when r != 0) PricePoint(p.date, p.value * r)
    ];
  }

  /// 4-Stunden-Kerzen (Yahoo-Stundenkerzen der letzten 2 Jahre) in EUR.
  Future<List<Candle>> load4hCandles(Instrument inst) async {
    final cached = candles4h[inst.id];
    if (cached != null) return cached;
    final sym = inst.symbol.trim();
    if (inst.valuation != 'KURS' || sym.isEmpty) return const [];
    if (!yahooActive) throw SourceProblem('4-Stunden-Kerzen gibt es nur über Yahoo (Einstellungen › Datenquellen).');
    final (cur, raw) = await _yahoo(() => provider.yahooOhlc(sym, range: '730d', interval: '60m'));
    final agg = aggregateCandles(raw);
    final eur = cur == 'EUR'
        ? agg
        : PriceProvider.candlesToEur(agg, await provider.ecb(cur, from: agg.isEmpty ? null : agg.first.date));
    candles4h[inst.id] = eur;
    return eur;
  }

  /// Ordner für gespeicherte Berichte einer Firma (nicht in der Sicherung).
  Future<Directory> reportDir(String instrumentId) async {
    final d = await dataDir();
    final dir = Directory('${d.path}${Platform.pathSeparator}berichte${Platform.pathSeparator}${safeFileName(instrumentId)}');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// PDF speichern (aus einer Datei oder einem Link); liefert den Dateinamen im Berichte-Ordner.
  Future<String> storeReportPdf(String instrumentId, String name, List<int> bytes) async {
    if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw Exception('Die Datei ist kein PDF.');
    }
    final dir = await reportDir(instrumentId);
    var n = safeFileName(name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf');
    var f = File('${dir.path}${Platform.pathSeparator}$n');
    var k = 2;
    while (f.existsSync()) {
      n = safeFileName('${name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')}-$k.pdf');
      f = File('${dir.path}${Platform.pathSeparator}$n');
      k++;
    }
    f.writeAsBytesSync(bytes);
    return n;
  }

  Future<String?> reportPath(String instrumentId, String file) async {
    if (file.isEmpty) return null;
    final dir = await reportDir(instrumentId);
    final f = File('${dir.path}${Platform.pathSeparator}${safeFileName(file)}');
    return f.existsSync() ? f.path : null;
  }

  Future<String> downloadReportPdf(String instrumentId, String url, String name) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https') throw Exception('Nur https-Links können gespeichert werden.');
    final bytes = await provider.getBytes(uri, _webHeaders);
    return storeReportPdf(instrumentId, name, bytes);
  }

  List<ChartMark> marksOf(String instrumentId) => [for (final m in chartMarks) if (m.instrumentId == instrumentId) m];

  /// ab 0.12.0: Bestand nach Durchschnittsmethode, Szenarien und Chart-Einstellungen je Firma.
  HoldingCost holdingOf(String instrumentId) => holdingCost(instrumentId, sortedTxns);
  List<SimScenario> scenariosOf(String instrumentId) =>
      [for (final x in simScenarios) if (x.instrumentId == instrumentId) x];
  ChartPrefs prefsOf(String instrumentId) => chartPrefs.putIfAbsent(instrumentId, ChartPrefs.new);
  FeeRule get sellFeeRule => FeeRule(settings.saleFeeFixed, settings.saleFeePct);

  /// Gewinnschwelle der Simulation im Chart zeigen (null = entfernen); nur für diese Sitzung.
  void setSimBreakEven(String instrumentId, double? v) {
    if (v == null) {
      simBreakEven.remove(instrumentId);
    } else {
      simBreakEven[instrumentId] = v;
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ Vergleichsgruppen (ab 0.4.0)

  /// Oberfläche neu zeichnen ohne zu speichern (z. B. beim Ziehen des Zoom-Reglers).
  void touch() => notifyListeners();

  CompareGroup? groupById(String id) {
    for (final g in compareGroups) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Position zu einem Yahoo-Symbol: vorhandene wiederverwenden, sonst als Aktie (ohne Bestand) anlegen.
  Instrument instrumentForSymbol(String symbol, String name) {
    final sym = symbol.trim().toUpperCase();
    for (final i in instruments.values) {
      if (i.symbol.trim().toUpperCase() == sym) return i;
    }
    final i = Instrument(
      id: newId(),
      name: name.trim().isEmpty ? sym : name.trim(),
      symbol: sym,
      kind: 'AKTIE',
      valuation: 'KURS',
      currency: 'USD',
    );
    instruments[i.id] = i;
    return i;
  }

  /// Positionen, die nur in Vergleichsgruppen stehen (kein Bestand, keine Buchung, kein Favorit).
  Set<String> compareOnlyIds() {
    final inGroups = {for (final g in compareGroups) ...g.instrumentIds};
    return {
      for (final id in inGroups)
        if (instruments[id] != null &&
            !instruments[id]!.favorite &&
            !transactions.any((t) => t.instrumentId == id))
          id,
    };
  }

  void _updatePrices(Instrument inst, SeriesInfo info, List<PricePoint> eur) {
    if (eur.isEmpty) throw SourceProblem('Keine verwertbaren Kurse in EUR.');
    final compatible = info.provider == providerYahoo &&
        (seriesInfo[inst.id]?.matchesYahoo(info.symbol, info.currency) ?? false);
    series[inst.id] = compatible ? mergeDailyPrices(series[inst.id] ?? const [], eur) : eur;
    inst.currency = info.currency;
    seriesInfo[inst.id] = info;
  }

  Future<void> _refreshBenchmarks(Map<String, List<PricePoint>> fxCache,
      void Function(String, String, Object) problem, {bool onlyMissing = false, bool force = false}) async {
    final selected = _selectedBenchmarks;
    _benchmarks.removeWhere((symbol, _) => !selected.contains(symbol));
    bool obsolete(String key, Object _) =>
        key.startsWith('benchmark:') && !selected.contains(key.substring('benchmark:'.length));
    seriesInfo.removeWhere(obsolete);
    sources.removeWhere(obsolete);
    final source = providerById(settings.srcQuotes);
    for (final symbol in selected) {
      final key = 'benchmark:$symbol';
      final label = 'Vergleichsindex $symbol';
      final old = _benchmarks[symbol] ?? const <PricePoint>[];
      final info = seriesInfo[key];
      final fresh = source != null && info != null && info.provider == source.id &&
          DateTime.now().difference(info.fetchedAt) < source.minAge && !(force && source.id == providerYahoo);
      if (old.isNotEmpty && (onlyMissing || fresh)) continue;
      try {
        final (raw, si, _) = await fetchQuoteSeries(symbol, fallbackCurrency: symbol.endsWith('.DE') ? 'EUR' : '');
        if (!RegExp(r'^[A-Z]{3}$').hasMatch(raw.currency)) throw SourceProblem('Handelswährung fehlt.');
        final eur = raw.currency == 'EUR' ? raw.points : PriceProvider.toEur(raw.points,
            fxCache[raw.currency] ??= await provider.ecb(raw.currency));
        if (eur.isEmpty) throw SourceProblem('Keine verwertbaren Kurse in EUR.');
        final compatible = si.provider == providerYahoo && (info?.matchesYahoo(si.symbol, si.currency) ?? false);
        _benchmarks[symbol] = compatible ? mergeDailyPrices(old, eur) : eur;
        seriesInfo[key] = si;
        _src(key, label, '${providerById(si.provider)?.name ?? si.provider} ${si.symbol}', lastData: eur.last.date);
      } catch (e) {
        problem(key, label, e);
      }
    }
  }

  /// Lädt die Kursreihe einzelner Börsenpositionen (z. B. neu in einer Vergleichsgruppe).
  Future<String?> refreshInstruments(Iterable<Instrument> list) async {
    final errors = <String>[];
    final fxCache = <String, List<PricePoint>>{};
    for (final inst in list) {
      if (inst.valuation != 'KURS' || inst.symbol.isEmpty) continue;
      try {
        final (raw, si, _) = await fetchQuoteSeries(inst.symbol,
            overrides: inst.providerSymbols, fallbackCurrency: inst.currency.isEmpty ? 'USD' : inst.currency);
        final eur = raw.currency == 'EUR'
            ? raw.points
            : PriceProvider.toEur(raw.points, fxCache[raw.currency] ??= await provider.ecb(raw.currency));
        _updatePrices(inst, si, eur);
      } catch (e) {
        errors.add('${inst.name}: ${redactSecrets('$e')}');
      }
    }
    await _refreshBenchmarks(fxCache, (_, label, error) => errors.add('$label: ${redactSecrets('$error')}'),
        onlyMissing: true);
    await _saveCache();
    await saveProviderState();
    await commit();
    return errors.isEmpty ? null : errors.join('\n');
  }

  /// Aktueller Wert je Position (für Aufteilung und Heatmap).
  Map<String, double> currentValues() => {
        for (final i in instruments.values)
          if (quantityOf(i.id).abs() > 1e-12) i.id: resultOf(i).value,
      };

  /// Speichern, Verlauf neu rechnen und Widget-Schnappschüsse schreiben.
  Future<void> commit() async {
    recompute();
    snapshot = _buildSnapshotSafe();
    await save();
    notifyListeners();
    await publishSnapshots(rebuild: false);
  }

  Map<String, dynamic>? _buildSnapshotSafe() {
    try {
      return buildSnapshots(this);
    } catch (e) {
      debugPrint('Schnappschuss fehlgeschlagen: $e');
      return snapshot;
    }
  }

  // ------------------------------------------------------------ Bearbeiten

  void upsertInstrument(Instrument i) => instruments[i.id] = i;

  void deleteInstrument(String id) {
    instruments.remove(id);
    for (final g in compareGroups) {
      g.instrumentIds.remove(id);
    }
    transactions.removeWhere((t) => t.instrumentId == id);
    manualPrices.removeWhere((p) => p.instrumentId == id);
    series.remove(id);
    candles.remove(id);
    for (final n in news) {
      n.instrumentIds.remove(id);
    }
    news.removeWhere((n) => n.instrumentIds.isEmpty);
  }

  void upsertTxn(Txn t) {
    transactions.removeWhere((x) => x.id == t.id);
    transactions.add(t);
  }

  void upsertManualPrice(ManualPrice p) {
    manualPrices.removeWhere((x) => x.id == p.id);
    manualPrices.add(p);
  }

  void upsertDealerQuote(DealerQuote q) {
    dealerQuotes.removeWhere((x) => x.id == q.id);
    dealerQuotes.add(q);
  }

  /// Mindestens ein Dashboard; Kacheln ohne Dashboard landen im ersten (Übernahme aus 0.1.0).
  void ensureDashboards() {
    if (dashboards.isEmpty && tiles.isNotEmpty) {
      dashboards.add(Dashboard(id: newId(), name: 'Übersicht', tileIds: tiles.map((t) => t.id).toList()));
    }
    final ids = tiles.map((t) => t.id).toSet();
    for (final d in dashboards) {
      d.tileIds.removeWhere((id) => !ids.contains(id));
    }
  }

  TileConfig? tileById(String id) {
    for (final t in tiles) {
      if (t.id == id) return t;
    }
    return null;
  }

  void deleteTile(String id) {
    tiles.removeWhere((t) => t.id == id);
    for (final d in dashboards) {
      d.tileIds.remove(id);
    }
  }

  // ------------------------------------------------------------ Berechnung

  List<Txn> get sortedTxns => [...transactions]..sort((a, b) => a.date.compareTo(b.date));

  /// Funktion "Portfolioentwicklung berechnen".
  void recompute() {
    history = portfolioHistory(
      instruments: instruments,
      transactions: transactions,
      manual: manualPrices,
      series: series,
      spotSeries: spot,
      settings: settings,
      until: today(),
      quotes: dealerQuotes,
    );
    historyComputedAt = DateTime.now();
  }

  HistoryPoint valueOn(DateTime t) =>
      valueAt(day(t), instruments, sortedTxns, manualPrices, series, spot, settings, dealerQuotes);

  PriceResult priceOn(Instrument inst, DateTime t) =>
      priceAt(inst, day(t), sortedTxns, manualPrices, series[inst.id] ?? const [], spot, settings, dealerQuotes);

  PositionResult resultOf(Instrument inst, [DateTime? t]) => positionResult(inst, day(t ?? today()), sortedTxns,
      manualPrices, series[inst.id] ?? const [], spot, settings, dealerQuotes);

  /// Alle Wiki-Artikel: mitgelieferte und eigene (ab 0.7.0).
  List<WikiArticle> get wiki => [...builtInWiki, ...wikiArticles];
  WikiArticle? wikiById(String id) {
    for (final a in wiki) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Stichtagskurve einer Edelmetallposition (null, solange der Metallpreis fehlt).
  MetalCurve? curveOf(Instrument inst, {double? grams}) {
    final sp = spot[inst.metal];
    if (inst.valuation != 'METALL' || sp == null || sp.isEmpty) return null;
    return metalCurve(inst, sortedTxns, manualPrices, dealerQuotes, sp, settings, grams: grams ?? mainGramsOf(inst));
  }

  /// Ab 0.7.0: Feingewicht des Bestands (Summe der Käufe mit Restmenge, je Kauf eigenes Gewicht).
  double gramsOf(Instrument inst, [DateTime? at]) =>
      inst.valuation == 'METALL' ? metalGrams(inst, sortedTxns, at ?? today()) : 0;

  /// Größe mit dem meisten Bestandsgewicht (für Grafik und Bewertungskarte), sonst Positionsgewicht.
  double mainGramsOf(Instrument inst) {
    final byG = <double, double>{};
    for (final l in metalLots(inst, sortedTxns, today())) {
      if (l.qty > 1e-12) byG[l.grams] = (byG[l.grams] ?? 0) + l.qty * l.grams;
    }
    if (byG.isEmpty) return inst.fineGrams;
    return byG.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Ab 0.7.0: Bewertung je Kauf heute (Händler kauft, Wiederbeschaffung).
  List<LotValue> lotValuesOf(Instrument inst, [DateTime? at]) {
    final sp = spot[inst.metal];
    if (inst.valuation != 'METALL' || sp == null || sp.isEmpty) return const [];
    return metalLotValues(inst, at ?? today(), sortedTxns, manualPrices, dealerQuotes, sp, settings);
  }

  /// Plausibilitätshinweise einer Position (leer = unauffällig).
  List<String> warningsOf(Instrument inst) {
    final c = curveOf(inst) ??
        MetalCurve(const [], 1, 1, 1, 'PAUSCHAL', inst.procurementOrDefault == 'ONLINE');
    return metalWarnings(inst, sortedTxns, c);
  }

  /// Online-Metallpreis €/g am Tag t (für das Mitspeichern bei Stichtagen).
  double? onlinePerGram(String metal, DateTime t) => spotPerGram(metal, t);

  /// Metallpreis in €/g am Tag t (null, wenn noch nicht geladen).
  double? spotPerGram(String metal, DateTime t) {
    final sp = spot[metal];
    return sp == null ? null : spotAt(sp, day(t));
  }

  /// Portfolioverlauf für einen Chart-Zeitraum mit passender Messpunktdichte.
  List<HistoryPoint> portfolioSeries(String range, {bool? replacement, bool Function(Instrument)? include}) {
    final now = today();
    // Das Portfolio wird täglich bewertet; der Handelstag-Puffer gilt nur für Kursreihen.
    final from = range == '1T' ? now.subtract(const Duration(days: 1)) : rangeStartFor(range, now);
    final density = switch (range) {
      '3M' || '6M' => '1J',
      '2J' || '3J' => '5J',
      _ => range,
    };
    return portfolioHistory(
      instruments: instruments,
      transactions: include == null
          ? transactions
          : [for (final t in transactions) if (instruments[t.instrumentId] case final i? when include(i)) t],
      manual: manualPrices,
      series: series,
      spotSeries: spot,
      settings: settings,
      until: now,
      quotes: dealerQuotes,
      from: from,
      pointsPerYear: chartPointsPerYear(density, settings.pointsPerYear),
      replacement: replacement ?? settings.historyReplacement,
    );
  }

  /// Ab 0.9.0 (F1/F2): Investiert, Verkaufs- und Wiederbeschaffungswert je Position und gesamt.
  /// Werte nur aus Vergleichsgruppen gehören nicht zum Bestand.
  PortfolioWorth worthOn([DateTime? t, bool Function(Instrument)? include]) {
    final compareOnly = compareOnlyIds();
    return portfolioWorth(
      instruments: instruments,
      txsSorted: sortedTxns,
      manual: manualPrices,
      series: series,
      spotSeries: spot,
      settings: settings,
      t: day(t ?? today()),
      quotes: dealerQuotes,
      include: (i) => !compareOnly.contains(i.id) && (include == null || include(i)),
    );
  }

  double quantityOf(String id) {
    var q = 0.0;
    for (final t in transactions) {
      if (t.instrumentId != id) continue;
      if (t.type == 'KAUF') q += t.quantity;
      if (t.type == 'VERKAUF') q -= t.quantity;
    }
    return q;
  }

  /// Kurs- bzw. Wertreihe einer Position für Charts (Kurse oder abgeleitete Metallwerte).
  List<PricePoint> chartSeries(Instrument inst, DateTime from) {
    if (inst.valuation == 'KURS' || inst.valuation == 'MANUELL') {
      // Nur beobachtete Preise: Buchungen ergänzen fehlende Tage, Stichtage haben Vorrang.
      // Der Anbieter-Cache bleibt getrennt, insbesondere für Analysen und Nachladen.
      final prices = <DateTime, double>{
        for (final t in transactions)
          if (t.instrumentId == inst.id && (t.type == 'KAUF' || t.type == 'VERKAUF') && !t.date.isBefore(from))
            day(t.date): t.price,
        if (inst.valuation == 'KURS')
          for (final p in series[inst.id] ?? const <PricePoint>[])
            if (!p.date.isBefore(from)) day(p.date): p.value,
        for (final p in manualPrices)
          if (p.instrumentId == inst.id && !p.date.isBefore(from)) day(p.date): p.price,
      };
      return [for (final e in prices.entries) PricePoint(e.key, e.value)]..sort((a, b) => a.date.compareTo(b.date));
    }
    final base = inst.valuation == 'METALL' ? (spot[inst.metal] ?? const <PricePoint>[]) : const <PricePoint>[];
    var dates = base.isNotEmpty
        ? base.where((p) => !p.date.isBefore(from)).map((p) => p.date).toList()
        : measurementDates(from.year < 1990 ? _firstUse(inst) : from, today(), 12);
    if (dates.length > 400) {
      final step = dates.length / 400;
      dates = [for (var i = 0; i < 400; i++) dates[(i * step).floor()], dates.last];
    }
    final out = <PricePoint>[];
    for (final d in dates) {
      final r = priceOn(inst, d);
      if (r.price != null) out.add(PricePoint(d, r.price!));
    }
    return out;
  }

  DateTime _firstUse(Instrument inst) {
    final ds = [
      ...transactions.where((t) => t.instrumentId == inst.id).map((t) => t.date),
      ...manualPrices.where((p) => p.instrumentId == inst.id).map((p) => p.date),
    ]..sort();
    return ds.isEmpty ? today() : ds.first;
  }

  // ------------------------------------------------------------ Kurse laden

  /// Ergänzt ausschließlich fehlende Handelstage dieses Symbols. Keine Aktualisierung
  /// anderer Positionen, der Benchmark oder der separat gespeicherten Stichtagspreise.
  Future<int> reloadYahooHistory(Instrument inst) async {
    if (busy) throw SourceProblem('Kursabruf läuft bereits.');
    final symbol = inst.symbol.trim();
    final currency = inst.currency;
    void checkSource() {
      _needSource(providerYahoo, 'Kurse');
      if (settings.srcQuotes != providerYahoo || inst.valuation != 'KURS' || symbol.isEmpty ||
          instruments[inst.id] != inst || inst.symbol.trim() != symbol || inst.currency != currency) {
        throw SourceProblem('Yahoo als Kursquelle und eine unveränderte Börsenposition erforderlich.');
      }
      final info = seriesInfo[inst.id];
      if (info != null && !info.matchesYahoo(symbol, currency)) {
        throw SourceProblem('Quelle, Symbol oder Währung weicht ab. Bitte zuerst die Kurse aktualisieren.');
      }
    }

    checkSource();
    busy = true;
    notifyListeners();
    try {
      final raw = await _yahoo(() => provider.yahooLong(symbol));
      if (raw.currency != currency) {
        throw SourceProblem('Yahoo meldet ${raw.currency} statt $currency. Bitte Börsenplatz und Währung prüfen.');
      }
      final cutoff = today();
      var eur = raw.points.where((p) => p.date.isBefore(cutoff)).toList();
      final supplied = eur.length;
      if (eur.isEmpty) throw SourceProblem('Keine historischen Tageskurse verfügbar.');
      if (currency != 'EUR') {
        if (settings.srcFx != providerFrankfurter) throw SourceProblem('EZB-Wechselkurse nicht ausgewählt.');
        _needSource(providerFrankfurter, 'Wechselkurse');
        eur = PriceProvider.toEur(eur, await provider.ecb(currency));
        if (eur.isEmpty) throw SourceProblem('Keine passenden EZB-Wechselkurse für $currency.');
      }
      checkSource();
      final cached = series[inst.id] ?? const <PricePoint>[];
      final merged = mergeDailyPrices(eur, cached);
      final added = merged.length - cached.map((p) => day(p.date)).toSet().length;
      series[inst.id] = merged;
      seriesInfo[inst.id] = SeriesInfo(providerYahoo, symbol, currency, DateTime.now(),
          'Historie ergänzt: $added Tageskurse · vorhandene Preise beibehalten'
          '${supplied > eur.length ? ' · ${supplied - eur.length} ohne EZB-Kurs ausgelassen' : ''}');
      companyPrices.removeWhere((key, _) => key.startsWith('${inst.id}|'));
      await _saveCache();
      await commit();
      return added;
    } finally {
      busy = false;
      notifyListeners();
      await saveProviderState();
    }
  }

  /// [force]: bei Yahoo auch Reihen neu laden, die jünger als der Mindestabstand sind (Knopf „Aktualisieren“).
  Future<void> refreshPrices({bool force = false}) async {
    if (busy) return;
    busy = true;
    lastError = null;
    notifyListeners();
    final errors = <String>[];
    try {
      final fxCache = <String, List<PricePoint>>{};
      Future<List<PricePoint>> fx(String cur) async =>
          fxCache[cur] ??= await provider.ecb(cur);

      // ab 0.11.0: Quelle je Datenart; je Anbieter nur eine Meldung, wenn er bremst oder nicht eingerichtet ist
      final blocked = <String>{};
      void problem(String key, String label, Object e) {
        final msg = redactSecrets('$e');
        final group = e is RateLimited ? 'rl:${e.provider}' : (e is SourceProblem && msg.contains('nicht eingerichtet') ? msg : '');
        if (group.isEmpty || blocked.add(group)) errors.add(group.isEmpty ? '$label: $msg' : msg);
        _src(key, label, settings.srcQuotes, error: msg);
      }

      final qm = providerById(settings.srcQuotes);
      for (final inst in instruments.values) {
        if (inst.valuation != 'KURS' || inst.symbol.isEmpty) continue;
        final info = seriesInfo[inst.id];
        if (qm != null &&
            info != null &&
            info.provider == qm.id &&
            (series[inst.id]?.isNotEmpty ?? false) &&
            DateTime.now().difference(info.fetchedAt) < qm.minAge &&
            !(force && qm.id == providerYahoo)) {
          continue; // Mindestabstand je Wert (Abrufgrenzen schonen)
        }
        try {
          final (raw, si, cs) = await fetchQuoteSeries(inst.symbol,
              overrides: inst.providerSymbols, fallbackCurrency: inst.currency.isEmpty ? 'USD' : inst.currency);
          final eur = raw.currency == 'EUR' ? raw.points : PriceProvider.toEur(raw.points, await fx(raw.currency));
          _updatePrices(inst, si, eur);
          if (cs != null) {
            candles[inst.id] = raw.currency == 'EUR'
                ? cs
                : PriceProvider.candlesToEur(cs, await fx(raw.currency));
          }
          _src('kurs:${inst.id}', inst.name,
              '${providerById(si.provider)?.name ?? si.provider} ${si.symbol}${raw.currency == 'EUR' ? '' : ' · EZB ${raw.currency}'}',
              lastData: raw.points.isEmpty ? null : raw.points.last.date);
        } catch (e) {
          problem('kurs:${inst.id}', inst.name, e);
        }
      }
      // Gold und Silber immer (Gold/Silber-Verhältnis in den Analysen).
      final metals = {
        'GOLD',
        'SILBER',
        ...instruments.values.where((i) => i.metal.isNotEmpty).map((i) => i.metal),
        ...dealerQuotes.map((q) => q.metal),
      };
      final metalOn = settings.srcMetal == providerYahoo && yahooActive;
      for (final m in metals) {
        final sym = metalSymbols[m];
        if (sym == null) continue;
        if (!metalOn) {
          _src('metall:$m', '${metalLabels[m] ?? m} (Online-Preis)', 'aus',
              error: 'kein Bezugskurs eingerichtet – nur Händler- und Stichtagspreise');
          continue;
        }
        try {
          // ab 0.8.1: mit Ersatzquelle, falls der Terminkurs ausfällt oder seit Tagen steht
          final (raw, src) = await _yahoo(() => provider.metalLong(m));
          spot[m] = spotEurPerGram(raw.points, await fx('USD'), unitG: metalUnitG(m));
          spotSource[m] = src;
          final last = raw.points.isEmpty ? null : raw.points.last.date;
          final stale = last != null && DateTime.now().toUtc().difference(last).inDays > 4;
          if (stale) {
            errors.add('${metalLabels[m] ?? m}: letzter Online-Kurs vom ${deDay(last)} ($src) – Quelle liefert nichts Neueres');
          }
          _src('metall:$m', '${metalLabels[m] ?? m} (Online-Preis)', 'Yahoo $src · EZB USD',
              lastData: last, error: stale ? 'seit mehr als 4 Tagen kein neuer Kurs' : null);
        } catch (e) {
          if (e is RateLimited) {
            if (blocked.add('rl:${e.provider}')) errors.add('$e');
          } else {
            errors.add('${metalLabels[m] ?? m}: ${redactSecrets('$e')}');
          }
          _src('metall:$m', '${metalLabels[m] ?? m} (Online-Preis)', 'Yahoo ${metalSymbols[m]}', error: redactSecrets('$e'));
        }
      }
      await _refreshBenchmarks(fxCache, problem, force: force);
      for (final e in fxCache.entries) {
        _src('fx:${e.key}', 'Wechselkurs EUR/${e.key}', 'EZB', lastData: e.value.isEmpty ? null : e.value.last.date);
      }
      // ab 0.9.0 (Z9): Geschäftszahlen für Fundamentaldaten-Kacheln (Cache 7 Tage, nur mit SEC-Kontakt)
      if (settings.secContact.trim().isNotEmpty) {
        for (final t in tiles.followedBy(androidTiles).where((t) => t.type == 'FUNDAMENTAL')) {
          final inst = instruments[t.instrumentId];
          final tk = inst == null ? null : secTickerOf(inst);
          if (tk == null) continue;
          try {
            final f = await loadFundamentals(tk);
            _src('sec:$tk', 'Geschäftszahlen ${inst!.name}', 'SEC $tk', lastData: f.years.isEmpty ? null : f.years.last.end);
          } catch (e) {
            _src('sec:$tk', 'Geschäftszahlen ${inst!.name}', 'SEC $tk', error: redactSecrets('$e'));
          }
        }
      }
      if (settings.srcQuotes == providerYahoo) candles.clear(); // andere Quellen: Kerzen kamen mit dem Kursabruf
      companyPrices.clear(); // ab 0.10.0
      candles4h.clear();
      pricesUpdatedAt = DateTime.now();
      await _saveCache();
      await saveProviderState();
    } catch (e) {
      errors.add('$e');
    } finally {
      busy = false;
      if (errors.isNotEmpty) lastError = errors.join('\n');
    }
    await commit();
  }

  // ------------------------------------------------------------ Widgets

  Future<void> publishSnapshots({bool rebuild = true}) async {
    try {
      if (rebuild || snapshot == null) {
        snapshot = _buildSnapshotSafe();
        notifyListeners();
      }
      final snaps = snapshot;
      if (snaps == null) return;
      await writeSnapshots(snaps, await dataDir());
    } catch (e) {
      debugPrint('Schnappschuss fehlgeschlagen: $e');
    }
  }

  // ------------------------------------------------------------ Import/Export

  String exportTransactionsCsv() => exportTransactions(instruments, transactions);
  String exportManualPricesCsv() => exportManualPrices(manualPrices);
  String exportHistoryCsv() => exportHistory(instruments, history);
  String exportDealerQuotesCsv() => exportDealerQuotes(dealerQuotes);
  String exportBackupJson() => const JsonEncoder.withIndent(' ').convert(toBackup());

  /// Gibt eine Meldung für den Nutzer zurück.
  String importTransactionsCsv(String text) {
    final r = importTransactions(text, instruments, newId);
    for (final i in r.newInstruments) {
      instruments[i.id] = i;
    }
    transactions.addAll(r.transactions);
    return '${r.transactions.length} Buchungen, ${r.newInstruments.length} neue Positionen'
        '${r.errors.isEmpty ? '' : '\n${r.errors.length} Fehler:\n${r.errors.take(10).join('\n')}'}';
  }

  String importManualPricesCsv(String text) {
    final kind = detectCsvKind(text);
    if (kind == 'HAENDLER') {
      return 'Datei im Händlerkurs-Format erkannt – als Händlerkurse importiert:\n${_importDealer(text)}';
    }
    if (kind != 'STICHTAG') return _wrongFormat(kind, 'STICHTAG');
    final errors = <String>[];
    final ps = importManualPrices(text, newId, errors);
    final unknown = ps.where((p) => !instruments.containsKey(p.instrumentId)).length;
    manualPrices.addAll(ps.where((p) => instruments.containsKey(p.instrumentId)));
    return '${ps.length - unknown} Stichtagspreise'
        '${unknown > 0 ? ', $unknown mit unbekannter Position übersprungen' : ''}'
        '${errors.isEmpty ? '' : '\n${errors.length} Fehler:\n${errors.take(10).join('\n')}'}';
  }

  String importDealerQuotesCsv(String text) {
    final kind = detectCsvKind(text);
    if (kind == 'STICHTAG') {
      return 'Datei im Stichtagspreis-Format erkannt – als Stichtagspreise importiert:\n${importManualPricesCsv(text)}';
    }
    if (kind != 'HAENDLER') return _wrongFormat(kind, 'HAENDLER');
    return _importDealer(text);
  }

  String _wrongFormat(String found, String expected) =>
      'Nichts importiert: Kopfzeile passt nicht.\nGefunden: ${csvKindLabels[found]}\n'
      'Erwartet: ${csvKindLabels[expected]}';

  String _importDealer(String text) {
    final errors = <String>[];
    final qs = importDealerQuotes(text, newId, errors);
    var replaced = 0;
    for (final q in qs) {
      // ab 0.6.1: gleiche Zeile (Tag, Metall, Gewicht, Artikel, Händler, Position) ersetzt die alte
      final n = dealerQuotes.length;
      dealerQuotes.removeWhere((x) =>
          x.date == q.date &&
          x.metal == q.metal &&
          (x.fineGrams - q.fineGrams).abs() < 1e-6 &&
          x.article == q.article &&
          x.dealer == q.dealer &&
          x.instrumentId == q.instrumentId);
      replaced += n - dealerQuotes.length;
      dealerQuotes.add(q);
    }
    return '${qs.length} Händlerpreise${replaced > 0 ? ' ($replaced vorhandene ersetzt)' : ''}'
        '${_dealerImpact(qs)}'
        '${errors.isEmpty ? '' : '\n${errors.length} Fehler:\n${errors.take(10).join('\n')}'}';
  }

  /// Wirkung importierter Händlerpreise je Position (ab 0.6.1).
  String _dealerImpact(List<DealerQuote> qs) {
    if (qs.isEmpty) return '';
    final metals = {for (final q in qs) q.metal};
    final lines = <String>[];
    final used = <DealerQuote>{};
    for (final i in instruments.values) {
      final m = i.metal.isNotEmpty ? i.metal : metalOfFuture(i.symbol);
      if (!metals.contains(m) || quantityOf(i.id).abs() < 1e-12) continue;
      if (i.valuation != 'METALL') {
        lines.add('• ${i.name}: wird nach ${i.symbol.isEmpty ? 'Kurs' : 'Kurs ${i.symbol}'} bewertet – Preise wirken erst '
            'nach „Auf Metallbewertung umstellen“ (Positionsseite)');
        continue;
      }
      final sizes = {i.fineGrams, for (final l in metalLots(i, sortedTxns, today())) if (l.qty > 1e-12) l.grams};
      final hits = qs
          .where((q) =>
              q.instrumentId == i.id ||
              (q.instrumentId.isEmpty && q.metal == m && sizes.any((g) => sameWeightClass(q.fineGrams, g))))
          .toList();
      used.addAll(hits);
      lines.add(hits.isEmpty
          ? '• ${i.name} (${sizes.map(fmtWeight).join(', ')}): keine Preise dieser Größen – nur für die Spanne genutzt'
          : '• ${i.name} (${sizes.map(fmtWeight).join(', ')}): ${hits.length} Preise wirken auf die Bewertung');
    }
    final unused = <String>{
      for (final q in qs)
        if (!used.contains(q) && q.instrumentId.isEmpty) '${metalLabels[q.metal] ?? q.metal} ${fmtWeight(q.fineGrams)}'
    };
    if (unused.isNotEmpty) lines.add('• Ohne passende Position (nur Spanne): ${unused.join(', ')}');
    return lines.isEmpty ? '\nKeine Position mit Bestand für diese Metalle.' : '\n${lines.join('\n')}';
  }

  // ------------------------------------------------------------ Listen und Einstellungen (ab 0.4.1)

  String exportListsCsv() => writeCsv(listsHeader, [
        for (final g in compareGroups)
          for (final id in g.instrumentIds)
            if (instruments[id] != null)
              [g.name, instruments[id]!.name, instruments[id]!.symbol, instruments[id]!.kind, instruments[id]!.isin, ''],
      ]);

  /// Ergänzt Listen aus einer CSV: gleichnamige Listen bekommen die Werte dazu, neue werden angelegt.
  /// Werte ohne Symbol (z. B. nicht börsennotiert) werden gemeldet und übersprungen.
  String importListsCsv(String text) {
    final kind = detectCsvKind(text);
    if (kind != 'LISTEN') return _wrongFormat(kind, 'LISTEN');
    final rows = parseListsCsv(text);
    final skipped = <String>[];
    final created = <Instrument>[];
    final touched = <String>{};
    var added = 0;
    for (final r in rows) {
      if (r.symbol.isEmpty) {
        skipped.add('${r.list}: ${r.name.isEmpty ? '(ohne Name)' : r.name} – kein Börsensymbol${r.note.isEmpty ? '' : ' (${r.note})'}');
        continue;
      }
      var g = compareGroups.where((x) => x.name.toLowerCase() == r.list.toLowerCase()).firstOrNull;
      if (g == null) {
        g = CompareGroup(id: newId(), name: r.list);
        compareGroups.add(g);
      }
      touched.add(g.name);
      final before = instruments.length;
      final inst = instrumentForSymbol(r.symbol, r.name);
      if (instruments.length > before) {
        inst.kind = r.kind;
        inst.isin = r.isin;
        created.add(inst);
      }
      if (g.instrumentIds.contains(inst.id)) continue;
      if (g.instrumentIds.length >= compareGroupMax) {
        skipped.add('${g.name}: ${r.name} – Liste voll (höchstens $compareGroupMax Werte)');
        continue;
      }
      g.instrumentIds.add(inst.id);
      added++;
    }
    if (created.isNotEmpty) {
      // Kurse der neuen Werte im Hintergrund laden.
      Future<void>.delayed(const Duration(milliseconds: 300), () => refreshInstruments(created));
    }
    return '$added Werte in ${touched.length} Listen (${touched.join(', ')}), '
        '${created.length} neue Positionen ohne Bestand angelegt'
        '${created.isEmpty ? '' : ' – Kurse werden geladen'}.'
        '${skipped.isEmpty ? '' : '\n\nÜbersprungen:\n${skipped.join('\n')}'}';
  }

  static const settingsFormat = 'hometicker-einstellungen-1';
  static const settingsFormatsAccepted = {'hometicker-einstellungen-1', 'tvlight-einstellungen-1'};

  Map<String, String> _ref(String instrumentId) {
    final i = instruments[instrumentId];
    return i == null ? {} : {'symbol': i.symbol, 'name': i.name, 'isin': i.isin, 'kind': i.kind};
  }

  /// Einstellungen, Listen, Kacheln und Dashboards – ohne Bestand und ohne API-Schlüssel.
  /// Positionen werden über Symbol/Name referenziert, damit die Datei auf jedem Gerät passt.
  Map<String, dynamic> _exportTile(TileConfig t) => {
        ...t.toJson(),
        if (t.type == 'VERGLEICH' || t.type == 'LISTE')
          'listName': groupById(t.instrumentId)?.name ?? ''
        else if (t.instrumentId.isNotEmpty && t.type != 'WISSEN')
          'instrument': _ref(t.instrumentId),
      };

  String exportSettingsJson() => const JsonEncoder.withIndent(' ').convert({
        'format': settingsFormat,
        'appVersion': appVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'settings': settings.toJson(),
        'lists': [
          for (final g in compareGroups)
            {'name': g.name, 'members': [for (final id in g.instrumentIds) _ref(id)]},
        ],
        'tiles': tiles.map(_exportTile).toList(),
        'androidTiles': androidTiles.map(_exportTile).toList(),
        'dashboards': [
          for (final d in dashboards) {'name': d.name, 'tileIds': d.tileIds},
        ],
      });

  /// Ersetzt Einstellungen, Kacheln und Dashboards; Listen werden nach Namen ergänzt bzw. ersetzt.
  String importSettingsJson(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (!settingsFormatsAccepted.contains(j['format'])) {
      throw const FormatException('Keine HeimTicker-Einstellungsdatei (Feld "format" fehlt oder falsch).');
    }
    final created = <Instrument>[];
    Instrument? resolve(Map<String, dynamic>? r) {
      if (r == null) return null;
      final sym = (r['symbol'] as String? ?? '').trim();
      final name = (r['name'] as String? ?? '').trim();
      if (sym.isNotEmpty) {
        final before = instruments.length;
        final i = instrumentForSymbol(sym, name);
        if (instruments.length > before) {
          i.kind = r['kind'] as String? ?? i.kind;
          i.isin = r['isin'] as String? ?? '';
          created.add(i);
        }
        return i;
      }
      // ohne Symbol (z. B. Metallposition): über Name suchen
      return instruments.values.where((i) => i.name == name).firstOrNull;
    }

    settings = Settings.fromJson(j['settings'] as Map<String, dynamic>? ?? {});
    var lists = 0;
    final missing = <String>[];
    for (final l in (j['lists'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) {
      final name = l['name'] as String? ?? 'Liste';
      final ids = <String>[];
      for (final m in (l['members'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) {
        final i = resolve(m);
        if (i == null) {
          missing.add('$name: ${m['name'] ?? '?'}');
        } else if (!ids.contains(i.id)) {
          ids.add(i.id);
        }
      }
      final g = compareGroups.where((x) => x.name == name).firstOrNull;
      if (g == null) {
        compareGroups.add(CompareGroup(id: newId(), name: name, instrumentIds: ids));
      } else {
        g.instrumentIds = ids;
      }
      lists++;
    }
    final idMap = <String, String>{};
    List<TileConfig> readTiles(String key) {
      final result = <TileConfig>[];
      for (final tj in (j[key] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) {
        final t = TileConfig.fromJson(tj);
        final oldId = t.id;
        t.id = newId();
        if (t.type == 'VERGLEICH' || (t.type == 'LISTE' && (tj['listName'] as String? ?? '').isNotEmpty)) {
          final g = compareGroups.where((x) => x.name == tj['listName']).firstOrNull;
          if (g == null) continue;
          t.instrumentId = g.id;
        } else if (t.type != 'LISTE' && tj['instrument'] != null) {
          final i = resolve((tj['instrument'] as Map).cast<String, dynamic>());
          if (i == null && tileTypesWithInstrument.contains(t.type)) continue;
          t.instrumentId = i?.id ?? '';
        }
        if (key == 'tiles') idMap[oldId] = t.id;
        result.add(t);
      }
      return result;
    }

    tiles
      ..clear()
      ..addAll(readTiles('tiles'));
    androidTiles
      ..clear()
      ..addAll(readTiles('androidTiles'));
    dashboards
      ..clear()
      ..addAll([
        for (final d in (j['dashboards'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>())
          Dashboard(
            id: newId(),
            name: d['name'] as String? ?? 'Dashboard',
            tileIds: [for (final id in (d['tileIds'] as List<dynamic>? ?? []).cast<String>()) if (idMap[id] != null) idMap[id]!],
          ),
      ]);
    ensureDashboards();
    if (created.isNotEmpty) {
      Future<void>.delayed(const Duration(milliseconds: 300), () => refreshInstruments(created));
    }
    return 'Einstellungen übernommen: $lists Listen, ${tiles.length} Kacheln, ${androidTiles.length} Android-Widgets, ${dashboards.length} Dashboards'
        '${created.isEmpty ? '' : ', ${created.length} neue Positionen ohne Bestand (Kurse werden geladen)'}.'
        '${missing.isEmpty ? '' : '\n\nNicht gefunden:\n${missing.join('\n')}'}'
        '\n\nAPI-Schlüssel sind nicht enthalten – bei Bedarf neu eintragen.';
  }

  String importBackupJson(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (!backupFormatsAccepted.contains(j['format'])) {
      throw const FormatException('Keine HeimTicker-Sicherung (Feld "format" fehlt oder falsch).');
    }
    // Vor dem ersten clear() auch die letzten Datensätze probeweise einlesen.
    if (j['instruments'] is! List || j['transactions'] is! List) {
      throw const FormatException('Unvollständige Sicherung: Positionen oder Buchungen fehlen.');
    }
    final probe = AppStore();
    try {
      probe.applyBackup(j, notify: false);
    } on TypeError {
      throw const FormatException('Ungültige Daten in der Sicherung. Der Bestand wurde nicht ersetzt.');
    } finally {
      probe.dispose();
    }
    applyBackup(j);
    return '${instruments.length} Positionen, ${transactions.length} Buchungen wiederhergestellt';
  }
}

/// Beginn eines Chart-Zeitraums.
DateTime rangeStartFor(String range, DateTime now) {
  switch (range) {
    case '1T':
      return DateTime.utc(now.year, now.month, now.day - 4); // Vortag; Wochenende überbrücken
    case '1W':
      return DateTime.utc(now.year, now.month, now.day - 7);
    case '1M':
      return DateTime.utc(now.year, now.month - 1, now.day);
    case '3M':
      return DateTime.utc(now.year, now.month - 3, now.day);
    case '6M':
      return DateTime.utc(now.year, now.month - 6, now.day);
    case 'YTD':
      return DateTime.utc(now.year);
    case '1J':
      return DateTime.utc(now.year - 1, now.month, now.day);
    case '2J':
      return DateTime.utc(now.year - 2, now.month, now.day);
    case '3J':
      return DateTime.utc(now.year - 3, now.month, now.day);
    case '5J':
      return DateTime.utc(now.year - 5, now.month, now.day);
    case '10J':
      return DateTime.utc(now.year - 10, now.month, now.day);
    default:
      return DateTime.utc(1); // MAX: auch vor 1900 erfasste Beschaffungen und Preise
  }
}

/// Z7 (ab 0.9.0): Stand einer Datenquelle beim letzten Abruf.
class SourceStatus {
  final String label;
  final String source; // z. B. „Yahoo GC=F · EZB USD“
  final DateTime checkedAt; // Zeitpunkt des Abrufs (lokal)
  final DateTime? lastData; // Datum des letzten gelieferten Werts
  final String? error;
  const SourceStatus(this.label, this.source, this.checkedAt, this.lastData, this.error);
  bool get ok => error == null;
}
