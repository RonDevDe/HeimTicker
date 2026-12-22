// Austauschbare Datenquellen (ab 0.11.0).
//
// Jeder Anbieter beschreibt sich über [ProviderMeta]: Kennung, Name, Fähigkeiten, Schlüssel (keiner, optional,
// Pflicht), Links zu Bedingungen und Schlüsselantrag, Pflicht-Quellenangabe und Abrufgrenzen. Das Register
// [marketProviders] ist die einzige Stelle, an der Anbieter eingetragen werden; die Einstellungen lesen daraus.
// Abrufe laufen nur vom Gerät des Nutzers aus, mit seinem eigenen Schlüssel – kein Server, kein Schlüssel im Code.
//
// Yahoo bleibt Voreinstellung und läuft über die bisherigen Funktionen in providers.dart unverändert.

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'analysis.dart';
import 'models.dart';
import 'providers.dart';
import 'security.dart';

enum DataCap { quotes, history, search, fx, metal, news }

enum KeyMode { none, optional, required }

const capLabels = {
  DataCap.quotes: 'Kurse',
  DataCap.history: 'Historie',
  DataCap.search: 'Suche',
  DataCap.fx: 'Wechselkurse',
  DataCap.metal: 'Edelmetall-Bezugskurse',
  DataCap.news: 'Schlagzeilen',
};

class ProviderMeta {
  final String id;
  final String name;
  final Set<DataCap> caps;
  final KeyMode keyMode;
  final String termsUrl;
  final String keyUrl; // Seite zum Beantragen eines Schlüssels
  final String attribution; // Pflicht-Quellenangabe (leer = keine)
  final String freeTier; // Kurzbeschreibung des kostenlosen Zugangs
  final String hint; // Hinweis für die Anbieterkarte
  final Duration minSpacing; // Mindestabstand zwischen zwei Anfragen
  final int dailyLimit; // Anfragen je Tag (0 = keine bekannte Grenze)
  final Duration minAge; // eine Reihe frühestens nach dieser Zeit neu laden
  final bool personal; // nur persönliche, nicht-kommerzielle Nutzung erlaubt
  const ProviderMeta({
    required this.id,
    required this.name,
    required this.caps,
    required this.keyMode,
    required this.termsUrl,
    this.keyUrl = '',
    this.attribution = '',
    this.freeTier = '',
    this.hint = '',
    this.minSpacing = const Duration(milliseconds: 250),
    this.dailyLimit = 0,
    this.minAge = const Duration(minutes: 5),
    this.personal = false,
  });
  bool can(DataCap c) => caps.contains(c);
}

const providerYahoo = 'YAHOO';
const providerFrankfurter = 'FRANKFURTER';
const providerEodhd = 'EODHD';
const providerAlpha = 'ALPHAVANTAGE';
const providerTwelve = 'TWELVEDATA';
const sourceOff = 'AUS';

