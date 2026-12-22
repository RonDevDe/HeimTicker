// Widget-Editor in drei Schritten (ab 0.9.0, F7): 1. Inhalt – was?, 2. Darstellung – wie?, 3. Format.
// Der gespeicherte Kachel-Typ bleibt wie bisher (Android, KDE und alte Sicherungen verstehen ihn); Inhalt und
// Darstellung werden daraus abgeleitet. Bestehende Kacheln sind damit ohne Umbau im neuen Editor bearbeitbar.

import 'lists.dart';
import 'models.dart';

const tileContents = {
  'PORTFOLIO': 'Portfolio',
  'FAVORITEN': 'Favoriten',
  'LISTE': 'Listengruppe',
  'WERT': 'Einzelwert',
  'NACHRICHTEN': 'Nachrichten',
  // ab 0.9.0 (Z9, Mockup 12)
  'ONLINE': 'Online-Abfrage',
  'METALL': 'Edelmetall',
  'BERICHTE': 'Berichte',
  'WISSEN': 'Wissen',
};

const tileDisplays = {
  'UEBERSICHT': 'Übersicht',
  'DETAIL': 'Detailliert',
  'CHART': 'Einzelchart',
  'BENCHMARK': 'Chart gegen Benchmark',
  'ANALYSE': 'Analyse-Chart (50/200 Tage)',
  'AMPEL': 'Indikator-Ampel',
  'FUNDAMENTAL': 'Fundamentaldaten',
};

const tileDisplayHints = {
  'UEBERSICHT': 'Kennzahlen oder Liste mit Veränderung',
  'DETAIL': 'Zeile je Position mit gewählten Kennzahlen',
  'CHART': 'Verlauf im gewählten Zeitraum',
  'BENCHMARK': 'Start = 100, gegen den Vergleichsindex aus den Einstellungen',
  'ANALYSE': 'Kurs mit gleitenden Durchschnitten',
  'AMPEL': 'Kaufen/Halten/Verkaufen aus den Indikatoren',
  'FUNDAMENTAL': 'Umsatz, Margen, Eigenkapitalquote (US-Firmen, SEC), Beta',
};

/// Inhalt und Darstellung einer gespeicherten Kachel.
(String, String) tileKindOf(TileConfig t) => switch (t.type) {
      'PORTFOLIO' => ('PORTFOLIO', 'UEBERSICHT'),
      'POSITIONEN' => ('PORTFOLIO', 'DETAIL'),
      'PORTFOLIO_CHART' => ('PORTFOLIO', 'CHART'),
      'PORTFOLIO_BENCH' => ('PORTFOLIO', 'BENCHMARK'),
      'FAVORITEN' => ('FAVORITEN', 'UEBERSICHT'),
      'LISTE' => t.instrumentId == listFavoriten || t.instrumentId.isEmpty ? ('FAVORITEN', 'DETAIL') : ('LISTE', 'UEBERSICHT'),
      'VERGLEICH' => ('LISTE', 'BENCHMARK'),
      'EINZELWERT' => ('WERT', 'UEBERSICHT'),
      'KURSCHART' => ('WERT', 'CHART'),
      'KURS_BENCH' => ('WERT', 'BENCHMARK'),
      'ANALYSE' => ('WERT', 'ANALYSE'),
      'AMPEL' => ('WERT', 'AMPEL'),
      'FUNDAMENTAL' => ('WERT', 'FUNDAMENTAL'),
      'ONLINE' => ('ONLINE', 'UEBERSICHT'),
      'EDELMETALL' => ('METALL', 'UEBERSICHT'),
      'BERICHTE' => ('BERICHTE', 'UEBERSICHT'),
      'WISSEN' => ('WISSEN', 'UEBERSICHT'),
      _ => ('NACHRICHTEN', 'UEBERSICHT'),
    };

