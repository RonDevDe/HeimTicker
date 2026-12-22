import 'package:flutter/material.dart';

import '../core/snapshot.dart';

/// Dieselben Zeiträume in der Fachansicht und im Widget-Assistenten.
class ChartPeriod extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const ChartPeriod({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 4, children: [
        for (final entry in widgetRangeLabels.entries)
          ChoiceChip(
            tooltip: entry.value,
            label: Text(entry.key == 'MAX' ? 'Max' : entry.key),
            selected: value == entry.key,
            onSelected: (_) => onChanged(entry.key),
          ),
      ]);
}
