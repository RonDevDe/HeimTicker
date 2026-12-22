// Ab 0.9.0 (F7): Inhalt × Darstellung ↔ Kachel-Typ; bestehende Kacheln werden ohne Umbau erkannt.

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/lists.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/tile_kinds.dart';

void main() {
  test('Diagramm nach Ampel schaltet versteckten Verlauf wieder ein', () {
    final tile = TileConfig(id: 'a', type: 'EINZELWERT', layout: 'ZEILEN');
    applyTileKind(tile, 'WERT', 'AMPEL');
    expect(tile.showChart, isFalse);
    applyTileKind(tile, 'WERT', 'CHART');
    expect(tile.showChart, isTrue);
    expect(tile.layout, 'STANDARD');
  });

  test('Alle bisherigen Typen haben Inhalt und Darstellung', () {
    for (final type in ['PORTFOLIO', 'PORTFOLIO_CHART', 'POSITIONEN', 'EINZELWERT', 'KURSCHART', 'FAVORITEN',
      'NACHRICHTEN', 'ANALYSE', 'VERGLEICH', 'LISTE']) {
      final t = TileConfig(id: 'x', type: type, instrumentId: type == 'VERGLEICH' || type == 'LISTE' ? 'g1' : '');
      final (c, d) = tileKindOf(t);
      expect(tileTypeFor(c, d, listId: t.instrumentId), type, reason: type);
    }
  });

  test('Nicht passende Kombinationen sind gesperrt', () {
    expect(tileTypeFor('NACHRICHTEN', 'CHART'), isNull);
    expect(tileTypeFor('PORTFOLIO', 'ANALYSE'), isNull);
    expect(tileTypeFor('LISTE', 'BENCHMARK', listId: listBestand), isNull);
    expect(tileTypeFor('LISTE', 'BENCHMARK', listId: 'g1'), 'VERGLEICH');
    expect(tileTypeFor('PORTFOLIO', 'BENCHMARK'), 'PORTFOLIO_BENCH');
    expect(tileTypeFor('WERT', 'AMPEL'), 'AMPEL');
    // ab 0.9.0 (Z9): neue Kachel-Arten aus Mockup 12
    for (final (c, type) in [('ONLINE', 'ONLINE'), ('METALL', 'EDELMETALL'), ('BERICHTE', 'BERICHTE'), ('WISSEN', 'WISSEN')]) {
      expect(tileTypeFor(c, 'UEBERSICHT'), type);
      expect(tileTypeFor(c, 'CHART'), isNull);
      expect(tileKindOf(TileConfig(id: 'x', type: type)), (c, 'UEBERSICHT'));
    }
    expect(tileTypeFor('WERT', 'FUNDAMENTAL'), 'FUNDAMENTAL');
    expect(tileTypeFor('PORTFOLIO', 'FUNDAMENTAL'), isNull);
  });

  test('Umstellen behält Wert und setzt passende Liste', () {
    final t = TileConfig(id: 'x', type: 'EINZELWERT', instrumentId: 'amd');
    applyTileKind(t, 'WERT', 'BENCHMARK');
    expect((t.type, t.instrumentId), ('KURS_BENCH', 'amd'));
    applyTileKind(t, 'FAVORITEN', 'DETAIL');
    expect((t.type, t.instrumentId), ('LISTE', listFavoriten));
    expect(tileKindOf(t), ('FAVORITEN', 'DETAIL'));
    applyTileKind(t, 'PORTFOLIO', 'UEBERSICHT');
    expect((t.type, t.instrumentId), ('PORTFOLIO', ''));
  });

  test('Kachel mit Umfang und Details lesen und schreiben', () {
    final t = TileConfig(id: 'x', type: 'PORTFOLIO', scope: 'Edelmetalle', details: ['VERKAUFSWERT', 'GEWICHT']);
    final r = TileConfig.fromJson(t.toJson());
    expect(r.scope, 'Edelmetalle');
    expect(r.details, ['VERKAUFSWERT', 'GEWICHT']);
    expect(TileConfig.fromJson({'id': 'a', 'type': 'PORTFOLIO'}).details, defaultTileDetails);
    expect(cellsFit('PORTFOLIO_BENCH', '2x1'), isFalse);
  });
}
