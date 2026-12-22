// Listen (ab 0.5.1): feste Listen „Bestand“ und „Favoriten“ plus eigene Listen (Vergleichsgruppen).

import 'analysis.dart';
import 'models.dart';
import 'store.dart';

const listBestand = '__BESTAND__', listFavoriten = '__FAVORITEN__';

bool isFixedList(String id) => id == listBestand || id == listFavoriten;

String listName(AppStore s, String id) => switch (id) {
      listBestand => 'Bestand',
      listFavoriten => 'Favoriten',
      _ => s.groupById(id)?.name ?? 'Liste',
    };

/// Alle Listen in Anzeigereihenfolge: Bestand, Favoriten, eigene Listen.
List<(String, String)> allLists(AppStore s) => [
      (listBestand, 'Bestand'),
      (listFavoriten, 'Favoriten'),
      for (final g in s.compareGroups) (g.id, g.name),
    ];

List<Instrument> listMembers(AppStore s, String id) {
  final List<Instrument> out;
  switch (id) {
    case listBestand:
      out = s.instruments.values.where((i) => s.quantityOf(i.id).abs() > 1e-12).toList();
    case listFavoriten:
      out = s.instruments.values.where((i) => i.favorite).toList();
    default:
      final g = s.groupById(id);
      return g == null ? [] : [for (final x in g.instrumentIds) if (s.instruments[x] != null) s.instruments[x]!];
  }
  return out..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// Eine Zeile der Listenansicht.
class ListLine {
  final Instrument inst;
  final double? price;
  final Map<String, double?> change; // 1T, 1W, 1M, 1J
  final List<double> spark; // 1 Monat
  final String verdict; // KAUFEN, HALTEN, VERKAUFEN, '' (zu wenig Daten)
  final int score;
  const ListLine(this.inst, this.price, this.change, this.spark, this.verdict, this.score);
}

ListLine listLine(AppStore s, Instrument i, {bool withSignal = true}) {
  final now = today();
  final ser = s.analysisSeries(i);
  final price = ser.isNotEmpty ? ser.last.value : s.priceOn(i, now).price;
  final month = ser.where((p) => !p.date.isBefore(DateTime.utc(now.year, now.month - 1, now.day))).map((p) => p.value);
  var verdict = '', score = 0;
  if (withSignal && ser.length >= 60) {
    final twoY = DateTime.utc(now.year - 2, now.month, now.day);
    final sig = technicalSignal([for (final p in ser) if (!p.date.isBefore(twoY)) p.value]);
    verdict = sig.verdict;
    score = sig.score;
  }
  return ListLine(i, price, {for (final p in listPeriods) p: periodChange(ser, p, now)}, month.toList(), verdict, score);
}