/// Register aller Anbieter. Weitere Anbieter: hier eintragen und in [MarketData] die Abrufe ergänzen.
const marketProviders = <ProviderMeta>[
  ProviderMeta(
    id: providerYahoo,
    name: 'Yahoo Finance',
    caps: {DataCap.quotes, DataCap.history, DataCap.search, DataCap.metal, DataCap.news},
    keyMode: KeyMode.optional,
    termsUrl: 'https://legal.yahoo.com/xw/en/yahoo/terms/otos/index.html',
    attribution: 'Kurse: Yahoo Finance',
    freeTier: 'ohne Anmeldung; laut Yahoo nur für die persönliche, nicht-kommerzielle Nutzung',
    hint: 'Yahoo stellt keine offizielle Schnittstelle bereit. Die Nutzungsbedingungen untersagen das Abrufen von Daten '
        'mit automatisierten Mitteln; die Daten sind nur für die persönliche, nicht-kommerzielle Nutzung gedacht. '
        'HeimTicker ruft nur auf deinem Gerät, für dich und auf deine Veranlassung ab – ohne Server. Ob das für dich '
        'zulässig ist, entscheidest du selbst; die Verantwortung liegt bei dir. Derzeit verlangt Yahoo keinen Schlüssel. '
        'Ändert Yahoo das, muss ggf. ein Schlüssel ergänzt werden – das Feld dafür ist vorbereitet.',
    minSpacing: Duration(milliseconds: 250),
    minAge: Duration(minutes: 5),
    personal: true,
  ),
  ProviderMeta(
    id: providerFrankfurter,
    name: 'EZB-Referenzkurse (Frankfurter)',
    caps: {DataCap.fx},
    keyMode: KeyMode.none,
    termsUrl: 'https://frankfurter.dev',
    attribution: 'Wechselkurse: Europäische Zentralbank',
    freeTier: 'ohne Anmeldung, Open Source',
    hint: 'Offizielle Referenzkurse der Europäischen Zentralbank (werktags ca. 16 Uhr) über frankfurter.dev.',
    minSpacing: Duration(milliseconds: 200),
    minAge: Duration(hours: 1),
  ),
  ProviderMeta(
    id: providerEodhd,
    name: 'EODHD',
    caps: {DataCap.quotes, DataCap.history, DataCap.search},
    keyMode: KeyMode.required,
    termsUrl: 'https://eodhd.com/financial-apis/terms-conditions',
    keyUrl: 'https://eodhd.com/register',
    attribution: 'Kurse: EODHD',
    freeTier: 'kostenlos 20 Abrufe je Tag und 1 Jahr Historie – nur zum Ausprobieren; persönliche Nutzung',
    hint: 'Börsen weltweit, auch Xetra. Ein Abruf je Wert und Tag (Tagesschlusskurse).',
    minSpacing: Duration(milliseconds: 300),
    dailyLimit: 0,
    minAge: Duration(hours: 12),
    personal: true,
  ),
  ProviderMeta(
    id: providerAlpha,
    name: 'Alpha Vantage',
    caps: {DataCap.quotes, DataCap.history, DataCap.search, DataCap.news},
    keyMode: KeyMode.required,
    termsUrl: 'https://www.alphavantage.co/terms_of_service/',
    keyUrl: 'https://www.alphavantage.co/support/#api-key',
    attribution: 'Kurse: Alpha Vantage',
    freeTier: 'kostenlos 25 Abrufe je Tag; vor allem US-Werte',
    hint: 'Derselbe Schlüssel gilt auch für die Alpha-Vantage-Schlagzeilen unter „Nachrichten“.',
    minSpacing: Duration(milliseconds: 1200),
    dailyLimit: 25,
    minAge: Duration(hours: 12),
  ),
  ProviderMeta(
    id: providerTwelve,
    name: 'Twelve Data',
    caps: {DataCap.quotes, DataCap.history, DataCap.search},
    keyMode: KeyMode.required,
    termsUrl: 'https://twelvedata.com/terms',
    keyUrl: 'https://twelvedata.com/register',
    attribution: 'Kurse: Twelve Data',
    freeTier: 'kostenlos (Basic): 8 je Minute, 800 je Tag, nur US-Börsen, zum Testen gedacht',
    hint: 'Andere Börsen nur mit bezahltem Zugang.',
    minSpacing: Duration(milliseconds: 7600),
    dailyLimit: 800,
    minAge: Duration(hours: 1),
  ),
];

ProviderMeta? providerById(String id) {
  for (final p in marketProviders) {
    if (p.id == id) return p;
  }
  return null;
}

List<ProviderMeta> providersFor(DataCap c) => [for (final p in marketProviders) if (p.can(c)) p];

/// Name des Schlüssels im Schlüsselspeicher bzw. in [HeimTicker.apiKeys] (Alpha Vantage wie bisher „alphavantage“).
String keyNameOf(String providerId) => switch (providerId) {
      providerAlpha => 'alphavantage',
      _ => providerId.toLowerCase(),
    };

// ====================================================================== Symbolzuordnung

/// Yahoo-Börsenendung → EODHD-Börsenkürzel.
const eodhdExchanges = {
  '': 'US',
  'DE': 'XETRA',
  'F': 'F',
  'BE': 'BE',
  'DU': 'DU',
  'HM': 'HM',
  'HA': 'HA',
  'MU': 'MU',
  'SG': 'STU',
  'L': 'LSE',
  'PA': 'PA',
  'AS': 'AS',
  'BR': 'BR',
  'LS': 'LS',
  'MI': 'MI',
  'MC': 'MC',
  'SW': 'SW',
  'VI': 'VI',
  'ST': 'ST',
  'CO': 'CO',
  'HE': 'HE',
  'OL': 'OL',
  'IR': 'IR',
  'TO': 'TO',
  'V': 'V',
  'AX': 'AU',
  'HK': 'HK',
  'T': 'TSE',
};

/// Alpha Vantage: nur wenige Börsen außerhalb der USA.
const alphaSuffixes = {'': '', 'DE': 'DEX', 'L': 'LON', 'TO': 'TRT', 'V': 'TRV', 'BO': 'BSE', 'SS': 'SHH', 'SZ': 'SHZ'};

/// Twelve Data: Börse als eigener Parameter (Symbol:Börse).
const twelveExchanges = {'': '', 'DE': 'XETR', 'L': 'LSE', 'PA': 'Euronext', 'AS': 'Euronext', 'BR': 'Euronext', 'SW': 'SIX', 'TO': 'TSX'};

