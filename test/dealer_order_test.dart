// Händlerpreise nach Höhe geordnet (ab 0.8.1) – dieselben Fälle wie reference/test_core.py. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/dealer_import.dart';

void main() {
  test('Höherer Preis = Händler verkauft, unabhängig von der Beschriftung', () {
    var r = parseDealerPage('<div><a>Goldbarren 10 g Heraeus</a><span>Verkaufen</span><span>1.218,40 €</span>'
        '<span>Kaufen</span><span>1.289,00 €</span></div>');
    expect(r.first.sell, 1289.0);
    expect(r.first.buy, 1218.4);
    r = parseDealerPage('<div><a>Goldbarren 5 g</a><span>Ankauf</span><span>660,00 €</span><span>612,00 €</span></div>');
    expect(r.first.sell, 660.0);
    expect(r.first.buy, 612.0);
    r = parseDealerPage('<div><a>Goldbarren 1 oz</a><span>3.990,00 €</span><span>ab 5 Stück 3.975,00 €</span></div>');
    expect(r.first.sell, 3990.0);
    expect(r.first.buy, isNull);
    expect(orderPrices([], [500.0]), (sell: null, buy: 500.0));
    expect(orderPrices([100.0], [200.0]), (sell: 200.0, buy: 100.0));
  });

  test('JSON-LD-Preis aus dem Text ergänzt, Verkaufs- und Ankaufseite zusammengeführt', () {
    const html = '<script type="application/ld+json">{"@type":"Product","name":"Goldbarren 10 g Umicore",'
        '"offers":{"price":"1289.00"}}</script>'
        '<div><a>Goldbarren 10 g Umicore</a><span>1.289,00 €</span><span>Ankauf</span><span>1.218,40 €</span></div>';
    final r = parseDealerPage(html);
    expect(r.length, 1);
    expect(r.first.sell, 1289.0);
    expect(r.first.buy, 1218.4);
    final m = mergeOffers(const [
      DealerOffer('Goldbarren 10 g Umicore', 'GOLD', 10, 1289.0, null, 'JSONLD'),
      DealerOffer('Goldbarren 10 g  Umicore', 'GOLD', 10, null, 1218.4, 'TEXT'),
    ]);
    expect(m.length, 1);
    expect(m.first.sell, 1289.0);
    expect(m.first.buy, 1218.4);
  });
}
