// Nachrichten zu Portfolio und Favoriten (ab 0.3.0).
// Gespeichert werden nur Schlagzeile, Quelle, Zeit, Link und ggf. Kurztext/Stimmungswert –
// der Artikel selbst wird im Browser gelesen (Nutzungsrechte der Anbieter).
// Spiegel der reinen Funktionen: reference/hometicker_core.py (parse_feed, news_key, is_adhoc).

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'security.dart';
import 'providers.dart';

class NewsItem {
  final String id; // news_key(Titel)
  String title;
  String link;
  String source; // Herausgeber, z. B. "Reuters" oder "EQS News"
  Set<String> providers; // YAHOO, EQS, GOOGLE, FINNHUB, ALPHAVANTAGE
  DateTime published; // UTC
  Set<String> instrumentIds;
  bool adhoc;
  double? sentiment; // -1 .. +1 (nur Alpha Vantage)
  String summary;

  NewsItem({
    required this.id,
    required this.title,
    required this.link,
    required this.source,
    required this.providers,
    required this.published,
    required this.instrumentIds,
    this.adhoc = false,
    this.sentiment,
    this.summary = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'link': link,
        'source': source,
        'providers': providers.toList(),
        'published': published.toIso8601String(),
        'instrumentIds': instrumentIds.toList(),
        'adhoc': adhoc,
        'sentiment': sentiment,
        'summary': summary,
      };

  static NewsItem fromJson(Map<String, dynamic> j) => NewsItem(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        link: j['link'] as String? ?? '',
        source: j['source'] as String? ?? '',
        providers: ((j['providers'] as List<dynamic>?) ?? []).cast<String>().toSet(),
        published: DateTime.tryParse(j['published'] as String? ?? '')?.toUtc() ?? DateTime.utc(1970),
        instrumentIds: ((j['instrumentIds'] as List<dynamic>?) ?? []).cast<String>().toSet(),
        adhoc: j['adhoc'] as bool? ?? false,
        sentiment: (j['sentiment'] as num?)?.toDouble(),
        summary: j['summary'] as String? ?? '',
      );
}

/// Eintrag eines RSS-/Atom-Feeds vor der Zuordnung.
class FeedEntry {
  final String title, link, source, summary;
  final DateTime? published;
  const FeedEntry(this.title, this.link, this.source, this.summary, this.published);
}

// ------------------------------------------------------------ reine Funktionen

/// Schlüssel für Dubletten: dieselbe Meldung von Yahoo und Google wird nur einmal gezeigt.
String newsKey(String title) {
  final t = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '');
  return t.length > 80 ? t.substring(0, 80) : t;
}

final _adhocRe = RegExp(r'ad[\s-]?hoc|insiderinformation|inside information|art\.? 17 mar', caseSensitive: false);

bool isAdhoc(String title, String source) => _adhocRe.hasMatch(title) || _adhocRe.hasMatch(source);

