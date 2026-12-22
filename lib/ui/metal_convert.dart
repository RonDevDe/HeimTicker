// Umstellung einer Edelmetallposition von „Kurs je Unze“ auf Metallbewertung je Gramm (ab 0.6.1).
// Zeigt vor dem Umstellen den alten und den neuen Wert.

import 'package:flutter/material.dart';

import '../core/dealer_import.dart';
import '../core/models.dart';
import '../core/providers.dart';
import '../core/store.dart';
import 'common.dart';
import 'forms.dart';

/// Position, die vermutlich ein Metall ist, aber nach Börsenkurs bewertet wird.
bool needsMetalConversion(Instrument i) =>
    i.valuation != 'METALL' && (i.kind == 'EDELMETALL' || (i.kind == 'ROHSTOFF' && isOunceFuture(i.symbol)));

/// Öffnet den Umstell-Dialog; true = umgestellt.
Future<bool> convertToMetal(BuildContext context, Instrument inst) async {
  final ok = await showDialog<bool>(context: context, builder: (_) => _ConvertDialog(inst));
  return ok ?? false;
}

class _ConvertDialog extends StatefulWidget {
  final Instrument inst;
  const _ConvertDialog(this.inst);
  @override
  State<_ConvertDialog> createState() => _ConvertDialogState();
}

class _ConvertDialogState extends State<_ConvertDialog> {
  late String metal;
  late String procurement;
  late final TextEditingController grams;

  @override
  void initState() {
    super.initState();
    final i = widget.inst;
    final fm = metalOfFuture(i.symbol);
    metal = i.metal.isNotEmpty ? i.metal : (fm.isNotEmpty ? fm : 'GOLD');
    procurement = i.procurement.isNotEmpty ? i.procurement : 'LOKAL';
    grams = TextEditingController(text: _guessGrams() == null ? '' : numToField(_guessGrams()!));
  }

  /// Feingewicht je Stück: aus der Position, sonst häufigstes Gewicht der Buchungen, sonst aus dem Namen.
  double? _guessGrams() {
    final i = widget.inst;
    if (i.fineGrams > 0) return i.fineGrams;
    final count = <double, int>{};
    for (final t in appStore.transactions) {
      if (t.instrumentId == i.id && t.fineGrams > 0) count[t.fineGrams] = (count[t.fineGrams] ?? 0) + 1;
    }
    if (count.isNotEmpty) return (count.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    for (final t in appStore.transactions) {
      if (t.instrumentId == i.id && t.article.isNotEmpty) {
        final g = gramsFromName(t.article);
        if (g != null) return g;
      }
    }
    return gramsFromName(i.name);
  }

  /// Wert der Position nach der Umstellung (Position wird kurz verändert und sofort zurückgesetzt).
  double? _preview(double g) {
    final i = widget.inst;
    if ((appStore.spot[metal] ?? const []).isEmpty) return null;
    final oldValuation = i.valuation, oldMetal = i.metal, oldGrams = i.fineGrams, oldProc = i.procurement;
    try {
      i.valuation = 'METALL';
      i.metal = metal;
      i.fineGrams = g;
      i.procurement = procurement;
      return appStore.resultOf(i).value;
    } finally {
      i.valuation = oldValuation;
      i.metal = oldMetal;
      i.fineGrams = oldGrams;
      i.procurement = oldProc;
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.inst;
    final theme = Theme.of(context);
    final qty = appStore.quantityOf(i.id);
    final g = parseUserNum(grams.text);
    final before = appStore.resultOf(i).value;
    final after = g == null || g <= 0 ? null : _preview(g);
    final total = g == null ? null : g * qty;
    return AlertDialog(
      title: const Text('Auf Metallbewertung umstellen'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                '„${i.name}“ wird bisher ${i.symbol.isEmpty ? 'ohne Metallpreis' : 'mit dem Kurs ${i.symbol}'} bewertet'
                '${isOunceFuture(i.symbol) ? ' – das ist der Börsenpreis je ${futureUnitLabel(i.symbol)}, angesetzt je Stück' : ''}. '
                'Nach der Umstellung zählt das Gewicht: Online-Preis je Gramm, Händlerpreise und Stichtage wie bei Silber.',
                style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: metal,
              decoration: const InputDecoration(labelText: 'Metall'),
              items: [for (final e in metalLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => metal = v!),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: grams,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Feingewicht je Stück in Gramm', helperText: '1 oz = 31,1035 g · 1 lb = 453,59 g'),
            ),
            const SizedBox(height: 4),
            gramChips(grams, () => setState(() {})),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: procurement,
              decoration: const InputDecoration(labelText: 'Beschaffungsart'),
              items: [for (final e in procurementLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => procurement = v!),
            ),
            const SizedBox(height: 16),
            Text('Vorschau', style: theme.textTheme.titleSmall),
            Text('Bestand: ${numToField(qty)} Stück${total == null || total <= 0 ? '' : ' = ${fmtWeight(total)} fein'}'),
            Text('Wert bisher: ${fmtEur(before)}'),
            Text(after == null
                ? 'Wert neu: ${g == null || g <= 0 ? 'Feingewicht eintragen' : 'Metallpreis noch nicht geladen – nach dem Umstellen Kurse aktualisieren'}'
                : 'Wert neu: ${fmtEur(after)} (${fmtPct(before > 0 ? after / before - 1 : null)})'
                    '${total != null && total > 0 ? ' · ${fmtEur(after / total)}/g' : ''}'),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: g == null || g <= 0
              ? null
              : () async {
                  i.valuation = 'METALL';
                  i.metal = metal;
                  i.fineGrams = g;
                  i.procurement = procurement;
                  await appStore.commit();
                  if (context.mounted) Navigator.pop(context, true);
                },
          child: const Text('Umstellen'),
        ),
      ],
    );
  }
}