/// Handelswährung je Börse (für Anbieter, die keine Währung mitliefern). GBX = Pence.
const exchangeCurrency = {
  'US': 'USD', 'XETRA': 'EUR', 'F': 'EUR', 'BE': 'EUR', 'DU': 'EUR', 'HM': 'EUR', 'HA': 'EUR', 'MU': 'EUR',
  'STU': 'EUR', 'LSE': 'GBX', 'PA': 'EUR', 'AS': 'EUR', 'BR': 'EUR', 'LS': 'EUR', 'MI': 'EUR', 'MC': 'EUR',
  'SW': 'CHF', 'VI': 'EUR', 'ST': 'SEK', 'CO': 'DKK', 'HE': 'EUR', 'OL': 'NOK', 'IR': 'EUR', 'TO': 'CAD',
  'V': 'CAD', 'AU': 'AUD', 'HK': 'HKD', 'TSE': 'JPY',
  // Alpha Vantage
  'DEX': 'EUR', 'LON': 'GBX', 'TRT': 'CAD', 'TRV': 'CAD', 'BSE': 'INR', 'SHH': 'CNY', 'SHZ': 'CNY',
  // Twelve Data
  'XETR': 'EUR', 'Euronext': 'EUR', 'SIX': 'CHF', 'TSX': 'CAD',
};

/// Yahoo-Symbol zerlegen: „SAP.DE“ → („SAP“, „DE“), „NVDA“ → („NVDA“, „“).
(String, String) splitYahoo(String s) {
  final t = s.trim().toUpperCase();
  final i = t.lastIndexOf('.');
  if (i <= 0 || i == t.length - 1) return (t, '');
  return (t.substring(0, i), t.substring(i + 1));
}

/// Symbol für einen Anbieter aus dem Yahoo-Symbol bilden; null = keine automatische Zuordnung möglich
/// (Indizes „^…“, Terminkontrakte „=F“, unbekannte Börse). Eine eigene Angabe je Wert hat immer Vorrang.
String? providerSymbolFor(String providerId, String yahooSymbol, {Map<String, String> overrides = const {}}) {
  final own = overrides[providerId]?.trim() ?? '';
  if (own.isNotEmpty) return own;
  final y = yahooSymbol.trim();
  if (providerId == providerYahoo) return y.isEmpty ? null : y;
  if (y.isEmpty || y.startsWith('^') || y.endsWith('=F')) return null;
  // Währungspaare „EURUSD=X“ und Kryptowerte „BTC-EUR“
  if (y.endsWith('=X')) {
    final pair = y.substring(0, y.length - 2);
    return providerId == providerEodhd ? '$pair.FOREX' : null;
  }
  if (RegExp(r'^[A-Z0-9]+-[A-Z]{3}$').hasMatch(y.toUpperCase())) {
    return providerId == providerEodhd ? '${y.toUpperCase()}.CC' : null;
  }
  final (base, suf) = splitYahoo(y);
  switch (providerId) {
    case providerEodhd:
      final ex = eodhdExchanges[suf];
      return ex == null ? null : '$base.$ex';
    case providerAlpha:
      final ex = alphaSuffixes[suf];
      if (ex == null) return null;
      return ex.isEmpty ? base : '$base.$ex';
    case providerTwelve:
      final ex = twelveExchanges[suf];
      if (ex == null) return null;
      return ex.isEmpty ? base : '$base:$ex';
  }
  return null;
}

/// Anbieter-Symbol zurück in ein Yahoo-Symbol (für Treffer aus der Suche anderer Anbieter).
String yahooSymbolFrom(String providerId, String symbol, String exchange) {
  final s = symbol.trim().toUpperCase();
  String back(Map<String, String> table, String ex) {
    for (final e in table.entries) {
      if (e.value.toUpperCase() == ex.toUpperCase()) return e.key.isEmpty ? '' : '.${e.key}';
    }
    return '';
  }

  switch (providerId) {
    case providerEodhd:
      // Suche liefert Code + Börse getrennt
      if (exchange.toUpperCase() == 'FOREX') return '$s=X';
      if (exchange.toUpperCase() == 'CC') return s;
      return '$s${back(eodhdExchanges, exchange)}';
    case providerAlpha:
      final i = s.lastIndexOf('.');
      if (i <= 0) return s;
      return '${s.substring(0, i)}${back(alphaSuffixes, s.substring(i + 1))}';
    case providerTwelve:
      return '$s${back(twelveExchanges, exchange)}';
  }
  return s;
}

/// Währung aus dem Anbieter-Symbol ableiten („SAP.XETRA“ → EUR), sonst [fallback].
String currencyForProviderSymbol(String providerId, String sym, String fallback) {
  if (providerId == providerEodhd) {
    final i = sym.lastIndexOf('.');
    final ex = i < 0 ? 'US' : sym.substring(i + 1);
    if (ex == 'FOREX') return sym.length >= 10 ? sym.substring(3, 6) : fallback;
    if (ex == 'CC') {
      final d = sym.indexOf('-');
      return d < 0 ? fallback : sym.substring(d + 1, min(d + 4, sym.length));
    }
    return exchangeCurrency[ex] ?? fallback;
  }
  if (providerId == providerAlpha) {
    final i = sym.lastIndexOf('.');
    return i < 0 ? 'USD' : (exchangeCurrency[sym.substring(i + 1)] ?? fallback);
  }
  if (providerId == providerTwelve) {
    final i = sym.indexOf(':');
    return i < 0 ? 'USD' : (exchangeCurrency[sym.substring(i + 1)] ?? fallback);
  }
  return fallback;
}

