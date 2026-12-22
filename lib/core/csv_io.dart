// Standardisierte CSV-Formate (UTF-8 mit BOM, Semikolon, Dezimalkomma, Datum JJJJ-MM-TT).
// Aufbau beschrieben in docs/CSV-Formate.md; Spiegel von reference/hometicker_core.py.

import 'models.dart';
import 'security.dart';

const txHeader = [
  'datum', 'typ', 'position_id', 'name', 'art', 'isin', 'symbol', 'waehrung',
  'metall', 'feingewicht_g', 'bewertung', 'menge', 'preis', 'gebuehren', 'notiz', 'artikel',
  'herkunft', 'kategorie', // ab 0.5.1
  'beschaffung', 'als_stichtag' // ab 0.6.0
];
const dqHeader = [
  'datum', 'metall', 'artikel', 'feingewicht_g', 'ankauf', 'verkauf', 'haendler', 'position_id',
  'online_eur_g' // ab 0.6.0
];
const mpHeader = [
  'datum', 'position_id', 'preisart', 'preis', 'quelle',
  'feingewicht_g', 'artikel', 'online_eur_g' // ab 0.6.0
];
const histHeader = [
  'datum', 'position_id', 'name', 'menge', 'preis', 'wert', 'bewertungsart',
  'investiert', 'ertraege', 'gewinn', 'kaeufe', 'verkaeufe'
];

/// Erkennt anhand der Kopfzeile, welches HeimTicker-CSV-Format vorliegt (ab 0.2.1).
/// Rückgabe: STICHTAG, HAENDLER, BUCHUNGEN, VERLAUF oder UNBEKANNT.
String detectCsvKind(String text) {
  final lines = text.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'));
  final first = lines.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final cols = first.split(';').map((c) => c.trim().replaceAll('"', '').toLowerCase()).toSet();
  if (cols.contains('preisart') && cols.contains('preis')) return 'STICHTAG';
  if (cols.contains('metall') && (cols.contains('ankauf') || cols.contains('verkauf'))) return 'HAENDLER';
  if (cols.contains('typ') && cols.contains('menge')) return 'BUCHUNGEN';
  if (cols.contains('bewertungsart') && cols.contains('wert')) return 'VERLAUF';
  if (cols.contains('liste') && cols.contains('symbol')) return 'LISTEN';
  return 'UNBEKANNT';
}

const csvKindLabels = {
  'STICHTAG': 'Stichtagspreise (datum;position_id;preisart;preis;quelle)',
  'HAENDLER': 'Händlerkurse (datum;metall;artikel;feingewicht_g;ankauf;verkauf;haendler;position_id)',
  'BUCHUNGEN': 'Buchungen',
  'VERLAUF': 'Portfolioverlauf (Export, nicht importierbar)',
  'LISTEN': 'Listen (liste;name;symbol;art;isin;notiz)',
  'UNBEKANNT': 'unbekanntes Format',
};

String fmtCsvNum(double? x) {
  if (x == null) return '';
  var s = x.toString();
  if (s.contains('e') || s.contains('E')) {
    s = x.toStringAsFixed(10);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    s = s.replaceFirst(RegExp(r'\.$'), '');
  }
  if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
  return s.replaceAll('.', ',');
}

double parseCsvNum(String? s) {
  var t = (s ?? '').trim().replaceAll(' ', '');
  if (t.isEmpty) return 0;
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  return double.parse(t);
}

double _round(double v, int d) {
  final f = [1, 10, 100, 1000, 10000][d];
  return (v * f).roundToDouble() / f;
}

String _cell(String raw) {
  final v = csvSafeCell(raw); // ab 0.7.1: Schutz vor Formeln beim Öffnen in Excel/LibreOffice
  if (v.contains(';') || v.contains('"') || v.contains('\n') || v.contains('\r')) {
    return '"${v.replaceAll('"', '""')}"';
  }
  return v;
}

String writeCsv(List<String> header, List<List<String>> rows) {
  final b = StringBuffer('﻿');
  b.write(header.map(_cell).join(';'));
  b.write('\r\n');
  for (final r in rows) {
    b.write(r.map(_cell).join(';'));
    b.write('\r\n');
  }
  return b.toString();
}

/// Liest CSV (Semikolon oder Komma) in Zeilen-Maps mit kleingeschriebenen Spaltennamen.
List<Map<String, String>> readCsv(String text) {
  if (text.startsWith('﻿')) text = text.substring(1);
  final firstLine = text.split(RegExp(r'\r?\n')).first;
  final delim = ';'.allMatches(firstLine).length >= ','.allMatches(firstLine).length ? ';' : ',';
  final records = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == delim) {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      if (row.any((f) => f.trim().isNotEmpty)) records.add(row);
      row = <String>[];
    } else {
      field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    if (row.any((f) => f.trim().isNotEmpty)) records.add(row);
  }
  if (records.isEmpty) return [];
  final header = records.first.map((h) => h.trim().toLowerCase()).toList();
  return [
    for (final r in records.skip(1))
      {for (var i = 0; i < header.length; i++) header[i]: i < r.length ? csvUnprotect(r[i].trim()) : ''}
  ];
}

