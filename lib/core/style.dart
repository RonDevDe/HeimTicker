// Designs (aus Heimora übernommen) und Widget-Stil – reine Daten ohne Flutter,
// damit App, Android-Widget und KDE-Plasmoid dieselben Farben bekommen.
// Spiegel in reference/hometicker_core.py (luminance, contrast, resolve_tile_style).

import 'dart:math' as math;

import 'models.dart';

class Palette {
  final String id;
  final bool dark;
  final String bg, surface, panel, text, sec, accent, up, down, warn, line;
  final double panelAlpha; // Deckkraft der Kacheln über einem Hintergrundbild
  const Palette(this.id, this.dark,
      {required this.bg,
      required this.surface,
      required this.panel,
      required this.text,
      required this.sec,
      required this.accent,
      required this.up,
      required this.down,
      required this.warn,
      required this.line,
      this.panelAlpha = 1.0});
}

const palettes = {
  'KLASSIK': Palette('KLASSIK', false,
      bg: '#F3F2F1', surface: '#FAF9F8', panel: '#FFFFFF', text: '#201F1E', sec: '#605E5C',
      accent: '#0F6CBD', up: '#107C10', down: '#C50F1F', warn: '#8A4B00', line: '#E1DFDD', panelAlpha: 0.92),
  'NACHTBLAU': Palette('NACHTBLAU', true,
      bg: '#0B1A2E', surface: '#0F2138', panel: '#132741', text: '#E6EDF5', sec: '#9FB3C8',
      accent: '#7CC4FF', up: '#5FD38D', down: '#FF8A80', warn: '#F0A35E', line: '#22385A', panelAlpha: 0.82),
  'DUNKELWALD': Palette('DUNKELWALD', true,
      bg: '#0E1F17', surface: '#11261C', panel: '#10281C', text: '#E4EFE7', sec: '#A9C4B0',
      accent: '#8FD19E', up: '#7FD89A', down: '#FF9B8A', warn: '#F0C48A', line: '#2A4A38', panelAlpha: 0.62),
  'KONTRAST': Palette('KONTRAST', true,
      bg: '#000000', surface: '#000000', panel: '#0A0A0A', text: '#FFFFFF', sec: '#E6E6E6',
      accent: '#FFD400', up: '#4CFF7A', down: '#FF6B6B', warn: '#FFD400', line: '#FFFFFF', panelAlpha: 1.0),
  // ab 0.7.2: Designs aus Heimora – Abendglut (dunkles Orange, Golden-Gate-Bild) und drei mitteldunkle.
  // Kontrast nach WCAG geprüft: Text ≥ 11 : 1, Nebentext und Akzent auf Kacheln ≥ 6 : 1.
  'ABENDGLUT': Palette('ABENDGLUT', true,
      bg: '#22120A', surface: '#2A160C', panel: '#33190E', text: '#FBEDE0', sec: '#E0BC9E',
      accent: '#FF9A3D', up: '#8FDB8A', down: '#FF8F85', warn: '#FFCB6B', line: '#55301B', panelAlpha: 0.70),
  'SCHIEFER': Palette('SCHIEFER', true,
      bg: '#2A2E33', surface: '#30353B', panel: '#373D44', text: '#EDF0F2', sec: '#BAC3CC',
      accent: '#8CC6FF', up: '#7FD89A', down: '#FF9B8A', warn: '#F0C48A', line: '#4B535C', panelAlpha: 0.85),
  'GLETSCHER': Palette('GLETSCHER', true,
      bg: '#1B3347', surface: '#203B52', panel: '#26445E', text: '#ECF5FB', sec: '#B8D2E5',
      accent: '#A6E6FF', up: '#86E3A6', down: '#FFA399', warn: '#FFD48F', line: '#3B5B77', panelAlpha: 0.85),
  'LAVENDEL': Palette('LAVENDEL', true,
      bg: '#29233E', surface: '#302948', panel: '#372F53', text: '#F2EDFA', sec: '#CEC3E6',
      accent: '#CBAAFF', up: '#8EDCA5', down: '#FF9EAB', warn: '#F5C98A', line: '#4D4371', panelAlpha: 0.85),
};

/// SYSTEM: hell → Klassik, dunkel → Nachtblau (wie Heimora).
Palette paletteFor(String theme, {bool systemDark = false}) {
  if (theme == 'SYSTEM') return palettes[systemDark ? 'NACHTBLAU' : 'KLASSIK']!;
  return palettes[theme] ?? palettes['KLASSIK']!;
}

