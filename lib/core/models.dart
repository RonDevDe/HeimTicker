// Datenmodelle von HeimTicker. Datumswerte sind reine Kalendertage (UTC, 00:00).

DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

DateTime today() => day(DateTime.now());

DateTime parseDay(String s) {
  final p = s.trim().split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String deDay(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

int daysBetween(DateTime a, DateTime b) => day(b).difference(day(a)).inDays;

const double troyOunceG = 31.1034768;
const double poundG = 453.59237; // ab 0.6.1: Kupfer (HG=F) notiert in USD je Pfund

/// Gramm je Börseneinheit des Metalls (Feinunze, bei Kupfer Pfund).
double metalUnitG(String metal) => metal == 'KUPFER' ? poundG : troyOunceG;

/// Kurzname der Börseneinheit.
String metalUnitLabel(String metal) => metal == 'KUPFER' ? 'lb' : 'oz';

/// Plausible Faktoren (Händlerpreis ÷ Online-Preis) je Metall (ab 0.6.1).
(double, double) metalFactorRange(String metal) => switch (metal) {
      'SILBER' => (0.8, 2.0),
      'KUPFER' => (0.5, 8.0),
      _ => (0.8, 1.5),
    };

/// Gewicht lesbar: unter 1 kg in g, sonst in kg (ab 0.6.1).
String fmtWeight(double g) {
  final a = g.abs();
  if (a >= 1000) return '${fmtNum(g / 1000, digits: a >= 100000 ? 1 : 2)} kg';
  return '${fmtNum(g, digits: a >= 100 ? 1 : (a == a.roundToDouble() ? 0 : 2))} g';
}

/// Ein Kurs- oder Preispunkt in Basiswährung (EUR).
class PricePoint {
  final DateTime date;
  final double value;
  const PricePoint(this.date, this.value);

  List<Object> toJson() => [isoDay(date), value];
  static PricePoint fromJson(List<dynamic> j) =>
      PricePoint(parseDay(j[0] as String), (j[1] as num).toDouble());
}

class Instrument {
  String id;
  String name;
  String kind; // AKTIE, ETF, ETC, FONDS, EDELMETALL, SONSTIGES
  String isin;
  String symbol; // Yahoo-Symbol, z. B. SAP.DE
  String currency;
  String metal; // GOLD, SILBER, PLATIN, PALLADIUM
  double fineGrams;
  String valuation; // KURS, METALL, MANUELL
  bool favorite;
  String newsTerm; // Suchbegriff für Nachrichten (leer = Name), ab 0.3.0
  String tvSymbol; // Symbol für den Online-Chart, z. B. XETR:SAP (leer = automatisch), ab 0.3.0
  String assetClass; // ab 0.5.1: Assetkategorie (leer = automatisch aus der Art)
  String secTicker; // ab 0.5.1: US-Kürzel für Geschäftszahlen (leer = aus dem Symbol)
  String procurement; // ab 0.6.0: LOKAL (Händler, Münzen/Barren) oder ONLINE (Aktie, ETF/ETC, Goldkonto)
  bool companyAnalysis; // ab 0.10.0: in der Firmenbewertung (Analysen › Firmen)
  Map<String, String> providerSymbols; // ab 0.11.0: Symbol je Anbieter, wenn es vom Yahoo-Symbol abweicht

  Instrument({
    required this.id,
    required this.name,
    this.kind = 'AKTIE',
    this.isin = '',
    this.symbol = '',
    this.currency = 'EUR',
    this.metal = '',
    this.fineGrams = 0,
    this.valuation = 'KURS',
    this.favorite = false,
    this.newsTerm = '',
    this.tvSymbol = '',
    this.assetClass = '',
    this.secTicker = '',
    this.procurement = '',
    this.companyAnalysis = false,
    Map<String, String>? providerSymbols,
  }) : providerSymbols = providerSymbols ?? {};

  /// Beschaffungsart; ohne Angabe: Edelmetall mit Metallbewertung = lokal, sonst online.
  String get procurementOrDefault =>
      procurement.isNotEmpty ? procurement : (valuation == 'METALL' ? 'LOKAL' : 'ONLINE');
  bool get isLocalMetal => valuation == 'METALL' && procurementOrDefault == 'LOKAL';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'assetClass': assetClass,
        'secTicker': secTicker,
        'procurement': procurement,
        'newsTerm': newsTerm,
        'tvSymbol': tvSymbol,
        'kind': kind,
        'isin': isin,
        'symbol': symbol,
        'currency': currency,
        'metal': metal,
        'fineGrams': fineGrams,
        'valuation': valuation,
        'favorite': favorite,
        if (companyAnalysis) 'companyAnalysis': true,
        if (providerSymbols.isNotEmpty) 'providerSymbols': providerSymbols,
      };

  static Instrument fromJson(Map<String, dynamic> j) => Instrument(
        id: j['id'] as String,
        name: j['name'] as String? ?? j['id'] as String,
        kind: j['kind'] as String? ?? 'AKTIE',
        isin: j['isin'] as String? ?? '',
        symbol: j['symbol'] as String? ?? '',
        currency: j['currency'] as String? ?? 'EUR',
        metal: j['metal'] as String? ?? '',
        fineGrams: (j['fineGrams'] as num?)?.toDouble() ?? 0,
        valuation: j['valuation'] as String? ?? 'KURS',
        favorite: j['favorite'] as bool? ?? false,
        newsTerm: j['newsTerm'] as String? ?? '',
        tvSymbol: j['tvSymbol'] as String? ?? '',
        assetClass: j['assetClass'] as String? ?? '',
        secTicker: j['secTicker'] as String? ?? '',
        procurement: j['procurement'] as String? ?? '',
        companyAnalysis: j['companyAnalysis'] as bool? ?? false,
        providerSymbols: ((j['providerSymbols'] as Map<String, dynamic>?) ?? {}).map((k, v) => MapEntry(k, '$v')),
      );
}

/// Standard-Assetkategorien (ab 0.5.1). Eigene Kategorien kommen aus den Einstellungen.
const defaultAssetClasses = ['Aktien', 'ETF/Fonds', 'Edelmetalle', 'Rohstoffe', 'Krypto', 'Sonstiges'];

/// Vorschlag aus der Art – wird verwendet, solange keine Kategorie gepflegt ist.
String assetClassFromKind(String kind, {String valuation = '', String metal = ''}) {
  if (valuation == 'METALL' || kind == 'EDELMETALL') return 'Edelmetalle';
  if (kind == 'ETC') return metal.isNotEmpty ? 'Edelmetalle' : 'Rohstoffe';
  return switch (kind) {
    'AKTIE' => 'Aktien',
    'ETF' || 'FONDS' => 'ETF/Fonds',
    'ROHSTOFF' => 'Rohstoffe',
    'KRYPTO' => 'Krypto',
    _ => 'Sonstiges',
  };
}

String assetClassOf(Instrument i) => i.assetClass.trim().isNotEmpty
    ? i.assetClass.trim()
    : assetClassFromKind(i.kind, valuation: i.valuation, metal: i.metal);

class Txn {
  String id;
  DateTime date;
  String type; // KAUF, VERKAUF, DIVIDENDE, GEBUEHR
  String instrumentId;
  double quantity;
  double price; // je Einheit, EUR
  double fees;
  String note;
  String article; // Edelmetall: Artikel laut Kauf/Verkauf
  double fineGrams; // Edelmetall: Feingewicht je Stück laut Buchung (0 = aus Position)
  String source; // ab 0.5.1: Verkäufer/Herkunft (Kauf) bzw. Käufer (Verkauf)
  bool asQuote; // ab 0.6.0: Preis gilt als lokaler Stichtagspreis (Kauf = Händler verkauft, Verkauf = Händler kauft)

  Txn({
    required this.id,
    required this.date,
    required this.type,
    required this.instrumentId,
    required this.quantity,
    required this.price,
    this.fees = 0,
    this.note = '',
    this.article = '',
    this.fineGrams = 0,
    this.source = '',
    this.asQuote = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': isoDay(date),
        'source': source,
        'asQuote': asQuote,
        'type': type,
        'instrumentId': instrumentId,
        'quantity': quantity,
        'price': price,
        'fees': fees,
        'note': note,
        'article': article,
        'fineGrams': fineGrams,
      };

  static Txn fromJson(Map<String, dynamic> j) => Txn(
        id: j['id'] as String,
        date: parseDay(j['date'] as String),
        type: j['type'] as String,
        instrumentId: j['instrumentId'] as String,
        quantity: (j['quantity'] as num).toDouble(),
        price: (j['price'] as num).toDouble(),
        fees: (j['fees'] as num?)?.toDouble() ?? 0,
        note: j['note'] as String? ?? '',
        article: j['article'] as String? ?? '',
        fineGrams: (j['fineGrams'] as num?)?.toDouble() ?? 0,
        source: j['source'] as String? ?? '',
        asQuote: j['asQuote'] as bool? ?? true,
      );
}

/// Händlerkurs am Stichtag (Gold, Silber …). Gilt je Metall; mit instrumentId nur für diese Position.
class DealerQuote {
  String id;
  DateTime date;
  String metal;
  String article;
  double fineGrams; // Feingewicht je Artikel
  double? buy; // Ankauf: Händler kauft (was ich bekomme)
  double? sell; // Verkauf: Händler verkauft (was ich zahle)
  String dealer;
  String instrumentId;
  double? onlineEurPerGram; // ab 0.6.0: Online-Kurs (Yahoo) €/g am Stichtag, mitgespeichert

  DealerQuote({
    required this.id,
    required this.date,
    required this.metal,
    required this.article,
    required this.fineGrams,
    this.buy,
    this.sell,
    this.dealer = '',
    this.instrumentId = '',
    this.onlineEurPerGram,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': isoDay(date),
        'metal': metal,
        'article': article,
        'fineGrams': fineGrams,
        'buy': buy,
        'sell': sell,
        'dealer': dealer,
        'instrumentId': instrumentId,
        'onlineEurPerGram': onlineEurPerGram,
      };

  static DealerQuote fromJson(Map<String, dynamic> j) => DealerQuote(
        id: j['id'] as String,
        date: parseDay(j['date'] as String),
        metal: j['metal'] as String,
        article: j['article'] as String? ?? '',
        fineGrams: (j['fineGrams'] as num).toDouble(),
        buy: (j['buy'] as num?)?.toDouble(),
        sell: (j['sell'] as num?)?.toDouble(),
        dealer: j['dealer'] as String? ?? '',
        instrumentId: j['instrumentId'] as String? ?? '',
        onlineEurPerGram: (j['onlineEurPerGram'] as num?)?.toDouble(),
      );
}

/// Manuell erfasster Preis zu einem Stichtag.
class ManualPrice {
  String id;
  DateTime date;
  String instrumentId;
  String kind; // ANKAUF, VERKAUF, MITTE, KURS
  double price; // je Einheit, EUR
  String source;
  double fineGrams; // ab 0.6.0: Feingewicht, auf das sich der Preis bezieht (0 = wie Position)
  String article; // ab 0.6.0
  double? onlineEurPerGram; // ab 0.6.0: Online-Kurs am Stichtag (mitgespeichert)

  ManualPrice({
    required this.id,
    required this.date,
    required this.instrumentId,
    required this.kind,
    required this.price,
    this.source = '',
    this.fineGrams = 0,
    this.article = '',
    this.onlineEurPerGram,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': isoDay(date),
        'instrumentId': instrumentId,
        'kind': kind,
        'price': price,
        'source': source,
        'fineGrams': fineGrams,
        'article': article,
        'onlineEurPerGram': onlineEurPerGram,
      };

  static ManualPrice fromJson(Map<String, dynamic> j) => ManualPrice(
        id: j['id'] as String,
        date: parseDay(j['date'] as String),
        instrumentId: j['instrumentId'] as String,
        kind: j['kind'] as String,
        price: (j['price'] as num).toDouble(),
        source: j['source'] as String? ?? '',
        fineGrams: (j['fineGrams'] as num?)?.toDouble() ?? 0,
        article: j['article'] as String? ?? '',
        onlineEurPerGram: (j['onlineEurPerGram'] as num?)?.toDouble(),
      );
}

/// Eine Kachel (Widget-Instanz). Dieselbe Definition nutzen App, Android und Plasmoid.
class TileConfig {
  String id;
  String type; // FAVORITEN, EINZELWERT, PORTFOLIO …
  String title;
  String instrumentId; // bei VERGLEICH/LISTE: Listen-ID
  String range; // 1T, 1W, 1M, 1J, 5J, 10J, MAX
  String size; // S, M, L (App-Kachel)
  // ab 0.5.1: Darstellung und Raster (gilt für App, Android und KDE gleich)
  String cells; // Spalten x Zeilen, 2x1 … 4x4 (ab 0.8.0 alle zwölf Größen)
  String layout; // STANDARD, CHARTOBEN, ZEILEN, RASTER
  String look; // APP (wie App-Design), HELL, DUNKEL, EIGEN
  String bgColor; // #RRGGBB (nur EIGEN)
  double alpha; // Deckkraft Hintergrund 0 … 1
  String textMode; // AUTO, HELL, DUNKEL
  String accent; // #RRGGBB, leer = Design
  bool showChart;
  // ab 0.8.0: Titel und Schrift
  bool showTitle;
  String titleSize; // S, M, L
  String fontSize; // S, M, L, AUTO (wächst mit der Kachelgröße)
  bool compactHeader; // Titel und Wert in einer Zeile
  // ab 0.9.0 (F7): Portfolio auf eine Assetklasse begrenzen ('' = gesamt), Details der Übersicht
  String scope;
  String benchmark; // leer: globale Wahl, „-“: aus, sonst Symbol
  String module;
  String indicators; // CSV
  String scenarioId;
  List<String> details;

  TileConfig({
    required this.id,
    required this.type,
    this.title = '',
    this.instrumentId = '',
    this.range = '1J',
    this.size = 'M',
    this.cells = '',
    this.layout = 'STANDARD',
    this.look = 'APP',
    this.bgColor = '#0B1A2E',
    this.alpha = 0.85,
    this.textMode = 'AUTO',
    this.accent = '',
    this.showChart = true,
    this.showTitle = true,
    this.titleSize = 'M',
    this.fontSize = 'AUTO',
    this.compactHeader = false,
    this.scope = '',
    this.benchmark = '',
    this.module = '',
    this.indicators = '',
    this.scenarioId = '',
    List<String>? details,
  }) : details = details ?? [...defaultTileDetails];

  /// Rastergröße; ohne Angabe aus der App-Größe abgeleitet.
  String get cellsOrDefault => cells.isNotEmpty ? cells : (size == 'S' ? '2x1' : size == 'L' ? '4x3' : '2x2');

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'instrumentId': instrumentId,
        'range': range,
        'size': size,
        'cells': cells,
        'layout': layout,
        'look': look,
        'bgColor': bgColor,
        'alpha': alpha,
        'textMode': textMode,
        'accent': accent,
        'showChart': showChart,
        'showTitle': showTitle,
        'titleSize': titleSize,
        'fontSize': fontSize,
        'compactHeader': compactHeader,
        'scope': scope,
        'benchmark': benchmark,
        'module': module,
        'indicators': indicators,
        'scenarioId': scenarioId,
        'details': details,
      };

  /// Liest eine Kachel; ab 0.8.0 wird eine zu kleine Größe auf die Mindestgröße des Typs angehoben.
  static TileConfig fromJson(Map<String, dynamic> j) {
    final t = _fromJson(j);
    t.cells = fitCells(t.type, t.cellsOrDefault);
    t.size = sizeForCells(t.cells);
    return t;
  }

  static TileConfig _fromJson(Map<String, dynamic> j) => TileConfig(
        id: j['id'] as String,
        type: j['type'] as String,
        title: j['title'] as String? ?? '',
        instrumentId: j['instrumentId'] as String? ?? '',
        range: j['range'] as String? ?? '1J',
        size: j['size'] as String? ?? 'M',
        cells: j['cells'] as String? ?? '',
        layout: j['layout'] as String? ?? 'STANDARD',
        look: j['look'] as String? ?? 'APP',
        bgColor: j['bgColor'] as String? ?? '#0B1A2E',
        alpha: ((j['alpha'] as num?)?.toDouble() ?? 0.85).clamp(0.0, 1.0).toDouble(),
        textMode: j['textMode'] as String? ?? 'AUTO',
        accent: j['accent'] as String? ?? '',
        showChart: j['showChart'] as bool? ?? true,
        showTitle: j['showTitle'] as bool? ?? true,
        titleSize: const {'S', 'M', 'L'}.contains(j['titleSize']) ? j['titleSize'] as String : 'M',
        fontSize: const {'S', 'M', 'L', 'AUTO'}.contains(j['fontSize']) ? j['fontSize'] as String : 'AUTO',
        compactHeader: j['compactHeader'] as bool? ?? false,
        scope: j['scope'] as String? ?? '',
        benchmark: j['benchmark'] as String? ?? '',
        module: j['module'] as String? ?? '',
        indicators: j['indicators'] as String? ?? '',
        scenarioId: j['scenarioId'] as String? ?? '',
        details: (j['details'] as List<dynamic>?)?.whereType<String>().where(tileDetailLabels.containsKey).toList(),
      );
}

/// F2/F7 (ab 0.9.0): wählbare Kennzahlen der Portfolio-Übersicht und der Positionszeilen.
const tileDetailLabels = {
  'INVESTIERT': 'Investiert (Kaufpreis)',
  'WIEDERBESCHAFFUNG': 'Wiederbeschaffungswert + Gewinn',
  'VERKAUFSWERT': 'Verkaufswert + Gewinn',
  'REALISIERT': 'Realisierte Gewinne',
  'ERTRAEGE': 'Erträge (Dividenden)',
  'GEWICHT': 'Edelmetall fein',
};
const defaultTileDetails = ['INVESTIERT', 'WIEDERBESCHAFFUNG', 'VERKAUFSWERT'];

// ------------------------------------------------------------------ Rastergrößen (ab 0.8.0)

/// Alle Größen: 2–4 Spalten × 1–4 Zeilen (Spalten x Zeilen).
const allCells = ['2x1', '2x2', '2x3', '2x4', '3x1', '3x2', '3x3', '3x4', '4x1', '4x2', '4x3', '4x4'];

/// "3x2" → (3, 2); unbekannte Angaben werden in den gültigen Bereich gelegt.
(int, int) parseCells(String c) {
  final p = c.toLowerCase().split('x');
  final w = int.tryParse(p.first.trim()) ?? 2;
  final h = p.length > 1 ? int.tryParse(p[1].trim()) ?? 2 : 2;
  return (w.clamp(2, 4), h.clamp(1, 4));
}

String cellLabel(String c) {
  final (w, h) = parseCells(c);
  return '$w × $h';
}

final cellLabels = {for (final c in allCells) c: cellLabel(c)};

/// Mindestgröße je Kachel-Typ: darunter passen Chart, Liste oder Text nicht mehr hinein.
const tileMinCells = {
  'PORTFOLIO': '2x1',
  'PORTFOLIO_CHART': '3x3',
  'POSITIONEN': '2x2',
  'EINZELWERT': '2x1',
  'KURSCHART': '3x3',
  'FAVORITEN': '2x2',
  'NACHRICHTEN': '3x2',
  'ANALYSE': '3x3',
  'VERGLEICH': '3x3',
  'LISTE': '2x2',
  'PORTFOLIO_BENCH': '3x3',
  'KURS_BENCH': '3x3',
  'AMPEL': '2x2',
  'FUNDAMENTAL': '2x2',
  'ONLINE': '3x3',
  'FIRMA': '3x3',
  'SPEZIAL': '3x3',
  'EDELMETALL': '2x2',
  'BERICHTE': '2x2',
  'WISSEN': '2x2',
};

/// Empfohlene Größe je Typ (für neue Kacheln und den Hinweis im Editor).
const tileRecommendedCells = {
  'PORTFOLIO': '2x2',
  'PORTFOLIO_CHART': '4x3',
  'POSITIONEN': '3x3',
  'EINZELWERT': '2x2',
  'KURSCHART': '4x3',
  'FAVORITEN': '2x3',
  'NACHRICHTEN': '4x3',
  'ANALYSE': '4x3',
  'VERGLEICH': '4x3',
  'LISTE': '2x4',
  'PORTFOLIO_BENCH': '4x3',
  'KURS_BENCH': '4x3',
  'FIRMA': '4x4',
  'SPEZIAL': '4x4',
  'AMPEL': '2x3',
  'FUNDAMENTAL': '3x3',
  'ONLINE': '3x3',
  'EDELMETALL': '3x3',
  'BERICHTE': '2x3',
  'WISSEN': '3x2',
};

bool cellsFit(String type, String cells) {
  final (w, h) = parseCells(cells);
  final (mw, mh) = parseCells(tileMinCells[type] ?? '2x1');
  return w >= mw && h >= mh;
}

/// Größe auf die Mindestgröße des Typs anheben (Spalten und Zeilen einzeln).
String fitCells(String type, String cells) {
  final (w, h) = parseCells(cells);
  final (mw, mh) = parseCells(tileMinCells[type] ?? '2x1');
  return '${w < mw ? mw : w}x${h < mh ? mh : h}';
}

/// Rastergröße → Inhaltsstufe der Kachel: S nur Kennzahl, M mit Verlauf und wenigen Zeilen, L mit Tabelle.
String sizeForCells(String cells) {
  final (w, h) = parseCells(cells);
  if (h == 1) return 'S';
  if (w * h >= 9) return 'L';
  return 'M';
}

/// Schriftfaktor einer Kachel: fest (S/M/L) oder automatisch nach Rastergröße.
double tileFontFactor(String fontSize, String cells) {
  switch (fontSize) {
    case 'S':
      return 0.88;
    case 'L':
      return 1.15;
    case 'M':
      return 1.0;
  }
  final (w, h) = parseCells(cells);
  final area = w * h;
  if (h == 1) return 0.92;
  if (area >= 12) return 1.12;
  if (area >= 8) return 1.05;
  return 1.0;
}

double tileTitleFactor(String titleSize) => switch (titleSize) { 'S' => 0.85, 'L' => 1.2, _ => 1.0 };

/// Platz einer Kachel im Raster (Spalte, Zeile, Breite, Höhe in Zellen).
class TilePlace {
  final int x, y, w, h;
  const TilePlace(this.x, this.y, this.w, this.h);
  @override
  String toString() => '($x,$y ${w}x$h)';
}

/// Kacheln in Reihenfolge ins Raster legen (ab 0.8.0): jede an die erste freie Stelle von links oben,
/// so werden Lücken später kleinerer Kacheln gefüllt. Breiter als das Raster → auf die Rasterbreite gekürzt.
List<TilePlace> packTiles(List<(int, int)> sizes, int cols) {
  final occ = <List<bool>>[];
  bool free(int x, int y, int w, int h) {
    for (var r = y; r < y + h; r++) {
      while (occ.length <= r) {
        occ.add(List.filled(cols, false));
      }
      for (var c = x; c < x + w; c++) {
        if (occ[r][c]) return false;
      }
    }
    return true;
  }

  final out = <TilePlace>[];
  for (final (w0, h) in sizes) {
    final w = w0 > cols ? cols : w0;
    var placed = false;
    for (var y = 0; !placed; y++) {
      for (var x = 0; x + w <= cols; x++) {
        if (free(x, y, w, h)) {
          for (var r = y; r < y + h; r++) {
            for (var c = x; c < x + w; c++) {
              occ[r][c] = true;
            }
          }
          out.add(TilePlace(x, y, w, h));
          placed = true;
          break;
        }
      }
    }
  }
  return out;
}

const titleSizeLabels = {'S': 'klein', 'M': 'normal', 'L': 'groß'};
const fontSizeLabels = {'S': 'klein', 'M': 'normal', 'L': 'groß', 'AUTO': 'automatisch'};
const layoutLabels = {
  'STANDARD': 'Standard (Kennzahl oben, Verlauf unten)',
  'CHARTOBEN': 'Chart oben, Kennzahlen unten',
  'ZEILEN': 'Zeilenliste',
  'RASTER': 'Raster (Kacheln je Wert)',
};
const lookLabels = {'APP': 'wie App-Design', 'HELL': 'Hell', 'DUNKEL': 'Dunkel', 'EIGEN': 'Eigene Farbe'};
const textModeLabels = {'AUTO': 'automatisch', 'HELL': 'heller Text', 'DUNKEL': 'dunkler Text'};

/// Eine Übersichtsseite (Dashboard) mit einer Auswahl von Kacheln.
class Dashboard {
  String id;
  String name;
  List<String> tileIds;
  Dashboard({required this.id, required this.name, List<String>? tileIds}) : tileIds = tileIds ?? [];

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'tileIds': tileIds};

  static Dashboard fromJson(Map<String, dynamic> j) => Dashboard(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Dashboard',
        tileIds: ((j['tileIds'] as List<dynamic>?) ?? []).map((e) => e as String).toList(),
      );
}

/// Vergleichsgruppe (ab 0.4.0), z. B. „KI-Aktien“: 2–8 Werte, verglichen mit dem Vergleichsindex.
class CompareGroup {
  String id;
  String name;
  List<String> instrumentIds;
  bool companyAll; // ab 0.10.0: Firmenbewertung für alle Aktien dieser Liste
  CompareGroup({required this.id, required this.name, List<String>? instrumentIds, this.companyAll = false})
      : instrumentIds = instrumentIds ?? [];

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'instrumentIds': instrumentIds, if (companyAll) 'companyAll': true};

  static CompareGroup fromJson(Map<String, dynamic> j) => CompareGroup(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Vergleich',
        instrumentIds: ((j['instrumentIds'] as List<dynamic>?) ?? []).map((e) => e as String).toList(),
        companyAll: j['companyAll'] as bool? ?? false,
      );
}

const compareGroupMin = 1, compareGroupMax = 20;

/// Beispielvorlage (keine Empfehlung): verbreitete KI-Werte mit Yahoo-Symbolen.
const compareTemplateKi = [
  ('NVIDIA', 'NVDA'),
  ('Microsoft', 'MSFT'),
  ('Alphabet (Google)', 'GOOGL'),
  ('Amazon', 'AMZN'),
  ('Meta Platforms', 'META'),
];

class Settings {
  int pointsPerYear; // 1, 2, 4, 12, 52, 365 (= täglich)
  String metalBasis; // ANKAUF, VERKAUF, MITTE, SPOT
  String metalMode; // DURCHSCHNITT oder INTERPOLATION
  Map<String, double> spread; // Metall -> Standardspanne 0..1 (optional)
  // ab 0.3.0: Nachrichten und Analysen
  List<String> newsSources; // YAHOO, EQS, GOOGLE, FINNHUB, ALPHAVANTAGE
  int newsDays; // Aufbewahrung im lokalen Speicher
  String newsScope; // ALLE (Portfolio + Favoriten), PORTFOLIO, FAVORITEN
  String benchmark; // Yahoo-Symbol des Vergleichsindex
  String tradingView; // AUS, BROWSER, EINGEBETTET
  double uiZoom; // ab 0.4.0: Anzeigegröße 0,7 … 1,3
  // ab 0.5.1: Design, Hintergrund, Kachelstil, Kategorien, Linux-Autostart, SEC-Kontakt
  String theme; // SYSTEM, KLASSIK, NACHTBLAU, DUNKELWALD, KONTRAST
  String background; // KEIN, WALD, BERGE, EIGEN
  String backgroundPath; // eigenes Bild (Datei im Datenordner)
  double backgroundDim; // Abdunkelung 0 … 0,8
  String tileStyle; // SCHLICHT, MODERN, PLASTISCH
  List<String> assetClasses;
  bool autostartMini; // Linux: Mini-Fenster beim Anmelden starten
  String secContact; // E-Mail für den User-Agent der SEC (Pflicht laut SEC)
  // ab 0.6.0
  Map<String, double> pauschalSell; // Metall -> Faktor Händler verkauft ÷ Online-Kurs (vor dem ersten Stichtag)
  Map<String, double> pauschalBuy; // Metall -> Faktor Händler kauft ÷ Online-Kurs
  String density; // STANDARD, KOMPAKT
  // ab 0.11.0: Händlerseiten nur noch als Händlerprofile (importiert, übernommen oder selbst eingetragen);
  // keine voreingerichteten Händler mehr (B124).
  List<DealerProfile> dealerProfiles;
  // ab 0.6.2: Verkaufspreis liegt so viel über dem Ankaufspreis (für Händlerseiten, die nur einen Preis zeigen)
  Map<String, double> importMarkup;
  // ab 0.9.0
  double saleFeeFixed; // Z2: Verkaufsgebühr je Position in EUR (nur Börsenwerte)
  double saleFeePct; // Z2: Verkaufsgebühr in Anteil vom Kurswert (0,0025 = 0,25 %)
  List<String> holdingsTop; // F8: oben auf Bestand: SUMMARY, HISTORY, ALLOCATION
  bool holdingsListCollapsed; // F8: Einzelbestand zugeklappt
  bool historyReplacement; // F4: Linie Wiederbeschaffungswert in der Entwicklung
  bool historyInvested; // F4: Linie Investiert in der Entwicklung
  int companyYears; // ab 0.10.0: Geschäftsjahre der Firmenbewertung (0 = alle verfügbaren)
  bool companyFavorites; // ab 0.10.0: Firmenbewertung für alle Aktien unter den Favoriten
  // ab 0.11.0: Datenquellen je Datenart (Kennungen aus market_data.dart) und persönliche Einrichtung je Anbieter
  String srcQuotes; // Kurse und Historie von Aktien, ETF usw.
  String srcSearch; // Wertsuche
  String srcFx; // Wechselkurse
  String srcMetal; // Edelmetall-Bezugskurse (AUS = nur Händler- und Stichtagspreise)
  Map<String, bool> providerOn; // Anbieter eingeschaltet
  Map<String, String> providerAck; // Anbieter → Datum, an dem die Bedingungen bestätigt wurden
  String noticeAck; // Datum, an dem der Nutzungshinweis bestätigt wurde (leer = noch zeigen)
  List<String> figuresOrder; // ab 0.13.0 (B137): Reihenfolge der Abschnitte in den Geschäftszahlen
  Set<String> figuresCollapsed; // ab 0.13.0: eingeklappte Abschnitte

  Settings(
      {this.pointsPerYear = 4,
      this.metalBasis = 'ANKAUF',
      this.metalMode = 'DURCHSCHNITT',
      Map<String, double>? spread,
      List<String>? newsSources,
      this.newsDays = 30,
      this.newsScope = 'ALLE',
      this.benchmark = defaultBenchmark,
      this.tradingView = 'AUS',
      this.uiZoom = 1.0,
      this.theme = 'SYSTEM',
      this.background = 'KEIN',
      this.backgroundPath = '',
      this.backgroundDim = 0.35,
      this.tileStyle = 'MODERN',
      List<String>? assetClasses,
      this.autostartMini = false,
      this.secContact = '',
      Map<String, double>? pauschalSell,
      Map<String, double>? pauschalBuy,
      this.density = 'STANDARD',
      List<DealerProfile>? dealerProfiles,
      Map<String, double>? importMarkup,
      this.saleFeeFixed = 0,
      this.saleFeePct = 0,
      List<String>? holdingsTop,
      this.holdingsListCollapsed = false,
      this.historyReplacement = false,
      this.historyInvested = false,
      this.companyYears = 10,
      this.companyFavorites = false,
      this.srcQuotes = 'YAHOO',
      this.srcSearch = 'YAHOO',
      this.srcFx = 'FRANKFURTER',
      this.srcMetal = 'YAHOO',
      Map<String, bool>? providerOn,
      Map<String, String>? providerAck,
      this.noticeAck = '',
      List<String>? figuresOrder,
      Set<String>? figuresCollapsed})
      : figuresOrder = figuresOrder ?? [],
        figuresCollapsed = figuresCollapsed ?? {},
        holdingsTop = holdingsTop ?? ['SUMMARY', 'HISTORY'],
        spread = spread ?? {},
        newsSources = newsSources ?? ['YAHOO', 'EQS', 'GOOGLE'],
        assetClasses = assetClasses ?? [...defaultAssetClasses],
        pauschalSell = pauschalSell ?? {...defaultPauschalSell},
        pauschalBuy = pauschalBuy ?? {...defaultPauschalBuy},
        dealerProfiles = dealerProfiles ?? [],
        // Neuinstallation: Yahoo erst nach dem Haken im Erststart-Hinweis (B120); EZB ohne Anmeldung
        providerOn = providerOn ?? {'FRANKFURTER': true},
        providerAck = providerAck ?? {},
        importMarkup = importMarkup ?? {...defaultImportMarkup};

  /// Seiten aller eingeschalteten Händlerprofile (für den Abruf von Händlerpreisen).
  List<DealerLink> get dealerLinks => [for (final p in dealerProfiles) if (p.enabled) ...p.pages];

  /// Profil, zu dem eine Seite gehört.
  DealerProfile? profileOfLink(DealerLink l) {
    for (final p in dealerProfiles) {
      if (p.pages.contains(l)) return p;
    }
    return null;
  }

  /// Profil „Eigene Händlerseiten“ für selbst eingetragene Seiten (wird bei Bedarf angelegt).
  DealerProfile ownDealerProfile() {
    for (final p in dealerProfiles) {
      if (p.origin == 'EIGEN') return p;
    }
    final p = DealerProfile(id: 'eigen', name: 'Eigene Händlerseiten', origin: 'EIGEN', enabled: true);
    dealerProfiles.add(p);
    return p;
  }

  bool isOn(String providerId) => providerOn[providerId] == true;

  /// Aufschlag Verkauf über Ankauf für das Metall (0,16 = Verkauf 16 % über Ankauf).
  double markupFor(String metal) => importMarkup[metal] ?? defaultImportMarkup[metal] ?? 0.16;

  Map<String, dynamic> toJson() => {
        'pointsPerYear': pointsPerYear,
        'metalBasis': metalBasis,
        'metalMode': metalMode,
        'spread': spread,
        'newsSources': newsSources,
        'newsDays': newsDays,
        'newsScope': newsScope,
        'benchmark': benchmark,
        'tradingView': tradingView,
        'uiZoom': uiZoom,
        'theme': theme,
        'background': background,
        'backgroundPath': backgroundPath,
        'backgroundDim': backgroundDim,
        'tileStyle': tileStyle,
        'assetClasses': assetClasses,
        'autostartMini': autostartMini,
        'secContact': secContact,
        'pauschalSell': pauschalSell,
        'pauschalBuy': pauschalBuy,
        'density': density,
        'dealerProfiles': [for (final p in dealerProfiles) p.toJson()],
        'importMarkup': importMarkup,
        'saleFeeFixed': saleFeeFixed,
        'saleFeePct': saleFeePct,
        'holdingsTop': holdingsTop,
        'holdingsListCollapsed': holdingsListCollapsed,
        'historyReplacement': historyReplacement,
        'historyInvested': historyInvested,
        'companyYears': companyYears,
        'companyFavorites': companyFavorites,
        'srcQuotes': srcQuotes,
        'srcSearch': srcSearch,
        'srcFx': srcFx,
        'srcMetal': srcMetal,
        'providerOn': providerOn,
        'providerAck': providerAck,
        'noticeAck': noticeAck,
        'figuresOrder': figuresOrder,
        'figuresCollapsed': figuresCollapsed.toList(),
      };

  static Settings fromJson(Map<String, dynamic> j) => Settings(
        pointsPerYear: (j['pointsPerYear'] as num?)?.toInt() ?? 4,
        metalBasis: j['metalBasis'] as String? ?? 'ANKAUF',
        metalMode: j['metalMode'] as String? ?? 'DURCHSCHNITT',
        spread: ((j['spread'] as Map<String, dynamic>?) ?? {})
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
        newsSources: (j['newsSources'] as List<dynamic>?)?.cast<String>().toList(),
        newsDays: (j['newsDays'] as num?)?.toInt() ?? 30,
        newsScope: j['newsScope'] as String? ?? 'ALLE',
        benchmark: j['benchmark'] as String? ?? defaultBenchmark,
        tradingView: j['tradingView'] as String? ?? 'AUS',
        uiZoom: ((j['uiZoom'] as num?)?.toDouble() ?? 1.0).clamp(0.7, 1.3).toDouble(),
        theme: j['theme'] as String? ?? 'SYSTEM',
        background: j['background'] as String? ?? 'KEIN',
        backgroundPath: j['backgroundPath'] as String? ?? '',
        backgroundDim: ((j['backgroundDim'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 0.8).toDouble(),
        tileStyle: j['tileStyle'] as String? ?? 'MODERN',
        assetClasses: (j['assetClasses'] as List<dynamic>?)?.cast<String>().toList(),
        autostartMini: j['autostartMini'] as bool? ?? false,
        secContact: j['secContact'] as String? ?? '',
        pauschalSell: (j['pauschalSell'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, (v as num).toDouble())),
        pauschalBuy: (j['pauschalBuy'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, (v as num).toDouble())),
        density: j['density'] as String? ?? 'STANDARD',
        dealerProfiles: dealerProfilesFromSettingsJson(j),
        importMarkup: (j['importMarkup'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, (v as num).toDouble())),
        saleFeeFixed: ((j['saleFeeFixed'] as num?)?.toDouble() ?? 0).clamp(0.0, 1000.0).toDouble(),
        saleFeePct: ((j['saleFeePct'] as num?)?.toDouble() ?? 0).clamp(0.0, 0.1).toDouble(),
        holdingsTop: (j['holdingsTop'] as List<dynamic>?)
            ?.whereType<String>()
            .where(holdingsTopKinds.contains)
            .toList(),
        holdingsListCollapsed: j['holdingsListCollapsed'] as bool? ?? false,
        historyReplacement: j['historyReplacement'] as bool? ?? false,
        historyInvested: j['historyInvested'] as bool? ?? false,
        companyYears: ((j['companyYears'] as num?)?.toInt() ?? 10).clamp(0, 30).toInt(),
        companyFavorites: j['companyFavorites'] as bool? ?? false,
        srcQuotes: j['srcQuotes'] as String? ?? 'YAHOO',
        srcSearch: j['srcSearch'] as String? ?? 'YAHOO',
        srcFx: j['srcFx'] as String? ?? 'FRANKFURTER',
        srcMetal: j['srcMetal'] as String? ?? 'YAHOO',
        // Bestehende Installationen (ohne diese Angabe) nutzen Yahoo weiter wie bisher (B120).
        providerOn: j.containsKey('providerOn')
            ? (j['providerOn'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v == true))
            : {'YAHOO': true, 'FRANKFURTER': true},
        providerAck: ((j['providerAck'] as Map<String, dynamic>?) ?? {}).map((k, v) => MapEntry(k, '$v')),
        noticeAck: j['noticeAck'] as String? ?? '',
        figuresOrder: ((j['figuresOrder'] as List<dynamic>?) ?? []).cast<String>(),
        figuresCollapsed: ((j['figuresCollapsed'] as List<dynamic>?) ?? []).cast<String>().toSet(),
      );
}

/// F8 (ab 0.9.0): Bereiche oben auf der Seite Bestand.
const holdingsTopKinds = ['SUMMARY', 'HISTORY', 'ALLOCATION'];
const holdingsTopLabels = {'SUMMARY': 'Zusammenfassung', 'HISTORY': 'Entwicklung', 'ALLOCATION': 'Aufteilung'};

/// Pauschalabweichung zum Online-Kurs, solange keine lokalen Stichtage vorliegen (Annahme, änderbar).
const defaultPauschalSell = {'GOLD': 1.04, 'SILBER': 1.22, 'PLATIN': 1.12, 'PALLADIUM': 1.12, 'KUPFER': 3.0};
const defaultPauschalBuy = {'GOLD': 0.97, 'SILBER': 0.95, 'PLATIN': 0.90, 'PALLADIUM': 0.88, 'KUPFER': 0.85};

/// Ab 0.6.2: Verkaufspreis des Händlers liegt so viel über seinem Ankaufspreis (Annahme des Nutzers, änderbar).
/// Wird genutzt, wenn eine Händlerseite nur einen der beiden Preise zeigt.
const defaultImportMarkup = {'GOLD': 0.16, 'SILBER': 0.27, 'PLATIN': 0.16, 'PALLADIUM': 0.16, 'KUPFER': 0.27};

class DealerLink {
  String name, url;
  bool buyPage; // ab 0.6.2: Seite zeigt Ankaufspreise (Händler kauft)
  String metal; // ab 0.11.0: Metall der Seite (leer = gemischt)
  DealerLink(this.name, this.url, {this.buyPage = false, this.metal = ''});
  Map<String, dynamic> toJson() =>
      {'name': name, 'url': url, if (buyPage) 'buyPage': true, if (metal.isNotEmpty) 'metal': metal};
  static DealerLink fromJson(Map<String, dynamic> j) => DealerLink(j['name'] as String? ?? '', j['url'] as String? ?? '',
      buyPage: j['buyPage'] as bool? ?? false, metal: j['metal'] as String? ?? '');
}

// ab 0.11.0 (B124): keine voreingerichteten Händlerseiten mehr. Lesen und Schreiben der Profildateien:
// dealer_profiles.dart, Beispiele im Quellcode unter examples/haendler/ (nicht im Paket).

/// Produkt eines Händlerprofils (Metall, Bezeichnung, Feingewicht je Stück).
class DealerProduct {
  String metal;
  String label;
  double fineGrams;
  DealerProduct(this.metal, this.label, this.fineGrams);
  Map<String, dynamic> toJson() => {'metal': metal, 'label': label, 'fineGrams': fineGrams};
  static DealerProduct fromJson(Map<String, dynamic> j) => DealerProduct(
      j['metal'] as String? ?? '', j['label'] as String? ?? '', (j['fineGrams'] as num?)?.toDouble() ?? 0);
}

/// Händlerprofil: Seiten zum Abruf von Händlerpreisen und Produkte, mit Link zu den Bedingungen.
class DealerProfile {
  String id;
  String name;
  String website;
  String terms; // Link zu den Nutzungsbedingungen des Händlers
  String note;
  String origin; // IMPORT, UEBERNOMMEN (aus 0.10.x), EIGEN (selbst eingetragen)
  bool enabled;
  String ackAt; // Datum, an dem der Hinweis auf die Händlerbedingungen bestätigt wurde (leer = vor Abruf zeigen)
  List<DealerLink> pages;
  List<DealerProduct> products;
  DealerProfile({
    required this.id,
    required this.name,
    this.website = '',
    this.terms = '',
    this.note = '',
    this.origin = 'IMPORT',
    this.enabled = false,
    this.ackAt = '',
    List<DealerLink>? pages,
    List<DealerProduct>? products,
  })  : pages = pages ?? [],
        products = products ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'website': website,
        'terms': terms,
        'note': note,
        'origin': origin,
        'enabled': enabled,
        'ackAt': ackAt,
        'pages': [for (final l in pages) l.toJson()],
        'products': [for (final p in products) p.toJson()],
      };
  static DealerProfile fromJson(Map<String, dynamic> j) => DealerProfile(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        website: j['website'] as String? ?? '',
        terms: j['terms'] as String? ?? '',
        note: j['note'] as String? ?? '',
        origin: j['origin'] as String? ?? 'IMPORT',
        enabled: j['enabled'] as bool? ?? false,
        ackAt: j['ackAt'] as String? ?? '',
        pages: ((j['pages'] as List<dynamic>?) ?? []).map((e) => DealerLink.fromJson(e as Map<String, dynamic>)).toList(),
        products:
            ((j['products'] as List<dynamic>?) ?? []).map((e) => DealerProduct.fromJson(e as Map<String, dynamic>)).toList(),
      );
}

/// Händlerprofile aus den gespeicherten Einstellungen. Bis 0.10.x gab es nur die Liste „dealerLinks“: Sie wird
/// als Profil „Bisherige Händlerseiten“ übernommen und bleibt eingeschaltet (B124, U165). Fehlt beides, gibt es
/// keine Händlerseiten (U168).
List<DealerProfile> dealerProfilesFromSettingsJson(Map<String, dynamic> j) {
  final ps = j['dealerProfiles'] as List<dynamic>?;
  if (ps != null) return ps.map((e) => DealerProfile.fromJson(e as Map<String, dynamic>)).toList();
  final legacy = ((j['dealerLinks'] as List<dynamic>?) ?? [])
      .map((e) => DealerLink.fromJson(e as Map<String, dynamic>))
      .where((l) => l.url.trim().isNotEmpty)
      .toList();
  if (legacy.isEmpty) return [];
  return [
    DealerProfile(
      id: 'uebernommen',
      name: 'Bisherige Händlerseiten',
      origin: 'UEBERNOMMEN',
      enabled: true,
      note: 'Beim Update auf 0.11.0 aus den bisherigen Einstellungen übernommen.',
      pages: legacy,
    ),
  ];
}

const procurementLabels = {'LOKAL': 'Lokal – Händler, Münzen und Barren', 'ONLINE': 'Online – Aktie, ETF/ETC, Goldkonto'};
const densityLabels = {'STANDARD': 'Standard', 'KOMPAKT': 'Kompakt'};

const themeLabels = {
  'SYSTEM': 'wie System (hell: Klassik, dunkel: Nachtblau)',
  'KLASSIK': 'Klassik (hell)',
  'NACHTBLAU': 'Nachtblau (dunkel)',
  'DUNKELWALD': 'Dunkelwald (dunkel, mit Bild)',
  'KONTRAST': 'Hoher Kontrast',
  // ab 0.7.2 aus Heimora
  'ABENDGLUT': 'Abendglut (dunkles Orange, mit Golden Gate)',
  'SCHIEFER': 'Schiefer (mitteldunkles Grau)',
  'GLETSCHER': 'Gletscher (mitteldunkles Hellblau)',
  'LAVENDEL': 'Lavendel (mitteldunkles Violett)',
};
const backgroundLabels = {
  'KEIN': 'kein Bild',
  'WALD': 'Wald & See',
  'BERGE': 'Berge',
  'GOLDENGATE': 'Golden Gate bei Sonnenuntergang',
  'EIGEN': 'eigenes Bild',
};
const tileStyleLabels = {'SCHLICHT': 'Schlicht', 'MODERN': 'Modern', 'PLASTISCH': '3D'};

/// Listen-Zeitraum (ab 0.5.1) für die Veränderung je Wert.
const listPeriods = ['1T', '1W', '1M', '1J'];

const newsSourceLabels = {
  'YAHOO': 'Yahoo Finance (Schlagzeilen je Kürzel)',
  'EQS': 'EQS News (Ad-hoc- und Unternehmensmeldungen)',
  'GOOGLE': 'Google News (deutsche Presse)',
  'FINNHUB': 'Finnhub (eigener API-Schlüssel)',
  'ALPHAVANTAGE': 'Alpha Vantage mit Stimmungswert (eigener API-Schlüssel)',
};

const newsScopeLabels = {'ALLE': 'Portfolio und Favoriten', 'PORTFOLIO': 'nur Portfolio', 'FAVORITEN': 'nur Favoriten'};

/// Vergleichsindizes (Yahoo-Symbole). MSCI World über den iShares-Core-ETF in EUR (Xetra).
const defaultBenchmark = 'VWCE.DE';

// Yahoo liefert „close“, nicht „adjclose“: Ausschüttungen werden nicht reinvestiert.
const benchmarkLabels = {
  defaultBenchmark: 'FTSE All-World (Vanguard, thesaurierend, EUR)',
  'VGWL.DE': 'FTSE All-World (Vanguard, ausschüttend, EUR)',
  'IUSQ.DE': 'MSCI ACWI (iShares, thesaurierend, EUR)',
  'SPYI.DE': 'MSCI ACWI IMI (SPDR, thesaurierend, EUR)',
  'EUNL.DE': 'MSCI World (iShares Core, thesaurierend, EUR)',
  'IS3N.DE': 'MSCI Emerging Markets IMI (iShares, EUR)',
  'EUNK.DE': 'MSCI Europe (iShares, EUR)',
  'SXR8.DE': 'S&P 500 (iShares, thesaurierend, EUR)',
  '^GDAXI': 'DAX (Performanceindex)',
  '^STOXX': 'STOXX Europe 600',
  '^STOXX50E': 'EURO STOXX 50',
  '^GSPC': 'S&P 500',
  '^NDX': 'Nasdaq 100',
  '^N225': 'Nikkei 225',
  '^FTSE': 'FTSE 100',
  'ACWI': 'MSCI ACWI (iShares, ausschüttend, USD)',
  'URTH': 'MSCI World (iShares ETF, USD)',
};

const tradingViewLabels = {
  'AUS': 'Aus',
  'BROWSER': 'Im Browser öffnen',
  'EINGEBETTET': 'Eingebettet (nur Android, sonst Browser)',
};

class PositionValue {
  final String instrumentId;
  final double quantity;
  final double? price;
  final double value;
  final String method; // KURS, MANUELL, STICHTAG, ABGELEITET, GESCHAETZT, SPOT, FEHLT
  const PositionValue(this.instrumentId, this.quantity, this.price, this.value, this.method);

  Map<String, dynamic> toJson() => {
        'instrumentId': instrumentId,
        'quantity': quantity,
        'price': price,
        'value': value,
        'method': method,
      };

  static PositionValue fromJson(Map<String, dynamic> j) => PositionValue(
        j['instrumentId'] as String,
        (j['quantity'] as num).toDouble(),
        (j['price'] as num?)?.toDouble(),
        (j['value'] as num).toDouble(),
        j['method'] as String,
      );
}

class HistoryPoint {
  final DateTime date;
  final double value;
  final double invested;
  final double income;
  final List<PositionValue> positions;
  final double bought; // kumulierte Käufe inkl. Gebühren
  final double sold; // kumulierte Verkaufserlöse nach Gebühren
  // ab 0.9.0 (F1/F4/Z3)
  final double heldCost; // Investiert: Einstand der gehaltenen Stücke (Ø-Kosten inkl. Kaufgebühren)
  final double realized; // kumulierter realisierter Gewinn/Verlust aus Verkäufen
  final double? replacement; // Wiederbeschaffungswert (nur berechnet, wenn angefordert)
  const HistoryPoint(this.date, this.value, this.invested, this.income, this.positions,
      [this.bought = 0, this.sold = 0, this.heldCost = 0, this.realized = 0, this.replacement]);

  double get gain => value - invested + income;

  Map<String, dynamic> toJson() => {
        'date': isoDay(date),
        'value': value,
        'invested': invested,
        'income': income,
        'bought': bought,
        'sold': sold,
        'heldCost': heldCost,
        'realized': realized,
        if (replacement != null) 'replacement': replacement,
        'positions': positions.map((p) => p.toJson()).toList(),
      };

  static HistoryPoint fromJson(Map<String, dynamic> j) => HistoryPoint(
        parseDay(j['date'] as String),
        (j['value'] as num).toDouble(),
        (j['invested'] as num).toDouble(),
        (j['income'] as num).toDouble(),
        ((j['positions'] as List<dynamic>?) ?? [])
            .map((e) => PositionValue.fromJson(e as Map<String, dynamic>))
            .toList(),
        (j['bought'] as num?)?.toDouble() ?? 0,
        (j['sold'] as num?)?.toDouble() ?? 0,
        (j['heldCost'] as num?)?.toDouble() ?? 0,
        (j['realized'] as num?)?.toDouble() ?? 0,
        (j['replacement'] as num?)?.toDouble(),
      );
}

const kindLabels = {
  'AKTIE': 'Aktie',
  'ETF': 'ETF',
  'ETC': 'ETC',
  'FONDS': 'Fonds',
  'EDELMETALL': 'Edelmetall (physisch)',
  'ROHSTOFF': 'Rohstoff (Terminkurs)',
  'KRYPTO': 'Kryptowährung',
  'SONSTIGES': 'Sonstiges',
};

const valuationLabels = {
  'KURS': 'Börsenkurs',
  'METALL': 'aus Metallpreis ableiten',
  'MANUELL': 'nur manuelle Werte',
};

const metalShort = {'GOLD': 'Au', 'SILBER': 'Ag', 'PLATIN': 'Pt', 'PALLADIUM': 'Pd', 'KUPFER': 'Cu'};
const metalLabels = {'GOLD': 'Gold', 'SILBER': 'Silber', 'PLATIN': 'Platin', 'PALLADIUM': 'Palladium', 'KUPFER': 'Kupfer'};

const txnLabels = {'KAUF': 'Kauf', 'VERKAUF': 'Verkauf', 'DIVIDENDE': 'Dividende', 'GEBUEHR': 'Gebühr'};

const priceKindLabels = {'ANKAUF': 'Ankauf (Händler kauft)', 'VERKAUF': 'Verkauf (Händler verkauft)', 'MITTE': 'Mittelwert', 'KURS': 'Kurs/Wert'};

const methodLabels = {
  'KURS': 'Kurs',
  'MANUELL': 'manuell',
  'STICHTAG': 'Stichtag',
  'ABGELEITET': 'abgeleitet',
  'GESCHAETZT': 'geschätzt',
  'INTERPOLIERT': 'zwischen Stichtagen',
  'FORTGESCHRIEBEN': 'letzter Stichtag fortgeschrieben',
  'UEBERTRAGEN': 'Entwicklung anderer Größen übertragen',
  'PAUSCHAL': 'Pauschalabweichung',
  'ONLINE': 'Online-Preis',
  'SPOT': 'Metallwert',
  'FEHLT': 'fehlt',
};

// Ab 0.6.0 ohne Wirkung (Bewertung folgt immer den Stichtagen); nur noch für alte Sicherungen.
const metalModeLabels = {
  'DURCHSCHNITT': 'Durchschnitt aller Stichtage',
  'INTERPOLATION': 'Interpolation zwischen Stichtagen',
};

const metalBasisLabels = {'ANKAUF': 'Ankaufswert', 'VERKAUF': 'Verkaufswert', 'MITTE': 'Mittelwert', 'SPOT': 'Metallwert (Spot)'};

const pointsPerYearLabels = {1: '1 (jährlich)', 2: '2 (halbjährlich)', 4: '4 (quartalsweise)', 12: '12 (monatlich)', 52: '52 (wöchentlich)', 365: 'täglich'};

String fmtNum(double v, {int digits = 2}) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(digits);
  final parts = s.split('.');
  final intPart = parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write('.');
    buf.write(intPart[i]);
  }
  final dec = parts.length > 1 ? ',${parts[1]}' : '';
  return '${neg ? '−' : ''}$buf$dec';
}

String fmtEur(double? v) => v == null ? '–' : '${fmtNum(v)} €';

String fmtPct(double? v) => v == null ? '–' : '${v >= 0 ? '+' : ''}${fmtNum(v * 100, digits: 1)} %';
