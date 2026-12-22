// Kursabruf ohne Server (Version 1.0, Entscheidung E1): Yahoo Finance (nur private Nutzung)
// und EZB-Referenzkurse über Frankfurter. Alle Reihen werden in EUR umgerechnet.

import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'analysis.dart';
import 'engine.dart';
import 'models.dart';
import 'security.dart';

/// COMEX-Terminkurse, notiert in USD je Feinunze (nicht je Gramm, nicht je Kontrakt).
const metalSymbols = {'GOLD': 'GC=F', 'SILBER': 'SI=F', 'PLATIN': 'PL=F', 'PALLADIUM': 'PA=F', 'KUPFER': 'HG=F'};

/// Ersatzquelle Spotkurs in USD je Feinunze (ab 0.8.1), falls der Terminkurs ausfällt oder stehen bleibt –
/// z. B. wenn Yahoo zum Kontraktwechsel noch den auslaufenden Monat ohne Handel liefert.
const metalSpotSymbols = {'GOLD': 'XAUUSD=X', 'SILBER': 'XAGUSD=X', 'PLATIN': 'XPTUSD=X', 'PALLADIUM': 'XPDUSD=X'};

/// Reihe [primary] mit neueren Punkten aus [secondary] verlängern (ab 0.8.1). Die angehängten Punkte werden
/// auf das Niveau von [primary] am letzten gemeinsamen Tag skaliert, damit kein Sprung entsteht
/// (Termin- und Spotkurs unterscheiden sich um wenige Promille bis Prozent).
List<PricePoint> extendSeries(List<PricePoint> primary, List<PricePoint> secondary) {
  if (secondary.isEmpty) return primary;
  if (primary.isEmpty) return secondary;
  final last = primary.last.date;
  final after = secondary.where((p) => p.date.isAfter(last)).toList();
  if (after.isEmpty) return primary;
  final s = lastOnOrBefore(secondary, last);
  final k = s == null || s.value <= 0 ? 1.0 : primary.last.value / s.value;
  return [...primary, for (final p in after) PricePoint(p.date, p.value * k)];
}

/// true, wenn das Symbol ein Edelmetall-Terminkurs je Feinunze ist.
bool isOunceFuture(String symbol) => metalSymbols.containsValue(symbol.trim().toUpperCase());

/// Metall zu einem Terminkurs-Symbol (GC=F → GOLD), sonst ''.
String metalOfFuture(String symbol) {
  final s = symbol.trim().toUpperCase();
  for (final e in metalSymbols.entries) {
    if (e.value == s) return e.key;
  }
  return '';
}

/// Einheit des Terminkurses: „Feinunze“, bei Kupfer „Pfund“ (ab 0.6.1).
String futureUnitLabel(String symbol) => metalOfFuture(symbol) == 'KUPFER' ? 'Pfund' : 'Feinunze';

/// S9 (ab 0.9.0): Antwort schon beim Laden auf [max] Bytes begrenzen (Content-Length und laufende Zählung),
/// statt sie erst vollständig in den Speicher zu holen. [timeout] gilt für den Verbindungsaufbau und für jede
/// Pause zwischen zwei Datenblöcken.
Future<http.Response> limitedGet(http.Client client, Uri uri, Map<String, String> headers, Duration timeout,
    {int max = maxDownloadBytes}) async {
  final req = http.Request('GET', uri)..headers.addAll(headers);
  final res = await client.send(req).timeout(timeout);
  final tooBig = Exception('${uri.host}: Antwort zu groß (über ${max ~/ (1024 * 1024)} MB)');
  final len = res.contentLength;
  if (len != null && len > max) throw tooBig;
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in res.stream.timeout(timeout)) {
    bytes.add(chunk);
    if (bytes.length > max) throw tooBig; // beendet das Lesen, die Verbindung wird verworfen
  }
  return http.Response.bytes(bytes.takeBytes(), res.statusCode,
      headers: res.headers, request: res.request, reasonPhrase: res.reasonPhrase);
}

class RawSeries {
  final String currency;
  final List<PricePoint> points;
  RawSeries(this.currency, this.points);
}

class PriceProvider {
  final http.Client _client;
  PriceProvider([http.Client? client]) : _client = client ?? http.Client();

  static const _headers = {'User-Agent': 'Mozilla/5.0 (HeimTicker)', 'Accept': 'application/json'};