String _decode(String s) {
  var t = s.trim();
  final cdata = RegExp(r'^<!\[CDATA\[([\s\S]*?)\]\]>$').firstMatch(t);
  if (cdata != null) t = cdata.group(1)!;
  t = t.replaceAll(RegExp(r'<[^>]+>'), ' ');
  t = t
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ');
  t = t.replaceAllMapped(RegExp(r'&#(\d+);'), (m) => charFromCode(m.group(1)!));
  t = t.replaceAllMapped(
      RegExp(r'&#x([0-9a-fA-F]+);'), (m) => charFromCode(m.group(1)!, radix: 16));
  t = t.replaceAll('&amp;', '&');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _tag(String block, String name) {
  final m = RegExp('<$name(?:\\s[^>]*)?>([\\s\\S]*?)</$name>', caseSensitive: false).firstMatch(block);
  return m == null ? null : _decode(m.group(1)!);
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// RFC-822-Datum (RSS) oder ISO-8601 (Atom) nach UTC; null, wenn unlesbar.
DateTime? parseFeedDate(String? s) {
  if (s == null || s.trim().isEmpty) return null;
  final iso = DateTime.tryParse(s.trim());
  if (iso != null) return iso.toUtc();
  final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?')
      .firstMatch(s);
  if (m == null) return null;
  final mon = _months[m.group(2)!.toLowerCase()];
  if (mon == null) return null;
  var d = DateTime.utc(int.parse(m.group(3)!), mon, int.parse(m.group(1)!), int.parse(m.group(4)!),
      int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'));
  final z = m.group(7);
  if (z != null && (z.startsWith('+') || z.startsWith('-'))) {
    final sign = z.startsWith('-') ? -1 : 1;
    final mins = int.parse(z.substring(1, 3)) * 60 + int.parse(z.substring(3, 5));
    d = d.subtract(Duration(minutes: sign * mins));
  } else if (z != null) {
    const zones = {'EST': -5, 'EDT': -4, 'CST': -6, 'CDT': -5, 'PST': -8, 'PDT': -7, 'CET': 1, 'CEST': 2};
    final h = zones[z];
    if (h != null) d = d.subtract(Duration(hours: h));
  }
  return d;
}

/// Liest RSS 2.0 (<item>) und Atom (<entry>) ohne XML-Bibliothek.
List<FeedEntry> parseFeed(String xml) {
  final out = <FeedEntry>[];
  final blocks = RegExp(r'<(item|entry)(?:\s[^>]*)?>([\s\S]*?)</\1>', caseSensitive: false).allMatches(xml);
  for (final b in blocks) {
    final block = b.group(2)!;
    final title = _tag(block, 'title') ?? '';
    var link = _tag(block, 'link') ?? '';
    if (link.isEmpty) {
      final href = RegExp(r'''<link[^>]*href=["']([^"']+)["']''', caseSensitive: false).firstMatch(block);
      if (href != null) link = href.group(1)!.replaceAll('&amp;', '&');
    }
    final source = _tag(block, 'source') ?? '';
    final summary = _tag(block, 'description') ?? _tag(block, 'summary') ?? '';
    final date = parseFeedDate(_tag(block, 'pubDate') ?? _tag(block, 'published') ?? _tag(block, 'updated'));
    if (title.isEmpty || link.isEmpty) continue;
    out.add(FeedEntry(title, link, source, summary, date));
  }
  return out;
}

/// Google-News-Titel enden mit " - Quelle"; das Suffix wird entfernt, wenn es der Quelle entspricht.
String stripSourceSuffix(String title, String source) {
  if (source.isEmpty) return title;
  final suffix = ' - $source';
  return title.endsWith(suffix) ? title.substring(0, title.length - suffix.length).trim() : title;
}

/// Kurztext für Google: höchstens 300 Zeichen, Google liefert oft nur den Titel erneut.
String _short(String s, String title) {
  if (s.isEmpty || (title.isNotEmpty && s.startsWith(title))) return '';
  return s.length > 300 ? '${s.substring(0, 297)}…' : s;
}

/// Führt neue Meldungen in den Bestand ein (Dubletten über den Titel), entfernt alte.
List<NewsItem> mergeNews(List<NewsItem> existing, List<NewsItem> incoming, {int keepDays = 30, DateTime? now}) {
  final map = {for (final n in existing) n.id: n};
  for (final n in incoming) {
    final old = map[n.id];
    if (old == null) {
      map[n.id] = n;
      continue;
    }
    old.instrumentIds.addAll(n.instrumentIds);
    old.providers.addAll(n.providers);
    old.adhoc = old.adhoc || n.adhoc;
    old.sentiment ??= n.sentiment;
    if (old.summary.isEmpty) old.summary = n.summary;
    if (n.published.isBefore(old.published) && n.published.year > 1970) old.published = n.published;
  }
  final limit = (now ?? DateTime.now().toUtc()).subtract(Duration(days: keepDays));
  final out = map.values.where((n) => n.published.isAfter(limit)).toList()
    ..sort((a, b) => b.published.compareTo(a.published));
  return out;
}

/// Standard-Suchbegriff einer Position für Google/EQS.
String newsTermOf(Instrument i) {
  if (i.newsTerm.trim().isNotEmpty) return i.newsTerm.trim();
  if (i.valuation == 'METALL' || i.kind == 'EDELMETALL') {
    return const {'GOLD': 'Goldpreis', 'SILBER': 'Silberpreis', 'PLATIN': 'Platinpreis', 'PALLADIUM': 'Palladiumpreis', 'KUPFER': 'Kupferpreis'}[
            i.metal] ??
        i.name;
  }
  return '"${i.name}"';
}

/// Yahoo-Kürzel einer Position für Nachrichten (Metalle über die Terminkurse).
String newsSymbolOf(Instrument i) {
  if (i.symbol.trim().isNotEmpty) return i.symbol.trim();
  return metalSymbols[i.metal] ?? '';
}

// ------------------------------------------------------------ Symbole für den Online-Chart

const _tvExchanges = {
  'DE': 'XETR', 'F': 'FWB', 'SG': 'SWB', 'MU': 'MUN', 'DU': 'DUS', 'HM': 'HAM', 'BE': 'BER',
  'AS': 'EURONEXT', 'PA': 'EURONEXT', 'BR': 'EURONEXT', 'LS': 'EURONEXT', 'L': 'LSE', 'MI': 'MIL',
  'SW': 'SIX', 'VI': 'VIE', 'MC': 'BME', 'ST': 'OMXSTO', 'CO': 'OMXCOP', 'HE': 'OMXHEX', 'OL': 'OSL',
  'TO': 'TSX', 'T': 'TSE', 'HK': 'HKEX', 'AX': 'ASX',
};

const _tvSpecial = {
  'GC=F': 'COMEX:GC1!', 'SI=F': 'COMEX:SI1!', 'PL=F': 'NYMEX:PL1!', 'PA=F': 'NYMEX:PA1!', 'HG=F': 'COMEX:HG1!',
  '^GDAXI': 'XETR:DAX', '^GSPC': 'SP:SPX', '^STOXX': 'TVC:SXXP', '^NDX': 'NASDAQ:NDX', '^DJI': 'DJ:DJI',
};

/// Yahoo-Symbol -> Symbol des Online-Chart-Anbieters (Börse:Kürzel). US-Werte ohne Börsenpräfix.
String tradingViewSymbol(Instrument i) {
  if (i.tvSymbol.trim().isNotEmpty) return safeSymbol(i.tvSymbol);
  final y = safeSymbol(newsSymbolOf(i)).toUpperCase();
  if (y.isEmpty) return '';
  if (_tvSpecial.containsKey(y)) return _tvSpecial[y]!;
  final dot = y.lastIndexOf('.');
  if (dot > 0) {
    final ex = _tvExchanges[y.substring(dot + 1)];
    if (ex != null) return '$ex:${y.substring(0, dot).replaceAll('-', '.')}';
  }
  if (y.endsWith('-USD')) return 'COINBASE:${y.replaceAll('-', '')}';
  return y.replaceAll('-', '.');
}

String tradingViewUrl(String tvSymbol) => tvSymbol.isEmpty
    ? 'https://www.tradingview.com/'
    : 'https://www.tradingview.com/chart/?symbol=${Uri.encodeQueryComponent(tvSymbol)}';

/// HTML-Seite mit dem kostenlosen TradingView-Widget "Advanced Chart" (Hinweis auf TradingView bleibt sichtbar).
String tradingViewWidgetHtml(String tvSymbol, {bool dark = false}) {
  final cfg = jsonEncode({
    'autosize': true,
    'symbol': tvSymbol,
    'interval': 'D',
    'timezone': 'Europe/Berlin',
    'theme': dark ? 'dark' : 'light',
    'style': '1',
    'locale': 'de_DE',
    'allow_symbol_change': true,
    'studies': ['STD;RSI', 'STD;MACD'],
    'support_host': 'https://www.tradingview.com',
  });
  final cfgScript = jsonForScript(cfg);
  return '''<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;height:100%}.tradingview-widget-container{height:100%}</style></head><body>
<div class="tradingview-widget-container" style="height:100%;width:100%">
<div class="tradingview-widget-container__widget" style="height:calc(100% - 32px);width:100%"></div>
<div class="tradingview-widget-copyright"><a href="https://de.tradingview.com/" rel="noopener nofollow" target="_blank">Charts von TradingView</a></div>
<script type="text/javascript" src="https://s3.tradingview.com/external-embedding/embed-widget-advanced-chart.js" async>
$cfgScript
</script></div></body></html>''';
}

// ------------------------------------------------------------ Abruf

class NewsQuery {
  final String instrumentId;
  final String symbol; // Yahoo-Kürzel
  final String term; // Suchbegriff
  const NewsQuery(this.instrumentId, this.symbol, this.term);
}

class NewsProvider {
  final http.Client _client;
  NewsProvider([http.Client? client]) : _client = client ?? http.Client();

  static const _headers = {'User-Agent': 'Mozilla/5.0 (HeimTicker)', 'Accept': '*/*'};

  Future<String> _get(Uri uri) async {
    final http.Response res;
    try {
      res = await limitedGet(_client, uri, _headers, const Duration(seconds: 20));
    } catch (e) {
      // ab 0.7.1: Meldungen des HTTP-Pakets enthalten die Adresse samt API-Schlüssel – entfernen.
      throw Exception('${uri.host}: ${redactSecrets('$e')}');
    }
    if (res.statusCode != 200) throw Exception('${uri.host}: HTTP ${res.statusCode}');
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  NewsItem _fromEntry(FeedEntry e, String provider, String instrumentId, {String? fallbackSource}) {
    final source = e.source.isNotEmpty ? e.source : (fallbackSource ?? provider);
    final title = stripSourceSuffix(e.title, e.source);
    return NewsItem(
      id: newsKey(title),
      title: title,
      link: e.link,
      source: source,
      providers: {provider},
      published: e.published ?? DateTime.now().toUtc(),
      instrumentIds: {instrumentId},
      adhoc: isAdhoc(title, source),
      summary: _short(e.summary, title),
    );
  }

  /// Yahoo Finance: bis zu 20 Schlagzeilen je Kürzel (RSS).
  Future<List<NewsItem>> yahoo(NewsQuery q) async {
    if (q.symbol.isEmpty) return [];
    final uri = Uri.https('feeds.finance.yahoo.com', '/rss/2.0/headline',
        {'s': q.symbol, 'region': 'US', 'lang': 'en-US'});
    return [for (final e in parseFeed(await _get(uri))) _fromEntry(e, 'YAHOO', q.instrumentId, fallbackSource: 'Yahoo Finance')];
  }

  Uri _google(String query) => Uri.https('news.google.com', '/rss/search',
      {'q': query, 'hl': 'de', 'gl': 'DE', 'ceid': 'DE:de'});

  /// Google News (deutschsprachig), letzte 30 Tage.
  Future<List<NewsItem>> google(NewsQuery q) async {
    if (q.term.isEmpty) return [];
    final xml = await _get(_google('${q.term} when:30d'));
    return [for (final e in parseFeed(xml)) _fromEntry(e, 'GOOGLE', q.instrumentId)];
  }

  /// EQS News (Ad-hoc-/Pflichtmitteilungen) über die Google-News-Suche auf eqs-news.com.
  Future<List<NewsItem>> eqs(NewsQuery q) async {
    if (q.term.isEmpty) return [];
    final xml = await _get(_google('site:eqs-news.com ${q.term} when:90d'));
    return [for (final e in parseFeed(xml)) _fromEntry(e, 'EQS', q.instrumentId, fallbackSource: 'EQS News')];
  }

  /// Finnhub company-news (kostenloser Schlüssel; Schwerpunkt Nordamerika).
  Future<List<NewsItem>> finnhub(NewsQuery q, String key, {int days = 30}) async {
    if (q.symbol.isEmpty || key.isEmpty || q.symbol.contains('=') || q.symbol.startsWith('^')) return [];
    final now = DateTime.now().toUtc();
    final uri = Uri.https('finnhub.io', '/api/v1/company-news', {
      'symbol': q.symbol,
      'from': isoDay(now.subtract(Duration(days: days))),
      'to': isoDay(now),
      'token': key,
    });
    final j = jsonDecode(await _get(uri));
    if (j is! List) throw Exception('Finnhub: ${j is Map ? (j['error'] ?? 'unerwartete Antwort') : 'unerwartete Antwort'}');
    return [
      for (final e in j.cast<Map<String, dynamic>>())
        if ((e['headline'] as String? ?? '').isNotEmpty)
          NewsItem(
            id: newsKey(e['headline'] as String),
            title: e['headline'] as String,
            link: e['url'] as String? ?? '',
            source: e['source'] as String? ?? 'Finnhub',
            providers: {'FINNHUB'},
            published: DateTime.fromMillisecondsSinceEpoch(((e['datetime'] as num?) ?? 0).toInt() * 1000, isUtc: true),
            instrumentIds: {q.instrumentId},
            adhoc: isAdhoc(e['headline'] as String, ''),
            summary: _short(e['summary'] as String? ?? '', ''),
          )
    ];
  }

  /// Alpha Vantage NEWS_SENTIMENT (kostenloser Schlüssel, wenige Abrufe am Tag).
  Future<List<NewsItem>> alphaVantage(NewsQuery q, String key) async {
    if (q.symbol.isEmpty || key.isEmpty || q.symbol.contains('=') || q.symbol.startsWith('^')) return [];
    final ticker = q.symbol.split('.').first;
    final uri = Uri.https('www.alphavantage.co', '/query',
        {'function': 'NEWS_SENTIMENT', 'tickers': ticker, 'limit': '50', 'apikey': key});
    final j = jsonDecode(await _get(uri)) as Map<String, dynamic>;
    final feed = j['feed'] as List<dynamic>?;
    if (feed == null) throw Exception('Alpha Vantage: ${j['Information'] ?? j['Note'] ?? j['Error Message'] ?? 'keine Daten'}');
    final out = <NewsItem>[];
    for (final e in feed.cast<Map<String, dynamic>>()) {
      final title = e['title'] as String? ?? '';
      if (title.isEmpty) continue;
      double? score;
      for (final t in (e['ticker_sentiment'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) {
        if ((t['ticker'] as String?)?.toUpperCase() == ticker.toUpperCase()) {
          score = double.tryParse('${t['ticker_sentiment_score']}');
        }
      }
      score ??= double.tryParse('${e['overall_sentiment_score']}');
      out.add(NewsItem(
        id: newsKey(title),
        title: title,
        link: e['url'] as String? ?? '',
        source: e['source'] as String? ?? 'Alpha Vantage',
        providers: {'ALPHAVANTAGE'},
        published: parseAlphaDate(e['time_published'] as String?) ?? DateTime.now().toUtc(),
        instrumentIds: {q.instrumentId},
        adhoc: isAdhoc(title, ''),
        sentiment: score,
        summary: _short(e['summary'] as String? ?? '', ''),
      ));
    }
    return out;
  }
}

/// "20261118T101500" -> UTC
DateTime? parseAlphaDate(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?').firstMatch(s);
  if (m == null) return null;
  return DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!),
      int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'));
}

const sentimentLabels = ['stark negativ', 'eher negativ', 'neutral', 'eher positiv', 'stark positiv'];

/// Alpha-Vantage-Schwellen: ≤ −0,35 / ≤ −0,15 / < 0,15 / < 0,35 / darüber.
String sentimentLabel(double s) => s <= -0.35
    ? sentimentLabels[0]
    : s <= -0.15
        ? sentimentLabels[1]
        : s < 0.15
            ? sentimentLabels[2]
            : s < 0.35
                ? sentimentLabels[3]
                : sentimentLabels[4];
