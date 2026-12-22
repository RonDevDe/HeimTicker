// Rastergrößen, Mindestgröße, Packen (ab 0.8.0) – dieselben Fälle wie reference/test_core.py. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/models.dart';

void main() {
  test('Zwölf Größen, Mindestgröße je Typ, Inhaltsstufe, Schriftfaktor', () {
    expect(allCells.length, 12);
    expect(parseCells('3x2'), (3, 2));
    expect(parseCells('9x0'), (4, 1));
    expect(parseCells('x'), (2, 2));
    expect(cellsFit('KURSCHART', '4x1'), isFalse);
    for (final type in ['KURSCHART', 'PORTFOLIO_CHART', 'PORTFOLIO_BENCH', 'KURS_BENCH',
      'VERGLEICH', 'ANALYSE', 'SPEZIAL', 'FIRMA', 'ONLINE']) {
      for (final cells in allCells) {
        final (w, h) = parseCells(cells);
        expect(cellsFit(type, cells), w >= 3 && h >= 3, reason: '$type $cells');
      }
      expect(cellsFit(type, tileRecommendedCells[type]!), isTrue);
      expect(TileConfig.fromJson({'id': 'alt', 'type': type, 'cells': '2x2'}).cells, '3x3');
    }
    expect(cellsFit('NACHRICHTEN', '2x4'), isFalse);
    expect(fitCells('NACHRICHTEN', '2x1'), '3x2');
    expect(fitCells('EINZELWERT', '2x1'), '2x1');
    expect(['4x1', '2x2', '4x2', '3x3', '4x4'].map(sizeForCells).toList(), ['S', 'M', 'M', 'L', 'L']);
    expect(tileFontFactor('AUTO', '2x1'), 0.92);
    expect(tileFontFactor('AUTO', '4x3'), 1.12);
    expect(tileFontFactor('L', '2x1'), 1.15);
  });

  test('Packen ins Raster von links oben', () {
    String s(List<TilePlace> p) => p.map((e) => '${e.x},${e.y},${e.w},${e.h}').join(' ');
    expect(s(packTiles([(2, 1), (2, 2), (2, 1), (4, 2)], 4)), '0,0,2,1 2,0,2,2 0,1,2,1 0,2,4,2');
    expect(s(packTiles([(4, 1), (3, 1), (2, 1)], 4)), '0,0,4,1 0,1,3,1 0,2,2,1');
  });

  test('Alte Kachel zu klein → auf Mindestgröße angehoben, Titel-Optionen mit Standardwerten', () {
    final t = TileConfig.fromJson({'id': 'n', 'type': 'NACHRICHTEN', 'cells': '2x1'});
    expect(t.cells, '3x2');
    expect(t.size, 'M');
    expect(t.showTitle, isTrue);
    expect(t.titleSize, 'M');
    expect(t.fontSize, 'AUTO');
  });
}
