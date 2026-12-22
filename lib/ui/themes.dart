// App-Designs (Klassik, Nachtblau, Dunkelwald, Hoher Kontrast, ab 0.7.2 Abendglut, Schiefer, Gletscher, Lavendel;
// System) und Hintergrund der Übersicht.
// Farben aus lib/core/style.dart – dieselben Werte nutzen die Widgets.

import 'dart:io';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/style.dart';
import '../core/store.dart';

Color hx(String hex, [double alpha = 1]) =>
    Color(0xFF000000 | parseHex(hex)).withAlpha((alpha.clamp(0.0, 1.0) * 255).round());

/// Zusatzfarben des Designs (Plus/Minus/Warnung, Kachelfläche).
class HtColors extends ThemeExtension<HtColors> {
  final Color up, down, warn, panel, line, sec;
  final double panelAlpha;
  final String paletteId;
  const HtColors(
      {required this.up,
      required this.down,
      required this.warn,
      required this.panel,
      required this.line,
      required this.sec,
      required this.panelAlpha,
      required this.paletteId});

  @override
  HtColors copyWith({Color? up, Color? down}) => HtColors(
      up: up ?? this.up,
      down: down ?? this.down,
      warn: warn,
      panel: panel,
      line: line,
      sec: sec,
      panelAlpha: panelAlpha,
      paletteId: paletteId);

  @override
  HtColors lerp(ThemeExtension<HtColors>? other, double t) => t < 0.5 || other is! HtColors ? this : other;
}

HtColors? htColors(BuildContext context) => Theme.of(context).extension<HtColors>();

ThemeData buildTheme(Palette p, {bool compact = false}) {
  final brightness = p.dark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme.fromSeed(seedColor: hx(p.accent), brightness: brightness).copyWith(
    primary: hx(p.accent),
    onPrimary: p.dark ? hx(p.bg) : Colors.white,
    surface: hx(p.surface),
    onSurface: hx(p.text),
    onSurfaceVariant: hx(p.sec),
    outline: hx(p.line),
    outlineVariant: hx(p.line),
    error: hx(p.down),
    surfaceContainerLowest: hx(p.bg),
    surfaceContainerLow: hx(p.surface),
    surfaceContainer: hx(p.panel),
    surfaceContainerHigh: hx(p.panel),
    surfaceContainerHighest: hx(p.panel),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    visualDensity: compact ? VisualDensity.compact : null,
    listTileTheme: compact ? const ListTileThemeData(dense: true, minVerticalPadding: 2) : null,
    colorScheme: scheme,
    scaffoldBackgroundColor: hx(p.bg),
    canvasColor: hx(p.surface),
    dividerColor: hx(p.line),
    appBarTheme: AppBarTheme(backgroundColor: hx(p.surface), foregroundColor: hx(p.text), surfaceTintColor: Colors.transparent),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: hx(p.surface), indicatorColor: hx(p.accent, 0.25)),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: hx(p.surface), indicatorColor: hx(p.accent, 0.25)),
    extensions: [
      HtColors(
          up: hx(p.up),
          down: hx(p.down),
          warn: hx(p.warn),
          panel: hx(p.panel),
          line: hx(p.line),
          sec: hx(p.sec),
          panelAlpha: p.panelAlpha,
          paletteId: p.id),
    ],
  );
}

/// Hell-/Dunkel-Theme und Modus aus den Einstellungen.
(ThemeData, ThemeData, ThemeMode) themesFor(Settings s) {
  final c = s.density == 'KOMPAKT';
  if (s.theme == 'SYSTEM') {
    return (buildTheme(palettes['KLASSIK']!, compact: c), buildTheme(palettes['NACHTBLAU']!, compact: c), ThemeMode.system);
  }
  final t = buildTheme(paletteFor(s.theme), compact: c);
  return (t, t, palettes[s.theme]?.dark == true ? ThemeMode.dark : ThemeMode.light);
}

const backgroundAssets = {
  'WALD': 'assets/backgrounds/wald_see.jpg',
  'BERGE': 'assets/backgrounds/berge.jpg',
  'GOLDENGATE': 'assets/backgrounds/golden_gate.jpg', // ab 0.7.2
};

/// Effektiver Hintergrund: „kein Bild“ heißt bei Dunkelwald das Waldbild, bei Abendglut die Golden Gate.
String effectiveBackground(Settings s) => s.background == 'KEIN' ? defaultBackgroundFor(s.theme) : s.background;

ImageProvider? backgroundImage(Settings s) {
  final b = effectiveBackground(s);
  if (b == 'EIGEN') {
    if (s.backgroundPath.isEmpty) return null;
    final f = File(s.backgroundPath);
    return f.existsSync() ? FileImage(f) : null;
  }
  final a = backgroundAssets[b];
  return a == null ? null : AssetImage(a);
}

/// Hintergrundbild mit Abdunkelung (bzw. Aufhellung im hellen Design) hinter der Übersicht.
class DashboardBackground extends StatelessWidget {
  final Widget child;
  final Settings? settingsOverride; // für die Vorschau in den Einstellungen
  const DashboardBackground({super.key, required this.child, this.settingsOverride});

  @override
  Widget build(BuildContext context) {
    final s = settingsOverride ?? appStore.settings;
    final img = backgroundImage(s);
    if (img == null) return child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(fit: StackFit.expand, children: [
      Image(image: img, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
      ColoredBox(color: (dark ? Colors.black : Colors.white).withAlpha((s.backgroundDim * 255).round())),
      child,
    ]);
  }
}

/// Kachelrahmen je Kachelstil (Schlicht, Modern, 3D); mit Hintergrundbild halbtransparent.
BoxDecoration tileDecoration(BuildContext context, {String? style, bool overImage = false, Color? color}) {
  final c = htColors(context);
  final theme = Theme.of(context);
  final base = color ?? c?.panel ?? theme.colorScheme.surfaceContainer;
  final alpha = overImage ? (c?.panelAlpha ?? 0.85) : 1.0;
  final fill = color != null ? base : base.withAlpha((alpha * 255).round());
  final line = c?.line ?? theme.dividerColor;
  switch (style ?? appStore.settings.tileStyle) {
    case 'SCHLICHT':
      return BoxDecoration(color: fill, borderRadius: BorderRadius.circular(6), border: Border.all(color: line));
    case 'PLASTISCH':
      final hsl = HSLColor.fromColor(fill);
      return BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            hsl.withLightness((hsl.lightness + 0.07).clamp(0.0, 1.0)).toColor().withAlpha(fill.alpha),
            hsl.withLightness((hsl.lightness - 0.04).clamp(0.0, 1.0)).toColor().withAlpha(fill.alpha),
          ],
        ),
        border: Border.all(color: Colors.white.withAlpha(theme.brightness == Brightness.dark ? 28 : 160)),
        boxShadow: [
          BoxShadow(color: Colors.black.withAlpha(90), blurRadius: 14, offset: const Offset(0, 6)),
          BoxShadow(color: Colors.black.withAlpha(40), blurRadius: 2, offset: const Offset(0, 1)),
        ],
      );
    default: // MODERN
      return BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: line.withAlpha(120)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(30), blurRadius: 8, offset: const Offset(0, 2))],
      );
  }
}
