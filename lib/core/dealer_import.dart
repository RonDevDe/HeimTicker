// Händlerseiten auslesen (ab 0.6.0): reine Funktionen ohne Netz, Spiegel in reference/hometicker_core.py.
//
// Die App lädt eine Händlerseite (vom Nutzer eingerichtet) nur auf Knopfdruck und zeigt die
// gefundenen Artikel zur Prüfung an; gespeichert wird erst nach Bestätigung.
// Reihenfolge: 1. strukturierte Produktdaten (JSON-LD), 2. Microdata, 3. Text „Artikel … Preis €“.

import 'dart:convert';
import 'dart:math' as math;

import 'security.dart';

class DealerOffer {
  final String name;
  final String metal; // GOLD, SILBER, PLATIN, PALLADIUM, KUPFER
  final double grams; // Feingewicht je Artikel
  final double? sell; // Händler verkauft
  final double? buy; // Händler kauft (wenn die Seite ihn zeigt)
  final String source; // JSONLD, MICRODATA, TEXT
  final String estimated; // ab 0.6.2: '' oder BUY/SELL = diese Seite aus dem Aufschlag geschätzt
  const DealerOffer(this.name, this.metal, this.grams, this.sell, this.buy, this.source, {this.estimated = ''});

  double? get sellPerGram => sell == null ? null : sell! / grams;
  double? get buyPerGram => buy == null ? null : buy! / grams;
}

const troyOunce = 31.1034768;

String detectMetal(String name) {
  final n = name.toLowerCase();
  if (RegExp(r'palladium').hasMatch(n)) return 'PALLADIUM';
  if (RegExp(r'platin').hasMatch(n)) return 'PLATIN';
  if (RegExp(r'silber|silver').hasMatch(n)) return 'SILBER';
  if (RegExp(r'kupfer|copper').hasMatch(n)) return 'KUPFER';
  if (RegExp(r'gold').hasMatch(n)) return 'GOLD';
  return '';
}

double? _num(String s) {
  s = s.trim();
  if (s.contains('/')) {
    final p = s.split('/');
    final a = double.tryParse(p[0].trim()), b = double.tryParse(p[1].trim());
    return a == null || b == null || b == 0 ? null : a / b;
  }
  return double.tryParse(s.replaceAll(',', '.'));
}

/// Feingewicht aus dem Artikelnamen: „1 g“, „2,5 Gramm“, „1/10 oz“, „1 Unze“, „1 kg“, „10 x 1 g“.
double? gramsFromName(String name) {
  final n = name.toLowerCase().replaceAll(' ', ' ');
  const nr = r'(\d+\s*/\s*\d+|\d+(?:[.,]\d+)?)';
  double mult = 1;
  final m0 = RegExp(r'(\d+)\s*[x×]\s*(?=\d)').firstMatch(n);
  if (m0 != null) mult = double.parse(m0.group(1)!);
  final kg = RegExp('$nr\\s*(?:kg|kilo(?:gramm)?)\\b').firstMatch(n);
  if (kg != null) return _mul(_num(kg.group(1)!), 1000 * mult);
  final oz = RegExp('$nr\\s*(?:oz|unzen?|ounces?|feinunzen?)\\b').firstMatch(n);
  if (oz != null) return _mul(_num(oz.group(1)!), troyOunce * mult);
  final g = RegExp('$nr\\s*(?:g|gr|gramm)\\b').firstMatch(n);
  if (g != null) return _mul(_num(g.group(1)!), mult);
  return null;
}

double? _mul(double? v, double f) => v == null || v <= 0 ? null : v * f;

/// Deutscher oder englischer Preis: „2.345,67 €“, „2345,67“, „2345.67“.
double? parsePrice(String s) {
  final m = RegExp(r'(\d{1,3}(?:[.\s ]\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)').firstMatch(s);
  if (m == null) return null;
  var t = m.group(1)!.replaceAll(RegExp(r'[\s ]'), '');
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  return double.tryParse(t);
}