/// Pence (GBX/GBp) in Pfund umrechnen.
RawSeries normalizePence(String currency, List<PricePoint> pts) {
  if (currency == 'GBX' || currency == 'GBp') {
    return RawSeries('GBP', [for (final p in pts) PricePoint(p.date, p.value * 0.01)]);
  }
  return RawSeries(currency, pts);
}

// ====================================================================== Abrufgrenzen

/// Fehler: Anbieter bremst (HTTP 429, Tageslimit) – bis [until] nicht erneut anfragen.
class RateLimited implements Exception {
  final String provider;
  final DateTime until;
  final String reason;
  RateLimited(this.provider, this.until, this.reason);
  @override
  String toString() {
    final t = until.toLocal();
    final hh = t.hour.toString().padLeft(2, '0'), mm = t.minute.toString().padLeft(2, '0');
    return '${providerById(provider)?.name ?? provider}: $reason – nächster Versuch ab $hh:$mm Uhr. '
        'Bis dahin bleiben die zuletzt geladenen Kurse stehen.';
  }
}

/// Fehler, die der Nutzer beheben kann (kein Schlüssel, Anbieter aus, Symbol unbekannt).
class SourceProblem implements Exception {
  final String message;
  SourceProblem(this.message);
  @override
  String toString() => message;
}

/// Zustand je Anbieter (wird in provider-state.json gespeichert, nicht in der Sicherung).
class ProviderState {
  String day; // UTC-Tag des Zählers
  int count;
  DateTime? blockedUntil;
  int strikes; // aufeinanderfolgende 429
  DateTime? lastOk;
  String lastError;
  ProviderState({this.day = '', this.count = 0, this.blockedUntil, this.strikes = 0, this.lastOk, this.lastError = ''});
  Map<String, dynamic> toJson() => {
        'day': day,
        'count': count,
        if (blockedUntil != null) 'blockedUntil': blockedUntil!.toIso8601String(),
        'strikes': strikes,
        if (lastOk != null) 'lastOk': lastOk!.toIso8601String(),
        'lastError': lastError,
      };
  static ProviderState fromJson(Map<String, dynamic> j) => ProviderState(
        day: j['day'] as String? ?? '',
        count: (j['count'] as num?)?.toInt() ?? 0,
        blockedUntil: DateTime.tryParse(j['blockedUntil'] as String? ?? ''),
        strikes: (j['strikes'] as num?)?.toInt() ?? 0,
        lastOk: DateTime.tryParse(j['lastOk'] as String? ?? ''),
        lastError: j['lastError'] as String? ?? '',
      );
}

/// Mindestabstand, Tageszähler und wachsende Pause nach HTTP 429 – je Anbieter.
class RateGate {
  final Map<String, ProviderState> states;
  final DateTime Function() now;
  final Future<void> Function(Duration) sleep;
  final Map<String, DateTime> _lastStart = {};
  RateGate({Map<String, ProviderState>? states, DateTime Function()? now, Future<void> Function(Duration)? sleep})
      : states = states ?? {},
        now = now ?? DateTime.now,
        sleep = sleep ?? ((d) => Future<void>.delayed(d));

  ProviderState stateOf(String id) => states.putIfAbsent(id, () => ProviderState());

  String _utcDay(DateTime t) => isoDay(t.toUtc());

  /// Vor jeder Anfrage: wirft [RateLimited], solange gesperrt oder das Tageslimit erreicht ist; wartet den
  /// Mindestabstand ab.
  Future<void> before(ProviderMeta m) async {
    final s = stateOf(m.id);
    final t = now();
    if (s.blockedUntil != null && t.isBefore(s.blockedUntil!)) {
      throw RateLimited(m.id, s.blockedUntil!, 'Abrufgrenze erreicht');
    }
    if (s.day != _utcDay(t)) {
      s.day = _utcDay(t);
      s.count = 0;
    }
    if (m.dailyLimit > 0 && s.count >= m.dailyLimit) {
      final u = t.toUtc();
      throw RateLimited(m.id, DateTime.utc(u.year, u.month, u.day + 1), 'Tageslimit von ${m.dailyLimit} Abrufen erreicht');
    }
    final last = _lastStart[m.id];
    if (last != null) {
      final wait = m.minSpacing - t.difference(last);
      if (wait > Duration.zero) await sleep(wait);
    }
    _lastStart[m.id] = now();
    s.count++;
  }

  /// Nach jeder Antwort. Bei 429: Pause 4, 8, 16 … höchstens 240 Minuten bzw. so lange, wie „Retry-After“ verlangt.
  void after(ProviderMeta m, {required bool limited, String? retryAfter, String error = ''}) {
    final s = stateOf(m.id);
    final t = now();
    if (limited) {
      s.strikes++;
      var wait = Duration(minutes: min(240, 4 * pow(2, s.strikes - 1).toInt()));
      final ra = int.tryParse(retryAfter?.trim() ?? '');
      if (ra != null && ra > 0 && Duration(seconds: ra) > wait) wait = Duration(seconds: min(ra, 86400));
      s.blockedUntil = t.add(wait);
      s.lastError = 'Abrufgrenze erreicht (HTTP 429)';
      return;
    }
    if (error.isNotEmpty) {
      s.lastError = redactSecrets(error);
      return;
    }
    s.strikes = 0;
    s.blockedUntil = null;
    s.lastOk = t;
    s.lastError = '';
  }