String exportTransactions(Map<String, Instrument> instruments, List<Txn> txs) {
  final sorted = [...txs]..sort((a, b) => a.date.compareTo(b.date));
  final rows = <List<String>>[];
  for (final t in sorted) {
    final i = instruments[t.instrumentId] ?? Instrument(id: t.instrumentId, name: t.instrumentId);
    final g = t.fineGrams > 0 ? t.fineGrams : i.fineGrams;
    rows.add([
      isoDay(t.date), t.type, i.id, i.name, i.kind, i.isin, i.symbol, i.currency, i.metal,
      g > 0 ? fmtCsvNum(g) : '', i.valuation,
      fmtCsvNum(t.quantity), fmtCsvNum(t.price), fmtCsvNum(t.fees), t.note, t.article,
      t.source, i.assetClass, i.procurement, t.asQuote ? '' : 'nein',
    ]);
  }
  return writeCsv(txHeader, rows);
}

class TxImport {
  final List<Txn> transactions;
  final List<Instrument> newInstruments;
  final List<String> errors;
  TxImport(this.transactions, this.newInstruments, this.errors);
}

/// Importiert eine Bestandsveränderungsliste; fehlende Positionen werden angelegt.
TxImport importTransactions(String text, Map<String, Instrument> known, String Function() newId) {
  final txs = <Txn>[];
  final created = <String, Instrument>{};
  final errors = <String>[];
  var line = 1;
  for (final r in readCsv(text)) {
    line++;
    try {
      String pick(String k) => r[k] ?? '';
      final iid = [pick('position_id'), pick('isin'), pick('symbol'), pick('name')]
          .firstWhere((s) => s.isNotEmpty, orElse: () => '');
      if (iid.isEmpty) throw const FormatException('keine Position angegeben');
      if (!known.containsKey(iid) && !created.containsKey(iid)) {
        final metal = pick('metall').toUpperCase();
        created[iid] = Instrument(
          id: iid,
          name: pick('name').isEmpty ? iid : pick('name'),
          kind: pick('art').isEmpty ? (metal.isEmpty ? 'AKTIE' : 'EDELMETALL') : pick('art').toUpperCase(),
          isin: pick('isin'),
          symbol: pick('symbol'),
          currency: pick('waehrung').isEmpty ? 'EUR' : pick('waehrung').toUpperCase(),
          metal: metal,
          fineGrams: parseCsvNum(pick('feingewicht_g')),
          valuation: pick('bewertung').isEmpty ? (metal.isEmpty ? 'KURS' : 'METALL') : pick('bewertung').toUpperCase(),
          assetClass: pick('kategorie'),
          procurement: pick('beschaffung').toUpperCase(),
        );
      }
      final typ = pick('typ').toUpperCase();
      if (!txnLabels.containsKey(typ)) throw FormatException('unbekannter Typ "$typ"');
      final metalPos = (known[iid] ?? created[iid])!.metal.isNotEmpty;
      txs.add(Txn(
        id: newId(),
        date: parseDay(pick('datum')),
        type: typ,
        instrumentId: iid,
        quantity: parseCsvNum(pick('menge')),
        price: parseCsvNum(pick('preis')),
        fees: parseCsvNum(pick('gebuehren')),
        note: pick('notiz'),
        article: pick('artikel'),
        fineGrams: metalPos ? parseCsvNum(pick('feingewicht_g')) : 0,
        source: pick('herkunft').isNotEmpty ? pick('herkunft') : pick('verkaeufer'),
        asQuote: !const {'nein', '0', 'false'}.contains(pick('als_stichtag').toLowerCase()),
      ));
    } catch (e) {
      errors.add('Zeile $line: $e');
    }
  }
  return TxImport(txs, created.values.toList(), errors);
}

String exportManualPrices(List<ManualPrice> prices) {
  final sorted = [...prices]..sort((a, b) => a.date.compareTo(b.date));
  return writeCsv(mpHeader, [
    for (final p in sorted)
      [
        isoDay(p.date), p.instrumentId, p.kind, fmtCsvNum(p.price), p.source,
        p.fineGrams > 0 ? fmtCsvNum(p.fineGrams) : '', p.article,
        (p.onlineEurPerGram ?? 0) > 0 ? fmtCsvNum(p.onlineEurPerGram) : '',
      ]
  ]);
}

List<ManualPrice> importManualPrices(String text, String Function() newId, List<String> errors) {
  final out = <ManualPrice>[];
  var line = 1;
  for (final r in readCsv(text)) {
    line++;
    try {
      final kind = (r['preisart'] ?? '').toUpperCase();
      if (!priceKindLabels.containsKey(kind)) throw FormatException('unbekannte Preisart "$kind"');
      out.add(ManualPrice(
        id: newId(),
        date: parseDay(r['datum'] ?? ''),
        instrumentId: r['position_id'] ?? '',
        kind: kind,
        price: parseCsvNum(r['preis']),
        source: r['quelle'] ?? '',
        fineGrams: parseCsvNum(r['feingewicht_g']),
        article: r['artikel'] ?? '',
        onlineEurPerGram: parseCsvNum(r['online_eur_g']) > 0 ? parseCsvNum(r['online_eur_g']) : null,
      ));
    } catch (e) {
      errors.add('Zeile $line: $e');
    }
  }
  return out;
}