bool _plausible(String metal, double grams, double price) {
  final pg = price / grams;
  return switch (metal) {
    'GOLD' => pg > 20 && pg < 1000,
    'SILBER' => pg > 0.1 && pg < 40,
    'KUPFER' => pg > 0.003 && pg < 2,
    _ => pg > 5 && pg < 500,
  };
}

DealerOffer? _offer(String name, double? sell, double? buy, String source) {
  name = _clean(name);
  final metal = detectMetal(name);
  final g = gramsFromName(name);
  if (metal.isEmpty || g == null) return null;
  if (sell != null && !_plausible(metal, g, sell)) sell = null;
  if (buy != null && !_plausible(metal, g, buy)) buy = null;
  if (sell == null && buy == null) return null;
  return DealerOffer(name, metal, g, sell, buy, source);
}

/// Preise eines Artikels nach Höhe ordnen (ab 0.8.1): Der höhere Preis ist immer „Händler verkauft“, der
/// niedrigere „Händler kauft“ – unabhängig davon, wie die Seite sie beschriftet („Kaufen“/„Verkaufen“ ist je
/// nach Shop aus Kunden- oder Händlersicht gemeint). Liegen alle Preise weniger als 1,5 % auseinander, sind es
/// Staffelpreise derselben Seite: dann entscheidet der Hinweis auf der Seite (Ankauf → kauft).
/// Mehr als 80 % Abstand ist keine Ankauf/Verkauf-Spanne mehr – dann ebenfalls nach Hinweis, aber nie verdreht.
({double? sell, double? buy}) orderPrices(List<double> sellHints, List<double> buyHints) {
  final all = [...sellHints, ...buyHints].where((p) => p > 0).toList();
  if (all.isEmpty) return (sell: null, buy: null);
  final hi = all.reduce(math.max), lo = all.reduce(math.min);
  final r = hi / lo;
  if (r >= 1.015 && r <= 1.8) return (sell: hi, buy: lo);
  double? s = sellHints.isEmpty ? null : sellHints.first;
  double? b = buyHints.isEmpty ? null : buyHints.first;
  if (s != null && b != null && b > s) (s, b) = (b, s);
  return (sell: s, buy: b);
}

/// Schlüssel für „derselbe Artikel“: Metall, Feingewicht und Name ohne Satz- und Leerzeichen.
String offerKey(DealerOffer o) =>
    '${o.metal}|${o.grams.toStringAsFixed(3)}|${o.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]'), '')}';

/// Angebote desselben Artikels zusammenführen (ab 0.8.1), z. B. Verkaufsseite und Ankaufseite eines Händlers
/// oder strukturierte Daten und sichtbarer Text: alle echten Preise werden nach Höhe geordnet.
List<DealerOffer> mergeOffers(List<DealerOffer> xs) {
  final groups = <String, List<DealerOffer>>{};
  for (final x in xs) {
    groups.putIfAbsent(offerKey(x), () => []).add(x);
  }
  return [
    for (final g in groups.values)
      () {
        if (g.length == 1) return g.first;
        final o = orderPrices([
          for (final x in g)
            if (x.sell != null && x.estimated != 'SELL') x.sell!
        ], [
          for (final x in g)
            if (x.buy != null && x.estimated != 'BUY') x.buy!
        ]);
        final f = g.first;
        return DealerOffer(f.name, f.metal, f.grams, o.sell, o.buy, {for (final x in g) x.source}.join('+'));
      }(),
  ];
}

String _clean(String s) => _decodeEntities(s).replaceAll(RegExp(r'\s+'), ' ').trim();

String _decodeEntities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&euro;', '€')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => charFromCode(m.group(1)!))
    .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => charFromCode(m.group(1)!, radix: 16));

// ------------------------------------------------------------------ 1. JSON-LD