  String statusText(ProviderMeta m) {
    final s = stateOf(m.id);
    final parts = <String>[];
    if (s.blockedUntil != null && now().isBefore(s.blockedUntil!)) {
      parts.add(RateLimited(m.id, s.blockedUntil!, 'Abrufgrenze erreicht').toString());
    } else if (s.lastError.isNotEmpty) {
      parts.add('Letzter Fehler: ${s.lastError}');
    }
    if (s.lastOk != null) parts.add('letzter erfolgreicher Abruf ${deDay(s.lastOk!)} ${_hm(s.lastOk!)}');
    if (s.day == _utcDay(now()) && s.count > 0) {
      parts.add('heute ${s.count}${m.dailyLimit > 0 ? ' von ${m.dailyLimit}' : ''} Abrufe');
    }
    return parts.join(' · ');
  }
}

String _hm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

// ====================================================================== Antworten lesen

/// Ergebnis eines Historien-Abrufs: Tageskerzen in Handelswährung.
class ProviderSeries {
  final String currency;
  final List<Candle> candles;
  final String note; // z. B. „nur 100 Tage (kostenloser Zugang)“
  const ProviderSeries(this.currency, this.candles, [this.note = '']);
  RawSeries get closes => normalizePence(currency, [for (final c in candles) PricePoint(c.date, c.close)]);
  List<Candle> get candlesNormalized {
    if (currency != 'GBX' && currency != 'GBp') return candles;
    return [for (final c in candles) Candle(c.date, c.open * 0.01, c.high * 0.01, c.low * 0.01, c.close * 0.01)];
  }
}

double? _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

List<Candle> _sorted(List<Candle> c) => c..sort((a, b) => a.date.compareTo(b.date));

/// EODHD /api/eod (fmt=json): Liste mit date, open, high, low, close.
List<Candle> parseEodhdEod(String body) {
  final j = jsonDecode(body);
  if (j is! List) throw SourceProblem('EODHD: unerwartete Antwort');
  final out = <Candle>[];
  for (final r in j.cast<Map<String, dynamic>>()) {
    final d = DateTime.tryParse('${r['date']}');
    final c = _d(r['close']);
    if (d == null || c == null) continue;
    out.add(Candle(DateTime.utc(d.year, d.month, d.day), _d(r['open']) ?? c, _d(r['high']) ?? c, _d(r['low']) ?? c, c));
  }
  return _sorted(out);
}

/// EODHD /api/search → Treffer.
List<SymbolHit> parseEodhdSearch(String body) {
  final j = jsonDecode(body);
  if (j is! List) return const [];
  return [
    for (final r in j.cast<Map<String, dynamic>>())
      if ('${r['Code'] ?? ''}'.isNotEmpty)
        SymbolHit(
          yahooSymbolFrom(providerEodhd, '${r['Code']}', '${r['Exchange'] ?? ''}'),
          '${r['Name'] ?? r['Code']}',
          '${r['Exchange'] ?? ''}${r['Country'] == null ? '' : ' · ${r['Country']}'}',
          '${r['Type'] ?? ''}'.toUpperCase().contains('ETF') ? 'ETF' : 'EQUITY',
          provider: providerEodhd,
          providerSymbol: '${r['Code']}.${r['Exchange'] ?? 'US'}',
          currency: '${r['Currency'] ?? ''}',
        ),
  ];
}

/// Alpha Vantage meldet Grenzen und Fehler mit HTTP 200 im Text.
void checkAlphaMessage(Map<String, dynamic> j) {
  final info = '${j['Note'] ?? j['Information'] ?? ''}';
  if (info.isNotEmpty) {
    final l = info.toLowerCase();
    if (l.contains('rate limit') || l.contains('per day') || l.contains('frequency') || l.contains('requests per')) {
      throw RateLimitHint(info);
    }
    if (l.contains('premium')) throw PremiumOnly(info);
    if (l.contains('apikey') || l.contains('api key')) throw SourceProblem('Alpha Vantage: Schlüssel ungültig oder fehlt');
    throw SourceProblem('Alpha Vantage: $info');
  }
  final err = j['Error Message'];
  if (err != null) throw SourceProblem('Alpha Vantage: Symbol unbekannt oder Anfrage ungültig');
}

class RateLimitHint implements Exception {
  final String text;
  RateLimitHint(this.text);
  @override
  String toString() => text;
}

class PremiumOnly implements Exception {
  final String text;
  PremiumOnly(this.text);
  @override
  String toString() => text;
}