String exportHistory(Map<String, Instrument> instruments, List<HistoryPoint> history) {
  final rows = <List<String>>[];
  for (final h in history) {
    for (final p in h.positions) {
      rows.add([
        isoDay(h.date), p.instrumentId, instruments[p.instrumentId]?.name ?? p.instrumentId,
        fmtCsvNum(p.quantity), fmtCsvNum(p.price == null ? null : _round(p.price!, 4)),
        fmtCsvNum(_round(p.value, 2)), p.method, '', '', '', '', '',
      ]);
    }
    rows.add([
      isoDay(h.date), 'GESAMT', 'Portfolio gesamt', '', '', fmtCsvNum(_round(h.value, 2)), '',
      fmtCsvNum(_round(h.invested, 2)), fmtCsvNum(_round(h.income, 2)), fmtCsvNum(_round(h.gain, 2)),
      fmtCsvNum(_round(h.bought, 2)), fmtCsvNum(_round(h.sold, 2)),
    ]);
  }
  return writeCsv(histHeader, rows);
}

String exportDealerQuotes(List<DealerQuote> quotes) {
  final sorted = [...quotes]..sort((a, b) => a.date.compareTo(b.date));
  return writeCsv(dqHeader, [
    for (final q in sorted)
      [
        isoDay(q.date), q.metal, q.article, fmtCsvNum(q.fineGrams),
        q.buy == null ? '' : fmtCsvNum(q.buy), q.sell == null ? '' : fmtCsvNum(q.sell),
        q.dealer, q.instrumentId, (q.onlineEurPerGram ?? 0) > 0 ? fmtCsvNum(q.onlineEurPerGram) : '',
      ]
  ]);
}

List<DealerQuote> importDealerQuotes(String text, String Function() newId, List<String> errors) {
  final out = <DealerQuote>[];
  var line = 1;
  for (final r in readCsv(text)) {
    line++;
    try {
      final metal = (r['metall'] ?? '').toUpperCase();
      if (!metalLabels.containsKey(metal)) throw FormatException('unbekanntes Metall "$metal"');
      final grams = parseCsvNum(r['feingewicht_g']);
      if (grams <= 0) throw const FormatException('Feingewicht fehlt');
      final buy = parseCsvNum(r['ankauf']), sell = parseCsvNum(r['verkauf']);
      if (buy <= 0 && sell <= 0) throw const FormatException('weder Ankauf noch Verkauf angegeben');
      out.add(DealerQuote(
        id: newId(),
        date: parseDay(r['datum'] ?? ''),
        metal: metal,
        article: r['artikel'] ?? '',
        fineGrams: grams,
        buy: buy > 0 ? buy : null,
        sell: sell > 0 ? sell : null,
        dealer: r['haendler'] ?? '',
        instrumentId: r['position_id'] ?? '',
        onlineEurPerGram: parseCsvNum(r['online_eur_g']) > 0 ? parseCsvNum(r['online_eur_g']) : null,
      ));
    } catch (e) {
      errors.add('Zeile $line: $e');
    }
  }
  return out;
}


// ------------------------------------------------------------ Listen (ab 0.4.1)

const listsHeader = ['liste', 'name', 'symbol', 'art', 'isin', 'notiz'];

/// Eine Zeile der Listen-CSV.
class ListRow {
  final String list, name, symbol, kind, isin, note;
  const ListRow(this.list, this.name, this.symbol, this.kind, this.isin, this.note);
}

/// Art aus der CSV (Kürzel oder Klartext) -> interner Schlüssel; leer = aus dem Symbol raten.
String parseKind(String raw, String symbol) {
  final k = raw.trim().toUpperCase();
  const map = {
    'AKTIE': 'AKTIE', 'ETF': 'ETF', 'ETC': 'ETC', 'FONDS': 'FONDS', 'ROHSTOFF': 'ROHSTOFF',
    'KRYPTO': 'KRYPTO', 'KRYPTOWÄHRUNG': 'KRYPTO', 'EDELMETALL': 'EDELMETALL', 'SONSTIGES': 'SONSTIGES',
  };
  if (map.containsKey(k)) return map[k]!;
  final s = symbol.toUpperCase();
  if (s.endsWith('=F')) return 'ROHSTOFF';
  if (RegExp(r'-(EUR|USD)$').hasMatch(s)) return 'KRYPTO';
  return 'AKTIE';
}

List<ListRow> parseListsCsv(String text) => [
      for (final r in readCsv(text))
        if ((r['liste'] ?? '').trim().isNotEmpty)
          ListRow(
            r['liste']!.trim(),
            (r['name'] ?? '').trim(),
            (r['symbol'] ?? '').trim().toUpperCase(),
            parseKind(r['art'] ?? '', r['symbol'] ?? ''),
            (r['isin'] ?? '').trim().toUpperCase(),
            (r['notiz'] ?? '').trim(),
          ),
    ];