List<DealerOffer> _fromJsonLd(String html) {
  final out = <DealerOffer>[];
  final re = RegExp(r'<script[^>]*application/ld\+json[^>]*>([\s\S]*?)</script>', caseSensitive: false);
  for (final m in re.allMatches(html)) {
    Object? data;
    try {
      data = jsonDecode(m.group(1)!.trim());
    } catch (_) {
      continue;
    }
    void walk(Object? o) {
      if (o is List) {
        for (final x in o) {
          walk(x);
        }
      } else if (o is Map) {
        final type = o['@type'];
        final isProduct = type == 'Product' || (type is List && type.contains('Product'));
        if (isProduct && o['name'] is String) {
          final price = _offerPrice(o['offers']);
          final x = _offer(o['name'] as String, price, null, 'JSONLD');
          if (x != null) out.add(x);
        }
        for (final k in ['@graph', 'itemListElement', 'item', 'mainEntity']) {
          if (o[k] != null) walk(o[k]);
        }
      }
    }

    walk(data);
  }
  return out;
}

double? _offerPrice(Object? offers) {
  if (offers is List) {
    for (final o in offers) {
      final p = _offerPrice(o);
      if (p != null) return p;
    }
    return null;
  }
  if (offers is Map) {
    for (final k in ['price', 'lowPrice']) {
      final v = offers[k];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v.replaceAll(',', '.')) ?? parsePrice(v);
    }
    final spec = offers['priceSpecification'];
    if (spec != null) return _offerPrice(spec);
  }
  return null;
}

// ------------------------------------------------------------------ 2. Microdata

List<DealerOffer> _fromMicrodata(String html) {
  final out = <DealerOffer>[];
  final parts = html.split(RegExp(r'itemtype="https?://schema\.org/Product"', caseSensitive: false));
  for (final block in parts.skip(1)) {
    final b = block.length > 6000 ? block.substring(0, 6000) : block;
    final name = RegExp(r'itemprop="name"[^>]*content="([^"]+)"').firstMatch(b)?.group(1) ??
        RegExp(r'itemprop="name"[^>]*>([^<]+)<').firstMatch(b)?.group(1);
    final price = RegExp(r'itemprop="price"[^>]*content="([^"]+)"').firstMatch(b)?.group(1) ??
        RegExp(r'itemprop="price"[^>]*>([^<]+)<').firstMatch(b)?.group(1);
    if (name == null || price == null) continue;
    final x = _offer(name, parsePrice(price), null, 'MICRODATA');
    if (x != null) out.add(x);
  }
  return out;
}

// ------------------------------------------------------------------ 3. Text