/// Kachel-Typ für Inhalt und Darstellung; null = Kombination nicht möglich (im Editor ausgegraut).
/// [listId]: gewählte Liste bei Inhalt LISTE (feste Listen haben keinen Benchmark-Vergleich).
String? tileTypeFor(String content, String display, {String listId = ''}) => switch ((content, display)) {
      ('PORTFOLIO', 'UEBERSICHT') => 'PORTFOLIO',
      ('PORTFOLIO', 'DETAIL') => 'POSITIONEN',
      ('PORTFOLIO', 'CHART') => 'PORTFOLIO_CHART',
      ('PORTFOLIO', 'BENCHMARK') => 'PORTFOLIO_BENCH',
      ('FAVORITEN', 'UEBERSICHT') => 'FAVORITEN',
      ('FAVORITEN', 'DETAIL') => 'LISTE',
      ('LISTE', 'UEBERSICHT') => 'LISTE',
      ('LISTE', 'BENCHMARK') => listId.isEmpty || isFixedList(listId) ? null : 'VERGLEICH',
      ('WERT', 'UEBERSICHT') => 'EINZELWERT',
      ('WERT', 'CHART') => 'KURSCHART',
      ('WERT', 'BENCHMARK') => 'KURS_BENCH',
      ('WERT', 'ANALYSE') => 'ANALYSE',
      ('WERT', 'AMPEL') => 'AMPEL',
      ('NACHRICHTEN', 'UEBERSICHT') => 'NACHRICHTEN',
      ('WERT', 'FUNDAMENTAL') => 'FUNDAMENTAL',
      ('ONLINE', 'UEBERSICHT') => 'ONLINE',
      ('METALL', 'UEBERSICHT') => 'EDELMETALL',
      ('BERICHTE', 'UEBERSICHT') => 'BERICHTE',
      ('WISSEN', 'UEBERSICHT') => 'WISSEN',
      _ => null,
    };

/// Warum eine Darstellung ausgegraut ist (für den Hinweis im Editor).
String tileDisplayBlockedReason(String content, String display) => switch ((content, display)) {
      ('LISTE', 'BENCHMARK') => 'nur für eigene Listen (nicht Bestand/Favoriten)',
      (_, 'ANALYSE' || 'AMPEL' || 'FUNDAMENTAL') => 'nur bei Einzelwert',
      ('NACHRICHTEN' || 'ONLINE' || 'METALL' || 'BERICHTE' || 'WISSEN', _) => 'nur als Übersicht',
      ('FAVORITEN' || 'LISTE', 'CHART') => 'Listen haben keinen gemeinsamen Verlauf – „Chart gegen Benchmark“ bei eigener Liste',
      _ => 'für diesen Inhalt nicht möglich',
    };

/// Kachel auf Inhalt/Darstellung umstellen; behält Wert bzw. Liste, wenn passend.
void applyTileKind(TileConfig t, String content, String display, {String? valueId, String? listId}) {
  final lid = listId ?? (content == 'FAVORITEN' ? listFavoriten : t.instrumentId);
  final type = tileTypeFor(content, display, listId: lid) ?? tileTypeFor(content, 'UEBERSICHT', listId: lid)!;
  t.type = type;
  switch (content) {
    case 'PORTFOLIO':
      t.instrumentId = '';
    case 'FAVORITEN':
      t.instrumentId = type == 'LISTE' ? listFavoriten : '';
    case 'LISTE':
      t.instrumentId = lid;
    case 'WERT':
      if (valueId != null) t.instrumentId = valueId;
    case 'NACHRICHTEN':
      if (valueId != null) t.instrumentId = valueId;
    case 'METALL' || 'BERICHTE':
      t.instrumentId = '';
    case 'WISSEN':
      t.instrumentId = valueId ?? ''; // Artikel-ID, '' = Begriff des Tages
    case 'ONLINE':
      if (valueId != null) t.instrumentId = valueId; // zuletzt abgefragter Wert
  }
  if (type == 'AMPEL') t.showChart = false;
  if (const {'KURSCHART', 'PORTFOLIO_CHART', 'PORTFOLIO_BENCH', 'KURS_BENCH', 'VERGLEICH', 'ANALYSE'}.contains(type)) {
    t.showChart = true;
    if (t.layout == 'ZEILEN' || t.layout == 'RASTER') t.layout = 'STANDARD';
  }
}
