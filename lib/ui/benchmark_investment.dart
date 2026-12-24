import 'package:flutter/material.dart';
import '../core/models.dart';
import '../core/reports.dart';
import '../core/store.dart';

class BenchmarkInvestment extends StatelessWidget {
  final PortfolioWorth worth;
  const BenchmarkInvestment(this.worth, {super.key});

  @override
  Widget build(BuildContext context) {
    final symbol = appStore.benchmarkSymbol;
    if (symbol.isEmpty || worth.invested <= 0) return const SizedBox.shrink();
    final name = benchmarkLabels[symbol]?.split(' (').first;
    final label = name == null ? symbol : '$name · $symbol';
    final result = appStore.benchmarkInvestment(worth);
    final missing = worth.held.any((p) => p.method == 'FEHLT');
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Zum Vergleich: $label',
                    style: Theme.of(context).textTheme.titleSmall),
                if (result == null)
                  const Text(
                      'Benchmarkkurse fehlen oder sind veraltet. Bitte Kurse aktualisieren und die Historie prüfen.')
                else ...[
                  Text(
                      '${fmtEur(worth.invested)} investiert → ${fmtEur(result.value)} (${fmtPct(result.value / worth.invested - 1)})',
                      style: Theme.of(context).textTheme.titleMedium),
                  if (!missing)
                    Text(
                        'Verkaufswert minus Benchmark: ${fmtEur(worth.sale - result.value)}'),
                  Text(
                      'Kursstand ${deDay(result.date)} · Kaufbeträge inkl. Gebühren zu den Kaufzeitpunkten, bei Verkäufen anteilig reduziert. '
                      'Letzter verfügbarer Kurs bis zum jeweiligen Tag (max. 7 Tage zurück). Ohne zusätzliche Benchmarkgebühren oder Wiederanlage von Ausschüttungen.',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            )));
  }
}
