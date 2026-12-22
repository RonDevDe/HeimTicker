// Designs (ab 0.7.2): jede Palette erfüllt die Kontrastregeln nach WCAG. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/style.dart';

void main() {
  test('Alle Designs gut lesbar (Text, Nebentext, Akzent, Plus/Minus auf Kacheln)', () {
    for (final p in palettes.values) {
      expect(contrastRatio(p.text, p.bg), greaterThanOrEqualTo(4.5), reason: '${p.id} Text');
      expect(contrastRatio(p.sec, p.panel), greaterThanOrEqualTo(4.5), reason: '${p.id} Nebentext');
      expect(contrastRatio(p.accent, p.panel), greaterThanOrEqualTo(3.0), reason: '${p.id} Akzent');
      expect(contrastRatio(p.up, p.panel), greaterThanOrEqualTo(3.0), reason: '${p.id} Plus');
      expect(contrastRatio(p.down, p.panel), greaterThanOrEqualTo(3.0), reason: '${p.id} Minus');
    }
  });

  test('Abendglut bringt das Golden-Gate-Bild mit', () {
    expect(defaultBackgroundFor('ABENDGLUT'), 'GOLDENGATE');
    expect(defaultBackgroundFor('DUNKELWALD'), 'WALD');
    expect(defaultBackgroundFor('KLASSIK'), 'KEIN');
  });
}