/// Seite als Textzeilen (Skripte und Stile entfernt, Blockelemente als Zeilenumbruch).
List<String> htmlLines(String html) {
  var s = html.replaceAll(RegExp(r'<(script|style|noscript)[\s\S]*?</\1>', caseSensitive: false), ' ');
  s = s.replaceAll(RegExp(r'<(br|/p|/div|/li|/tr|/td|/th|/h\d|/a|/span|/section|/article)[^>]*>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
  s = _decodeEntities(s);
  return [
    for (final l in s.split('\n'))
      if (l.replaceAll(RegExp(r'\s+'), ' ').trim() case final t when t.isNotEmpty) t,
  ];
}

/// Hinweis „der Händler kauft“ (Ankauf aus Kundensicht: „Sie verkaufen“, „an uns verkaufen“).
final _buyCtx = RegExp(r'ankauf|wir kaufen|rückkauf|sie verkaufen|an uns verkaufen|verkaufen sie');

final _priceRe = RegExp(r'(\d{1,3}(?:[.\s ]\d{3})*(?:,\d{2})|\d+,\d{2})\s*(?:€|eur)', caseSensitive: false);

List<DealerOffer> _fromText(String html) {
  final lines = htmlLines(html);
  final out = <DealerOffer>[];
  bool isName(String l) =>
      l.length >= 5 && l.length <= 140 && detectMetal(l).isNotEmpty && gramsFromName(l) != null && !_priceRe.hasMatch(l);
  for (var i = 0; i < lines.length; i++) {
    if (!isName(lines[i])) continue;
    // ab 0.8.1: alle Preise des Artikels sammeln (bis zur nächsten Artikelzeile) und nach Höhe ordnen
    final sells = <double>[], buys = <double>[];
    for (var k = i + 1; k < lines.length && k <= i + 12; k++) {
      final l = lines[k];
      if (isName(l)) break;
      final m = _priceRe.firstMatch(l);
      if (m == null) continue;
      final prev = k > i + 1 ? lines[k - 1].toLowerCase() : '';
      final buyCtx = _buyCtx.hasMatch(l.toLowerCase()) || _buyCtx.hasMatch(prev);
      final p = parsePrice(m.group(1)!);
      if (p == null) continue;
      (buyCtx ? buys : sells).add(p);
      if (sells.length + buys.length >= 6) break;
    }
    final o = orderPrices(sells, buys);
    final x = _offer(lines[i], o.sell, o.buy, 'TEXT');
    if (x != null) out.add(x);
  }
  return out;
}

/// Liest Artikel mit Metall, Feingewicht und Preisen aus einer Händlerseite.
/// Ab 0.8.1: Strukturierte Daten nennen meist nur einen Preis – der zweite Preis desselben Artikels wird aus
/// dem sichtbaren Text ergänzt, danach ordnet [mergeOffers] beide nach Höhe.
List<DealerOffer> parseDealerPage(String html) {
  var structured = _fromJsonLd(html);
  if (structured.isEmpty) structured = _fromMicrodata(html);
  final text = _fromText(html);
  if (structured.isEmpty) return _dedupe(text);
  final textKeys = {for (final t in text) offerKey(t): t};
  final extra = [
    for (final s in structured)
      if (textKeys[offerKey(s)] case final t?) t,
  ];
  return mergeOffers(_dedupe([...structured, ...extra]));
}

List<DealerOffer> _dedupe(List<DealerOffer> xs) {
  final seen = <String>{};
  return [
    for (final x in xs)
      if (seen.add('${x.name.toLowerCase()}|${x.sell}|${x.buy}')) x,
  ];
}

/// Vorauswahl: je Metall und Gewichtsklasse der günstigste Artikel (Barren vor Münzen).
Set<int> preselectOffers(List<DealerOffer> xs) {
  final best = <String, int>{};
  bool coin(String n) => RegExp(r'münze|muenze|maple|krügerrand|philharmoniker|eagle|känguru|britannia', caseSensitive: false).hasMatch(n);
  for (var i = 0; i < xs.length; i++) {
    final x = xs[i];
    final key = '${x.metal}|${x.grams.toStringAsFixed(2)}';
    final j = best[key];
    if (j == null) {
      best[key] = i;
      continue;
    }
    final y = xs[j];
    final xr = (coin(x.name) ? 1e9 : 0) + (x.sellPerGram ?? x.buyPerGram ?? 1e9);
    final yr = (coin(y.name) ? 1e9 : 0) + (y.sellPerGram ?? y.buyPerGram ?? 1e9);
    if (xr < yr) best[key] = i;
  }
  return best.values.toSet();
}

/// Ergänzt fehlende Preise (ab 0.6.2). [buyPage]: die Seite zeigt Ankaufspreise – gefundene Preise sind
/// „Händler kauft“. [markup]: Metall -> Aufschlag Verkauf über Ankauf (0,16 = Verkauf 16 % über Ankauf).
List<DealerOffer> completeOffers(List<DealerOffer> xs, double Function(String metal) markup, {bool buyPage = false}) => [
      for (final x in xs)
        () {
          var sell = x.sell, buy = x.buy;
          if (buyPage && buy == null) {
            buy = sell;
            sell = null;
          }
          // ab 0.8.1: nie verdreht – der höhere Preis ist „Händler verkauft“
          if (sell != null && buy != null && buy > sell) (sell, buy) = (buy, sell);
          final m = markup(x.metal);
          if (sell != null && buy == null) {
            return DealerOffer(x.name, x.metal, x.grams, sell, sell / (1 + m), x.source, estimated: 'BUY');
          }
          if (buy != null && sell == null) {
            return DealerOffer(x.name, x.metal, x.grams, buy * (1 + m), buy, x.source, estimated: 'SELL');
          }
          return DealerOffer(x.name, x.metal, x.grams, sell, buy, x.source);
        }(),
    ];