/// Standard-Hintergrund je Design (Dunkelwald bringt sein Waldbild mit, Abendglut ab 0.7.2 die Golden Gate).
String defaultBackgroundFor(String theme) => switch (theme) {
      'DUNKELWALD' => 'WALD',
      'ABENDGLUT' => 'GOLDENGATE',
      _ => 'KEIN',
    };

int parseHex(String hex) {
  final h = hex.replaceFirst('#', '');
  return int.tryParse(h.length == 6 ? h : '000000', radix: 16) ?? 0;
}

String toHex(int rgb) => '#${(rgb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Relative Leuchtdichte nach WCAG 2.x.
double luminance(String hex) {
  final v = parseHex(hex);
  double ch(int c) {
    final s = c / 255.0;
    return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * ch((v >> 16) & 0xFF) + 0.7152 * ch((v >> 8) & 0xFF) + 0.0722 * ch(v & 0xFF);
}

double contrastRatio(String a, String b) {
  final la = luminance(a), lb = luminance(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// Farbe a mit Deckkraft alpha über Farbe b.
String blend(String a, double alpha, String b) {
  final x = parseHex(a), y = parseHex(b);
  int mix(int s) => (((x >> s) & 0xFF) * alpha + ((y >> s) & 0xFF) * (1 - alpha)).round();
  return toHex((mix(16) << 16) | (mix(8) << 8) | mix(0));
}

/// Heller oder dunkler Text – je nachdem, was auf dem Hintergrund besser lesbar ist.
String autoText(String bg) => contrastRatio('#FFFFFF', bg) >= contrastRatio('#111111', bg) ? '#FFFFFF' : '#111111';

/// Schlechtester Kontrast über hellem und dunklem Hintergrundbild (Prüfung im Widget-Editor).
double worstContrast(String text, String bg, double alpha) => math.min(
      contrastRatio(text, blend(bg, alpha, '#FFFFFF')),
      contrastRatio(text, blend(bg, alpha, '#000000')),
    );

/// Aufgelöster Stil einer Kachel für App, Android und KDE.
Map<String, dynamic> resolveTileStyle(TileConfig t, Settings s) {
  final app = paletteFor(s.theme, systemDark: true);
  String bg;
  Palette pal;
  switch (t.look) {
    case 'HELL':
      pal = palettes['KLASSIK']!;
      bg = pal.panel;
    case 'DUNKEL':
      pal = palettes['NACHTBLAU']!;
      bg = pal.panel;
    case 'EIGEN':
      bg = t.bgColor;
      pal = luminance(bg) > 0.4 ? palettes['KLASSIK']! : palettes['NACHTBLAU']!;
    default:
      pal = app;
      bg = app.panel;
  }
  final text = switch (t.textMode) {
    'HELL' => '#FFFFFF',
    'DUNKEL' => '#111111',
    _ => t.look == 'APP' ? pal.text : autoText(bg),
  };
  final darkText = luminance(text) < 0.3;
  final sec = t.look == 'APP' ? pal.sec : (darkText ? '#4A4A4A' : '#C8D2DC');
  return {
    'look': t.look,
    'bg': bg,
    'alpha': t.alpha,
    'text': text,
    'sec': sec,
    'accent': t.accent.isNotEmpty ? t.accent : pal.accent,
    // Plus/Minus an die Textfarbe anpassen, damit sie auf hellem und dunklem Grund lesbar bleiben
    'up': darkText ? '#107C10' : '#5FD38D',
    'down': darkText ? '#C50F1F' : '#FF8A80',
    'layout': t.layout,
    'cells': fitCells(t.type, t.cellsOrDefault),
    'showChart': t.showChart,
    // ab 0.8.0: Titel und Schrift (App, Android, KDE)
    'showTitle': t.showTitle,
    'titleSize': t.titleSize,
    'fontSize': t.fontSize,
    'compactHeader': t.compactHeader,
    'fontFactor': tileFontFactor(t.fontSize, fitCells(t.type, t.cellsOrDefault)),
    'titleFactor': tileTitleFactor(t.titleSize),
    'contrast': (worstContrast(text, bg, t.alpha) * 10).round() / 10,
  };
}
