// Händlerprofile als Datei (ab 0.11.0, B124/B125).
//
// Format „heimticker-haendlerprofil-1“ (JSON):
// {
//   "format": "heimticker-haendlerprofil-1",
//   "name": "Edelmetall-Musterhaus",            Pflicht, höchstens 80 Zeichen
//   "website": "https://example.com",            optional, nur https
//   "terms": "https://example.com/agb",          Link zu den Nutzungsbedingungen (empfohlen), nur https
//   "note": "…",                                 optional
//   "pages": [ {"name": "Gold – Barren", "url": "https://…", "metal": "GOLD", "buyPage": false} ],
//   "products": [ {"metal": "GOLD", "label": "1 oz Münze", "fineGrams": 31.1035} ]
// }
// Beispiele liegen nur im Quellcode unter examples/haendler/ und gehören nicht in die Pakete.

import 'dart:convert';

import 'models.dart';

const dealerProfileFormat = 'heimticker-haendlerprofil-1';
const maxDealerProfileBytes = 256 * 1024;

class DealerProfileError implements Exception {
  final String message;
  DealerProfileError(this.message);
  @override
  String toString() => message;
}

bool _https(String u) {
  final uri = Uri.tryParse(u.trim());
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

/// Profildatei lesen und prüfen. Das Profil ist danach aus ([DealerProfile.enabled] = false) und der Hinweis
/// auf die Händlerbedingungen noch nicht bestätigt.
DealerProfile parseDealerProfile(String text, String id) {
  if (text.length > maxDealerProfileBytes) throw DealerProfileError('Datei zu groß (höchstens 256 KB).');
  final dynamic j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    throw DealerProfileError('Keine gültige JSON-Datei.');
  }
  if (j is! Map<String, dynamic>) throw DealerProfileError('Unerwarteter Aufbau.');
  if (j['format'] != dealerProfileFormat) {
    throw DealerProfileError('Kein HeimTicker-Händlerprofil (erwartet: "format": "$dealerProfileFormat").');
  }
  final name = '${j['name'] ?? ''}'.trim();
  if (name.isEmpty || name.length > 80) throw DealerProfileError('Name fehlt oder ist länger als 80 Zeichen.');
  String link(String key) {
    final v = '${j[key] ?? ''}'.trim();
    if (v.isEmpty) return '';
    if (!_https(v)) throw DealerProfileError('„$key“ muss eine https-Adresse sein.');
    return v;
  }

  final website = link('website');
  final terms = link('terms');
  final pages = <DealerLink>[];
  for (final e in ((j['pages'] as List<dynamic>?) ?? []).take(50)) {
    if (e is! Map<String, dynamic>) continue;
    final url = '${e['url'] ?? ''}'.trim();
    if (!_https(url)) throw DealerProfileError('Seite „${e['name'] ?? url}“: nur https-Adressen sind erlaubt.');
    final metal = '${e['metal'] ?? ''}'.toUpperCase();
    if (metal.isNotEmpty && !metalLabels.containsKey(metal)) throw DealerProfileError('Unbekanntes Metall „$metal“.');
    final n = '${e['name'] ?? ''}'.trim();
    pages.add(DealerLink(n.isEmpty ? name : (n.length > 80 ? n.substring(0, 80) : n), url,
        buyPage: e['buyPage'] == true, metal: metal));
  }
  final products = <DealerProduct>[];
  for (final e in ((j['products'] as List<dynamic>?) ?? []).take(200)) {
    if (e is! Map<String, dynamic>) continue;
    final metal = '${e['metal'] ?? ''}'.toUpperCase();
    final g = (e['fineGrams'] as num?)?.toDouble() ?? 0;
    if (!metalLabels.containsKey(metal) || g <= 0 || g > 100000) {
      throw DealerProfileError('Produkt „${e['label'] ?? ''}“: Metall oder Feingewicht ungültig.');
    }
    final label = '${e['label'] ?? ''}'.trim();
    products.add(DealerProduct(metal, label.length > 80 ? label.substring(0, 80) : label, g));
  }
  if (pages.isEmpty && products.isEmpty) throw DealerProfileError('Das Profil enthält weder Seiten noch Produkte.');
  final note = '${j['note'] ?? ''}'.trim();
  return DealerProfile(
    id: id,
    name: name,
    website: website,
    terms: terms,
    note: note.length > 500 ? note.substring(0, 500) : note,
    origin: 'IMPORT',
    enabled: false,
    pages: pages,
    products: products,
  );
}

/// Profil als Datei (ohne Gerätezustand wie „eingeschaltet“ oder Bestätigungsdatum).
String exportDealerProfile(DealerProfile p) => const JsonEncoder.withIndent('  ').convert({
      'format': dealerProfileFormat,
      'name': p.name,
      'website': p.website,
      'terms': p.terms,
      'note': p.note,
      'pages': [
        for (final l in p.pages)
          {'name': l.name, 'url': l.url, if (l.metal.isNotEmpty) 'metal': l.metal, if (l.buyPage) 'buyPage': true}
      ],
      'products': [for (final x in p.products) x.toJson()],
    });

/// Leeres Muster zum Ausfüllen.
String dealerProfileTemplate() => const JsonEncoder.withIndent('  ').convert({
      'format': dealerProfileFormat,
      'name': '',
      'website': 'https://',
      'terms': 'https://',
      'note': '',
      'pages': [
        {'name': '', 'url': 'https://', 'metal': 'GOLD', 'buyPage': false}
      ],
      'products': [
        {'metal': 'GOLD', 'label': '', 'fineGrams': 31.1035}
      ],
    });
