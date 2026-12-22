// Metallkurs mit Ersatzquelle (ab 0.8.1) – dieselben Fälle wie reference/test_core.py. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/models.dart';
import 'package:tvlight/core/providers.dart';

void main() {
  test('Terminkurs steht → neuere Spotkurse skaliert anhängen', () {
    DateTime d(int m, int dd) => DateTime.utc(2026, m, dd);
    final fut = [PricePoint(d(11, 26), 4200), PricePoint(d(11, 27), 4210)];
    final spot = [PricePoint(d(11, 27), 4189), PricePoint(d(11, 30), 4230), PricePoint(d(12, 1), 4250)];
    final e = extendSeries(fut, spot);
    expect(e.map((p) => p.date).toList(), [d(11, 26), d(11, 27), d(11, 30), d(12, 1)]);
    expect(e[2].value, closeTo(4230 * 4210 / 4189, 1e-9));
    expect(extendSeries([], spot), spot);
    expect(extendSeries(fut, []), fut);
    expect(extendSeries(fut, spot.sublist(0, 1)), fut);
  });
}