  /// Ab 0.11.0: optionaler Yahoo-Schlüssel (derzeit nicht nötig). Ist einer eingetragen, geht er als Kopfzeile
  /// „x-api-key“ nur an Yahoo – nie in Adressen, Protokolle oder Fehlermeldungen.
  String yahooKey = '';
  Map<String, String> get _yh => yahooKey.isEmpty ? _headers : {..._headers, 'x-api-key': yahooKey};

  /// Yahoo-Chart-API; interval '1d' oder '1mo', range z. B. '10y' oder 'max'.
  Future<RawSeries> yahoo(String symbol, {String interval = '1d', String range = '10y'}) async {
    // Kein Uri.encodeComponent: Uri.https kodiert den Pfad selbst. Doppelt kodiert wurde aus
    // "GC=F" sonst "GC%253DF" und Yahoo antwortete mit HTTP 404 (Fehler in 0.1.0).
    final uri = Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/${safeSymbol(symbol)}',
        {'interval': interval, 'range': range});
    final res = await limitedGet(_client, uri, _yh, const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw Exception('Yahoo $symbol: HTTP ${res.statusCode}');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final result = ((j['chart'] as Map<String, dynamic>)['result'] as List<dynamic>?)?.first
        as Map<String, dynamic>?;
    if (result == null) throw Exception('Yahoo $symbol: keine Daten');
    final meta = result['meta'] as Map<String, dynamic>? ?? {};
    if ('${meta['symbol']}'.toUpperCase() != symbol.trim().toUpperCase() ||
        (meta['dataGranularity'] != null && meta['dataGranularity'] != interval)) {
      throw Exception('Yahoo $symbol: Symbol oder Kursintervall stimmt nicht überein.');
    }
    var currency = (meta['currency'] as String?)?.trim() ?? '';
    if (currency != 'GBp' && !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('Yahoo $symbol: Handelswährung fehlt oder ist ungültig.');
    }
    final ts = (result['timestamp'] as List<dynamic>?) ?? [];
    final quotes = ((result['indicators'] as Map<String, dynamic>)['quote'] as List<dynamic>).first
        as Map<String, dynamic>;
    final closes = (quotes['close'] as List<dynamic>?) ?? [];
    var factor = 1.0;
    if (currency == 'GBp' || currency == 'GBX') {
      currency = 'GBP';
      factor = 0.01;
    }
    final pts = <DateTime, double>{};
    for (var i = 0; i < ts.length && i < closes.length; i++) {
      final c = closes[i];
      final stamp = ts[i];
      if (stamp is! int || c is! num || !c.isFinite || c <= 0) continue;
      final d = day(DateTime.fromMillisecondsSinceEpoch(stamp * 1000, isUtc: true));
      pts[d] = c.toDouble() * factor;
    }
    final list = pts.entries.map((e) => PricePoint(e.key, e.value)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return RawSeries(currency, list);
  }

  /// Ab 0.11.0: Rohantwort (Statuscode, Kopfzeilen) für die Anbieter mit eigenem Schlüssel, höchstens 8 MB.
  Future<http.Response> rawGet(Uri uri, Map<String, String> headers) {
    if (uri.scheme != 'https') throw Exception('Nur https-Adressen: ${uri.host}');
    return limitedGet(_client, uri, headers, const Duration(seconds: 45));
  }

  /// Text abrufen mit eigenen Kopfzeilen (SEC verlangt einen User-Agent mit Kontakt).
  Future<String> getText(Uri uri, Map<String, String> headers, {int max = maxDownloadBytes}) async {
    // ab 0.7.1: nur http/https (Händlerseiten sind frei eintragbar) und höchstens maxDownloadBytes.
    // ab 0.10.0: größere Grenze nur für SEC- und ESEF-Geschäftszahlen (largeDataHosts).
    if (uri.scheme != 'https' && uri.scheme != 'http') throw Exception('Nur http- und https-Adressen: $uri');
    if (max > maxDownloadBytes && !largeDataHosts.contains(uri.host)) max = maxDownloadBytes;
    final http.Response res;
    try {
      res = await limitedGet(_client, uri, headers, const Duration(seconds: 60), max: max);
    } catch (e) {
      throw Exception('${uri.host}: ${redactSecrets('$e')}');
    }
    if (res.statusCode != 200) {
      throw Exception('${uri.host}: HTTP ${res.statusCode}${res.statusCode == 403 ? ' (Zugriff verweigert – Kontakt-E-Mail prüfen)' : ''}');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  /// Ab 0.10.0: Datei laden (Geschäftsbericht als PDF), höchstens [largeDownloadBytes], nur https.
  Future<Uint8List> getBytes(Uri uri, Map<String, String> headers) async {
    if (uri.scheme != 'https') throw Exception('Nur https-Adressen: $uri');
    final res = await limitedGet(_client, uri, headers, const Duration(seconds: 90), max: largeDownloadBytes);
    if (res.statusCode != 200) throw Exception('${uri.host}: HTTP ${res.statusCode}');
    return res.bodyBytes;
  }

  /// Symbolsuche (ab 0.5.1) für „Neu suchen“ im Widget-Editor und in Listen.
  Future<List<SymbolHit>> yahooSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final uri = Uri.https('query2.finance.yahoo.com', '/v1/finance/search',
        {'q': q, 'quotesCount': '10', 'newsCount': '0', 'lang': 'de-DE', 'region': 'DE'});
    final res = await limitedGet(_client, uri, _yh, const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception('Yahoo-Suche: HTTP ${res.statusCode}');
    return parseYahooSearch(res.body);
  }

  /// Tageskerzen (Eröffnung, Hoch, Tief, Schluss) für die Analyse, in Handelswährung.
  /// Ab 0.10.0 auch Stundenkerzen ([interval] '60m', höchstens etwa 2 Jahre) – dann mit Uhrzeit (UTC).
  Future<(String, List<Candle>)> yahooOhlc(String symbol, {String range = '2y', String interval = '1d'}) async {
    final intraday = interval != '1d';
    final uri = Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/${safeSymbol(symbol)}',
        {'interval': interval, 'range': range});
    final res = await limitedGet(_client, uri, _yh, const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception('Yahoo $symbol: HTTP ${res.statusCode}');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final result = ((j['chart'] as Map<String, dynamic>)['result'] as List<dynamic>?)?.first
        as Map<String, dynamic>?;
    if (result == null) throw Exception('Yahoo $symbol: keine Daten');
    final meta = result['meta'] as Map<String, dynamic>? ?? {};
    var currency = (meta['currency'] as String?) ?? 'EUR';
    var factor = 1.0;
    if (currency == 'GBp' || currency == 'GBX') {
      currency = 'GBP';
      factor = 0.01;
    }
    final ts = (result['timestamp'] as List<dynamic>?) ?? [];
    final q = ((result['indicators'] as Map<String, dynamic>)['quote'] as List<dynamic>).first as Map<String, dynamic>;
    List<dynamic> col(String k) => (q[k] as List<dynamic>?) ?? const [];
    final o = col('open'), h = col('high'), l = col('low'), c = col('close');
    final out = <Candle>[];
    for (var i = 0; i < ts.length; i++) {
      if (i >= c.length || c[i] == null || i >= o.length || o[i] == null) continue;
      final close = (c[i] as num).toDouble() * factor, open = (o[i] as num).toDouble() * factor;
      final high = i < h.length && h[i] != null ? (h[i] as num).toDouble() * factor : max(open, close);
      final low = i < l.length && l[i] != null ? (l[i] as num).toDouble() * factor : min(open, close);
      final t = DateTime.fromMillisecondsSinceEpoch((ts[i] as num).toInt() * 1000, isUtc: true);
      out.add(Candle(intraday ? t : day(t), open, high, low, close));
    }
    return (currency, out);
  }

  /// Rechnet Kerzen in EUR um (EZB-Kurs des Tages).
  static List<Candle> candlesToEur(List<Candle> cs, List<PricePoint> fx) {
    if (fx.isEmpty) return cs;
    return [
      for (final c in cs)
        if ((lastOnOrBefore(fx, c.date) ?? fx.first).value case final r when r != 0)
          Candle(c.date, c.open / r, c.high / r, c.low / r, c.close / r)
    ];
  }

  /// Metallkurs (USD je Feinunze bzw. Pfund) mit Ersatzquelle (ab 0.8.1). Liefert die Reihe und die Quelle,
  /// z. B. „GC=F“ oder „GC=F, ab 01.12.2026 XAUUSD=X“.
  Future<(RawSeries, String)> metalLong(String metal, {DateTime? now}) async {
    final sym = metalSymbols[metal]!;
    final alt = metalSpotSymbols[metal];
    RawSeries? main;
    Object? err;
    try {
      main = await yahooLong(sym);
    } catch (e) {
      err = e;
    }
    final today = now ?? DateTime.now().toUtc();
    final stale = main == null || main.points.isEmpty || today.difference(main.points.last.date).inDays > 4;
    if (!stale || alt == null) {
      if (main == null) throw err ?? Exception('$sym: keine Daten');
      return (main, sym);
    }
    try {
      final spotRaw = await yahoo(alt, interval: '1d', range: main == null ? '10y' : '3mo');
      if (main == null || main.points.isEmpty) return (spotRaw, alt);
      final ext = extendSeries(main.points, spotRaw.points);
      if (ext.length == main.points.length) return (main, sym);
      return (RawSeries(main.currency, ext), '$sym, ab ${deDay(main.points.last.date.add(const Duration(days: 1)))} $alt');
    } catch (_) {
      if (main == null) throw err ?? Exception('$sym: keine Daten');
      return (main, sym);
    }
  }

  // Monatskerzen sind keine Schlusskurse des Tages, der als Zeitstempel dient.
  Future<RawSeries> yahooLong(String symbol) => yahoo(symbol, interval: '1d', range: 'max');

  /// EZB-Referenzkurse: 1 EUR = x [currency], ab 1999.
  Future<List<PricePoint>> ecb(String currency, {DateTime? from}) async {
    final start = isoDay(from ?? DateTime.utc(1999, 1, 4));
    final uri = Uri.https('api.frankfurter.dev', '/v1/$start..', {'base': 'EUR', 'symbols': currency});
    final res = await limitedGet(_client, uri, _headers, const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception('EZB-Kurse $currency: HTTP ${res.statusCode}');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    if (j['base'] != 'EUR') throw Exception('EZB-Kurse $currency: Bezugswährung EUR fehlt.');
    final rates = j['rates'] as Map<String, dynamic>? ?? {};
    final out = <PricePoint>[];
    rates.forEach((d, v) {
      final r = (v as Map<String, dynamic>)[currency];
      if (r != null) out.add(PricePoint(parseDay(d), (r as num).toDouble()));
    });
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  /// Rechnet eine Reihe in Fremdwährung in EUR um.
  static List<PricePoint> toEur(List<PricePoint> pts, List<PricePoint> fx) {
    final out = <PricePoint>[];
    for (final p in pts) {
      final r = lastOnOrBefore(fx, p.date);
      if (r == null || !r.value.isFinite || r.value <= 0) continue;
      final eur = p.value / r.value;
      if (eur.isFinite) out.add(PricePoint(p.date, eur));
    }
    return out;
  }
}

class SymbolHit {
  final String symbol, name, exchange, type;
  // ab 0.11.0: Treffer aus der Suche eines anderen Anbieters – [symbol] ist dann das daraus gebildete
  // Yahoo-Symbol, [providerSymbol] das Symbol beim Anbieter (wird je Wert als Zuordnung gespeichert).
  final String provider, providerSymbol, currency;
  const SymbolHit(this.symbol, this.name, this.exchange, this.type,
      {this.provider = 'YAHOO', this.providerSymbol = '', this.currency = ''});
}

/// Antwort der Yahoo-Suche → Treffer (nur Wertpapiere, keine Nachrichten).
List<SymbolHit> parseYahooSearch(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final out = <SymbolHit>[];
  for (final q in (j['quotes'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) {
    final sym = q['symbol'] as String?;
    if (sym == null || sym.isEmpty) continue;
    out.add(SymbolHit(
      sym,
      (q['longname'] ?? q['shortname'] ?? sym) as String,
      (q['exchDisp'] ?? q['exchange'] ?? '') as String,
      (q['quoteType'] ?? '') as String,
    ));
  }
  return out;
}

/// Art aus dem Yahoo-Typ (für neu angelegte Werte).
String kindFromQuoteType(String t) => switch (t.toUpperCase()) {
      'ETF' => 'ETF',
      'MUTUALFUND' => 'FONDS',
      'CRYPTOCURRENCY' => 'KRYPTO',
      'FUTURE' => 'ROHSTOFF',
      _ => 'AKTIE',
    };