/// Alpha Vantage TIME_SERIES_DAILY.
List<Candle> parseAlphaDaily(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  checkAlphaMessage(j);
  final ts = j['Time Series (Daily)'] as Map<String, dynamic>?;
  if (ts == null) throw SourceProblem('Alpha Vantage: keine Kursreihe in der Antwort');
  final out = <Candle>[];
  for (final e in ts.entries) {
    final d = DateTime.tryParse(e.key);
    final r = e.value as Map<String, dynamic>;
    final c = _d(r['4. close']);
    if (d == null || c == null) continue;
    out.add(Candle(DateTime.utc(d.year, d.month, d.day), _d(r['1. open']) ?? c, _d(r['2. high']) ?? c, _d(r['3. low']) ?? c, c));
  }
  return _sorted(out);
}

/// Alpha Vantage SYMBOL_SEARCH.
List<SymbolHit> parseAlphaSearch(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  checkAlphaMessage(j);
  return [
    for (final r in ((j['bestMatches'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>())
      SymbolHit(
        yahooSymbolFrom(providerAlpha, '${r['1. symbol']}', ''),
        '${r['2. name'] ?? r['1. symbol']}',
        '${r['4. region'] ?? ''}',
        '${r['3. type'] ?? ''}'.toUpperCase().contains('ETF') ? 'ETF' : 'EQUITY',
        provider: providerAlpha,
        providerSymbol: '${r['1. symbol']}',
        currency: '${r['8. currency'] ?? ''}',
      ),
  ];
}

/// Twelve Data: Fehler kommen als {"status":"error","code":…,"message":…}.
void checkTwelve(Map<String, dynamic> j) {
  if (j['status'] != 'error') return;
  final code = (j['code'] as num?)?.toInt() ?? 0;
  final msg = '${j['message'] ?? ''}';
  if (code == 429) throw RateLimitHint(msg);
  if (code == 401) throw SourceProblem('Twelve Data: Schlüssel ungültig oder fehlt');
  if (code == 403) throw SourceProblem('Twelve Data: mit dem kostenlosen Zugang nicht verfügbar (nur US-Börsen)');
  if (code == 404 || code == 400) throw SourceProblem('Twelve Data: Symbol unbekannt');
  throw SourceProblem('Twelve Data: ${msg.isEmpty ? 'Fehler $code' : msg}');
}

/// Twelve Data /time_series → (Währung, Kerzen).
(String, List<Candle>) parseTwelveSeries(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  checkTwelve(j);
  final cur = '${(j['meta'] as Map<String, dynamic>?)?['currency'] ?? 'USD'}';
  final out = <Candle>[];
  for (final r in ((j['values'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>()) {
    final d = DateTime.tryParse('${r['datetime']}');
    final c = _d(r['close']);
    if (d == null || c == null) continue;
    out.add(Candle(DateTime.utc(d.year, d.month, d.day), _d(r['open']) ?? c, _d(r['high']) ?? c, _d(r['low']) ?? c, c));
  }
  return (cur, _sorted(out));
}

/// Twelve Data /symbol_search.
List<SymbolHit> parseTwelveSearch(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  checkTwelve(j);
  return [
    for (final r in ((j['data'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>())
      SymbolHit(
        yahooSymbolFrom(providerTwelve, '${r['symbol']}', '${r['exchange'] ?? ''}'),
        '${r['instrument_name'] ?? r['symbol']}',
        '${r['exchange'] ?? ''}${r['country'] == null ? '' : ' · ${r['country']}'}',
        '${r['instrument_type'] ?? ''}'.toUpperCase().contains('ETF') ? 'ETF' : 'EQUITY',
        provider: providerTwelve,
        providerSymbol: (twelveExchanges.containsValue('${r['exchange']}') && '${r['exchange']}'.isNotEmpty)
            ? '${r['symbol']}:${r['exchange']}'
            : '${r['symbol']}',
        currency: '${r['currency'] ?? ''}',
      ),
  ];
}

// ====================================================================== Abrufe

typedef HttpGet = Future<http.Response> Function(Uri uri, Map<String, String> headers);

/// Abrufe der Anbieter mit eigenem Schlüssel (Yahoo und EZB laufen weiter über [PriceProvider]).
class MarketData {
  final HttpGet get;
  final RateGate gate;
  MarketData(this.get, this.gate);

  static const _headers = {'User-Agent': 'HeimTicker (Open-Source-Portfolio-App)', 'Accept': 'application/json'};

  Future<String> _call(ProviderMeta m, Uri uri) async {
    await gate.before(m);
    final http.Response res;
    try {
      res = await get(uri, _headers);
    } catch (e) {
      gate.after(m, limited: false, error: '$e');
      throw SourceProblem('${m.name}: ${redactSecrets('$e')}');
    }
    if (res.statusCode == 429) {
      gate.after(m, limited: true, retryAfter: res.headers['retry-after']);
      throw RateLimited(m.id, gate.stateOf(m.id).blockedUntil!, 'Abrufgrenze erreicht');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      gate.after(m, limited: false, error: 'HTTP ${res.statusCode}');
      throw SourceProblem('${m.name}: Zugriff abgelehnt (HTTP ${res.statusCode}) – Schlüssel prüfen');
    }
    if (res.statusCode == 402) {
      gate.after(m, limited: false, error: 'HTTP 402');
      throw SourceProblem('${m.name}: mit diesem Zugang nicht verfügbar oder Kontingent aufgebraucht (HTTP 402)');
    }
    if (res.statusCode == 404) {
      gate.after(m, limited: false, error: 'HTTP 404');
      throw SourceProblem('${m.name}: Symbol unbekannt (HTTP 404)');
    }
    if (res.statusCode != 200) {
      gate.after(m, limited: false, error: 'HTTP ${res.statusCode}');
      throw SourceProblem('${m.name}: HTTP ${res.statusCode}');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  /// Antworten mit HTTP 200, die eine Grenze melden (Alpha Vantage, Twelve Data), wie 429 behandeln.
  T _guard<T>(ProviderMeta m, T Function() parse) {
    try {
      final r = parse();
      gate.after(m, limited: false);
      return r;
    } on RateLimitHint {
      gate.after(m, limited: true);
      throw RateLimited(m.id, gate.stateOf(m.id).blockedUntil!, 'Abrufgrenze erreicht');
    } on SourceProblem catch (e) {
      gate.after(m, limited: false, error: e.message);
      rethrow;
    }
  }

  void _needKey(ProviderMeta m, String key) {
    if (m.keyMode == KeyMode.required && key.trim().isEmpty) {
      throw SourceProblem('${m.name}: kein API-Schlüssel eingetragen (Einstellungen › Datenquellen)');
    }
  }

  /// Tageskerzen der letzten [years] Jahre.
  Future<ProviderSeries> history(String providerId, String symbol, String key, {String fallbackCurrency = 'USD', int years = 10}) async {
    final m = providerById(providerId)!;
    _needKey(m, key);
    final from = DateTime.now().toUtc().subtract(Duration(days: 366 * years));
    switch (providerId) {
      case providerEodhd:
        final body = await _call(
            m,
            Uri.https('eodhd.com', '/api/eod/$symbol',
                {'api_token': key, 'fmt': 'json', 'period': 'd', 'from': isoDay(from)}));
        final c = _guard(m, () => parseEodhdEod(body));
        return ProviderSeries(currencyForProviderSymbol(m.id, symbol, fallbackCurrency), c);
      case providerAlpha:
        final q = {'function': 'TIME_SERIES_DAILY', 'symbol': symbol, 'outputsize': 'full', 'apikey': key};
        final body = await _call(m, Uri.https('www.alphavantage.co', '/query', q));
        try {
          final c = _guard(m, () => parseAlphaDaily(body));
          return ProviderSeries(currencyForProviderSymbol(m.id, symbol, fallbackCurrency), c);
        } on PremiumOnly {
          // kostenloser Zugang: nur die letzten 100 Tage
          final body2 = await _call(m, Uri.https('www.alphavantage.co', '/query', {...q, 'outputsize': 'compact'}));
          final c = _guard(m, () => parseAlphaDaily(body2));
          return ProviderSeries(currencyForProviderSymbol(m.id, symbol, fallbackCurrency), c,
              'nur die letzten 100 Handelstage (kostenloser Zugang)');
        }
      case providerTwelve:
        final i = symbol.indexOf(':');
        final q = {
          'symbol': i < 0 ? symbol : symbol.substring(0, i),
          if (i >= 0) 'exchange': symbol.substring(i + 1),
          'interval': '1day',
          'outputsize': '5000',
          'apikey': key,
        };
        final body = await _call(m, Uri.https('api.twelvedata.com', '/time_series', q));
        final (cur, c) = _guard(m, () => parseTwelveSeries(body));
        return ProviderSeries(cur.isEmpty ? fallbackCurrency : cur, c);
    }
    throw SourceProblem('${m.name} liefert keine Kursreihen');
  }

  Future<List<SymbolHit>> search(String providerId, String query, String key) async {
    final m = providerById(providerId)!;
    final q = query.trim();
    if (q.isEmpty) return const [];
    switch (providerId) {
      case providerEodhd:
        _needKey(m, key);
        final body = await _call(m, Uri.https('eodhd.com', '/api/search/$q', {'api_token': key, 'fmt': 'json', 'limit': '15'}));
        return _guard(m, () => parseEodhdSearch(body));
      case providerAlpha:
        _needKey(m, key);
        final body = await _call(m, Uri.https('www.alphavantage.co', '/query', {'function': 'SYMBOL_SEARCH', 'keywords': q, 'apikey': key}));
        return _guard(m, () => parseAlphaSearch(body));
      case providerTwelve:
        final body = await _call(
            m, Uri.https('api.twelvedata.com', '/symbol_search', {'symbol': q, 'outputsize': '15', if (key.isNotEmpty) 'apikey': key}));
        return _guard(m, () => parseTwelveSearch(body));
    }
    throw SourceProblem('${m.name} bietet keine Suche');
  }

  /// „Verbindung testen“: kleine Anfrage, die den Schlüssel prüft. Liefert eine Meldung für den Nutzer.
  Future<String> test(String providerId, String key) async {
    final m = providerById(providerId)!;
    _needKey(m, key);
    switch (providerId) {
      case providerEodhd:
        final body = await _call(m, Uri.https('eodhd.com', '/api/user', {'api_token': key, 'fmt': 'json'}));
        return _guard(m, () {
          final j = jsonDecode(body);
          if (j is! Map<String, dynamic>) throw SourceProblem('EODHD: unerwartete Antwort');
          return 'Verbindung in Ordnung · heute ${j['apiRequests'] ?? '?'} von ${j['dailyRateLimit'] ?? '?'} Abrufen genutzt';
        });
      case providerAlpha:
        final body = await _call(m, Uri.https('www.alphavantage.co', '/query', {'function': 'GLOBAL_QUOTE', 'symbol': 'IBM', 'apikey': key}));
        return _guard(m, () {
          final j = jsonDecode(body) as Map<String, dynamic>;
          checkAlphaMessage(j);
          if (j['Global Quote'] == null) throw SourceProblem('Alpha Vantage: unerwartete Antwort');
          return 'Verbindung in Ordnung';
        });
      case providerTwelve:
        final body = await _call(m, Uri.https('api.twelvedata.com', '/api_usage', {'apikey': key}));
        return _guard(m, () {
          final j = jsonDecode(body) as Map<String, dynamic>;
          checkTwelve(j);
          return 'Verbindung in Ordnung · heute ${j['daily_usage'] ?? j['current_usage'] ?? '?'} von '
              '${j['plan_daily_limit'] ?? j['plan_limit'] ?? '?'} genutzt';
        });
    }
    throw SourceProblem('Für ${m.name} gibt es keinen Verbindungstest');
  }
}

/// Nur für dieselbe Quelle, Börsennotierung und Währung. Der zweite Bestand hat Vorrang.
List<PricePoint> mergeDailyPrices(List<PricePoint> first, List<PricePoint> second) {
  final byDay = <DateTime, double>{
    for (final p in first) day(p.date): p.value,
    for (final p in second) day(p.date): p.value,
  };
  return [for (final e in byDay.entries) PricePoint(e.key, e.value)]..sort((a, b) => a.date.compareTo(b.date));
}

/// Kursabdeckung getrennt von Buchungen ausweisen. Ohne Börsenkalender lassen
/// sich Feiertage nicht von fehlenden Handelstagen unterscheiden.
String historyCoverage(List<PricePoint> online, DateTime? firstBuy) {
  final parts = <String>[
    if (firstBuy != null) 'Erstkauf: ${deDay(firstBuy)}',
    online.isEmpty ? 'Keine Onlinekurse' : 'Onlinekurse: ${deDay(online.first.date)} bis ${deDay(online.last.date)}',
    if (firstBuy != null && (online.isEmpty || firstBuy.isBefore(online.first.date)))
      'Kurslücke: kein Onlinekurs zum Erstkauf',
  ];
  var gaps = 0;
  for (var i = 1; i < online.length; i++) {
    final prev = online[i - 1].date;
    final step = prev.weekday == DateTime.friday ? 3 : (prev.weekday == DateTime.saturday ? 2 : 1);
    if (daysBetween(prev, online[i].date) > step) gaps++;
  }
  if (gaps > 0) parts.add('Mögliche Kurslücken: $gaps (auch Feiertage oder Monatsdaten)');
  return parts.join(' · ');
}

/// Quelle und Abrufzeit einer Kursreihe (für die Detailansicht).
class SeriesInfo {
  final String provider;
  final String symbol;
  final String currency;
  final DateTime fetchedAt;
  final String note;
  const SeriesInfo(this.provider, this.symbol, this.currency, this.fetchedAt, [this.note = '']);

  bool matchesYahoo(String ticker, String unit) =>
      provider == providerYahoo && symbol.trim().toUpperCase() == ticker.trim().toUpperCase() && currency == unit;

  Map<String, dynamic> toJson() => {
        'provider': provider,
        'symbol': symbol,
        'currency': currency,
        'fetchedAt': fetchedAt.toIso8601String(),
        if (note.isNotEmpty) 'note': note,
      };
  static SeriesInfo? fromJson(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    final t = DateTime.tryParse(j['fetchedAt'] as String? ?? '');
    if (t == null) return null;
    return SeriesInfo(j['provider'] as String? ?? '', j['symbol'] as String? ?? '', j['currency'] as String? ?? '', t,
        j['note'] as String? ?? '');
  }

  /// z. B. „Yahoo Finance · NVDA (USD, mit EZB-Kurs in EUR) · 13.12.2026 09:41“
  String get label {
    final name = providerById(provider)?.name ?? provider;
    final cur = currency.isEmpty || currency == 'EUR' ? '' : ' ($currency, mit EZB-Kurs in EUR umgerechnet)';
    return '$name · $symbol$cur · ${deDay(fetchedAt)} ${_hm(fetchedAt)}${note.isEmpty ? '' : ' · $note'}';
  }
}
