// Erfassungsmasken: Position, Buchung, Stichtagspreis, Kachel.

import 'package:flutter/material.dart';

import '../core/market_data.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';
import 'metal_convert.dart';
import 'widget_editor.dart';

InputDecoration _dec(String label, [String? hint]) =>
    InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3);

String _slug(String s) {
  final t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return t.isEmpty ? 'position' : t;
}

// ------------------------------------------------------------------ Position

Future<Instrument?> editInstrument(BuildContext context, [Instrument? existing]) {
  return Navigator.push<Instrument>(
      context, MaterialPageRoute(builder: (_) => InstrumentForm(existing: existing)));
}

class InstrumentForm extends StatefulWidget {
  final Instrument? existing;
  const InstrumentForm({super.key, this.existing});
  @override
  State<InstrumentForm> createState() => _InstrumentFormState();
}

class _InstrumentFormState extends State<InstrumentForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController name, isin, symbol, grams, newsTerm, tvSymbol;
  late String kind, metal, valuation;
  late bool favorite;
  late String assetClass; // '' = automatisch
  late String procurement; // ab 0.6.0, '' = automatisch
  final Map<String, TextEditingController> provSym = {}; // ab 0.11.0: Symbol je Anbieter

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    name = TextEditingController(text: e?.name ?? '');
    isin = TextEditingController(text: e?.isin ?? '');
    symbol = TextEditingController(text: e?.symbol ?? '');
    grams = TextEditingController(text: e == null || e.fineGrams == 0 ? '' : numToField(e.fineGrams));
    newsTerm = TextEditingController(text: e?.newsTerm ?? '');
    tvSymbol = TextEditingController(text: e?.tvSymbol ?? '');
    kind = e?.kind ?? 'AKTIE';
    metal = e?.metal ?? '';
    valuation = e?.valuation ?? 'KURS';
    favorite = e?.favorite ?? false;
    assetClass = e?.assetClass ?? '';
    procurement = e?.procurement ?? '';
    for (final p in marketProviders) {
      if (p.id == providerYahoo || !p.caps.contains(DataCap.history)) continue;
      provSym[p.id] = TextEditingController(text: e?.providerSymbols[p.id] ?? '');
    }
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    var id = widget.existing?.id ?? _slug(isin.text.isNotEmpty ? isin.text : name.text);
    if (widget.existing == null) {
      final base = id;
      var n = 2;
      while (appStore.instruments.containsKey(id)) {
        id = '$base-${n++}';
      }
    }
    final inst = Instrument(
      id: id,
      name: name.text.trim(),
      kind: kind,
      isin: isin.text.trim().toUpperCase(),
      symbol: symbol.text.trim(),
      currency: widget.existing?.currency ?? 'EUR',
      metal: metal,
      fineGrams: parseUserNum(grams.text) ?? 0,
      valuation: valuation,
      favorite: favorite,
      newsTerm: newsTerm.text.trim(),
      tvSymbol: tvSymbol.text.trim(),
      assetClass: assetClass,
      secTicker: widget.existing?.secTicker ?? '',
      procurement: procurement,
      providerSymbols: {
        for (final e in provSym.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      },
    );
    Navigator.pop(context, inst);
  }

  @override
  Widget build(BuildContext context) {
    final isMetal = kind == 'EDELMETALL' || valuation == 'METALL';
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Neue Position' : 'Position bearbeiten'),
        actions: [TextButton(onPressed: _save, child: const Text('Speichern'))],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: pagePadding(context), children: [
          TextFormField(
            controller: name,
            decoration: _dec('Name', 'z. B. SAP SE oder Krügerrand 1 oz'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Bitte Namen angeben' : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: kind,
            decoration: _dec('Art'),
            items: [for (final e in kindLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() {
              kind = v!;
              if (kind == 'EDELMETALL') {
                valuation = 'METALL';
                if (metal.isEmpty) metal = 'GOLD';
              }
            }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: valuation,
            decoration: _dec('Bewertung'),
            items: [for (final e in valuationLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() {
              valuation = v!;
              if (valuation == 'METALL' && metal.isEmpty) metal = 'GOLD';
            }),
          ),
          const SizedBox(height: 12),
          Builder(builder: (context) {
            final auto = assetClassFromKind(kind, valuation: valuation, metal: metal);
            final classes = {...appStore.settings.assetClasses, if (assetClass.isNotEmpty) assetClass}.toList();
            return DropdownButtonFormField<String>(
              value: assetClass,
              isExpanded: true,
              decoration: _dec('Assetkategorie', 'für Berichte und Aufteilung; Liste in Einstellungen › Kategorien'),
              items: [
                DropdownMenuItem(value: '', child: Text('automatisch ($auto)')),
                for (final c in classes) DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => assetClass = v ?? ''),
            );
          }),
          const SizedBox(height: 12),
          TextFormField(controller: isin, decoration: _dec('ISIN (optional)')),
          const SizedBox(height: 12),
          TextFormField(
            controller: symbol,
            decoration: _dec('Kurssymbol (Yahoo-Schreibweise)', 'z. B. SAP.DE, EUNL.DE, 4GLD.DE; leer bei Münzen und Barren'),
            validator: (v) => valuation == 'KURS' && (v ?? '').trim().isEmpty
                ? 'Für „Börsenkurs“ wird ein Symbol gebraucht – sonst Bewertung „nur manuelle Werte“ wählen'
                : null,
          ),
          // ab 0.11.0 (B127): Symbol je Anbieter – leer = automatisch aus dem Yahoo-Symbol
          if (valuation == 'KURS')
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Symbol je Anbieter'),
              subtitle: const Text('nur nötig, wenn die automatische Umsetzung nicht passt'),
              children: [
                for (final e in provSym.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: symbol,
                      builder: (_, v, __) => TextFormField(
                        controller: e.value,
                        decoration: _dec(providerById(e.key)?.name ?? e.key,
                            'leer = automatisch: ${v.text.trim().isEmpty ? '–' : providerSymbolFor(e.key, v.text.trim()) ?? 'nicht verfügbar'}'),
                      ),
                    ),
                  ),
              ],
            ),
          if (isMetal) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: metal.isEmpty ? 'GOLD' : metal,
              decoration: _dec('Metall'),
              items: [for (final e in metalLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => metal = v!),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: grams,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Feingewicht je Stück in Gramm', '1 Feinunze = 31,1035 g; reiner Edelmetallgehalt'),
              validator: (v) => valuation == 'METALL' && (parseUserNum(v ?? '') ?? 0) <= 0
                  ? 'Feingewicht wird für die Ableitung gebraucht'
                  : null,
            ),
            const SizedBox(height: 4),
            gramChips(grams, () => setState(() {})),
            if (valuation == 'METALL') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: procurement,
                isExpanded: true,
                decoration: _dec('Beschaffungsart',
                    'Lokal: Bewertung mit Händlerpreisen (Ankauf) · Online: Goldkonto, Bewertung zum Online-Preis'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('automatisch (Lokal)')),
                  for (final e in procurementLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => procurement = v ?? ''),
              ),
            ],
          ],
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('Favorit (erscheint in der Favoriten-Kachel)'),
            value: favorite,
            onChanged: (v) => setState(() => favorite = v),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: newsTerm,
            decoration: _dec('Suchbegriff für Nachrichten (optional)',
                'Leer = Name in Anführungszeichen; z. B. "SAP" OR DE0007164600'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: tvSymbol,
            decoration: _dec('Symbol für den Online-Chart (optional)', 'Leer = automatisch, z. B. SAP.DE → XETR:SAP'),
          ),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ Buchung

const newMetalItem = '__neu_edelmetall__';

/// Feingewichte für die Schnellauswahl (Gramm).
const gramPresets = {
  '1 oz': 31.1035,
  '1/2 oz': 15.5517,
  '1/4 oz': 7.7759,
  '1/10 oz': 3.1103,
  '1 g': 1.0,
  '2 g': 2.0,
  '2,5 g': 2.5,
  '5 g': 5.0,
  '10 g': 10.0,
  '20 g': 20.0,
  '100 g': 100.0,
  '250 g': 250.0,
  '500 g': 500.0,
  '1 kg': 1000.0,
};

Widget gramChips(TextEditingController c, VoidCallback changed) => Wrap(spacing: 6, runSpacing: 4, children: [
      for (final e in gramPresets.entries)
        ActionChip(
          label: Text(e.key),
          onPressed: () {
            c.text = numToField(e.value);
            changed();
          },
        ),
    ]);

Future<Txn?> editTxn(BuildContext context, {Txn? existing, String? instrumentId}) {
  return Navigator.push<Txn>(context,
      MaterialPageRoute(builder: (_) => TxnForm(existing: existing, instrumentId: instrumentId)));
}

/// Buchung erfassen. Bei Gold/Silber mit Artikel, Feingewicht je Stück und Preis je Stück;
/// über „Neuer Gold-/Silberartikel“ wird die Position beim Speichern angelegt.
class TxnForm extends StatefulWidget {
  final Txn? existing;
  final String? instrumentId;
  const TxnForm({super.key, this.existing, this.instrumentId});
  @override
  State<TxnForm> createState() => _TxnFormState();
}

class _TxnFormState extends State<TxnForm> {
  final _form = GlobalKey<FormState>();
  late DateTime date;
  late String type;
  String? instrumentId;
  String newMetal = 'GOLD';
  late String procurement; // ab 0.6.0: LOKAL oder ONLINE (wird in die Position geschrieben)
  late bool asQuote; // ab 0.6.0: Kaufpreis als Stichtagspreis
  late final TextEditingController qty, price, fees, note, article, grams, source;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    source = TextEditingController(text: e?.source ?? '');
    date = e?.date ?? today();
    type = e?.type ?? 'KAUF';
    instrumentId = e?.instrumentId ?? widget.instrumentId ??
        (appStore.instruments.isEmpty ? newMetalItem : appStore.instruments.keys.first);
    qty = TextEditingController(text: e == null ? '' : numToField(e.quantity));
    price = TextEditingController(text: e == null ? '' : numToField(e.price));
    fees = TextEditingController(text: e == null || e.fees == 0 ? '' : numToField(e.fees));
    note = TextEditingController(text: e?.note ?? '');
    article = TextEditingController(text: e?.article ?? '');
    grams = TextEditingController(text: e == null || e.fineGrams == 0 ? '' : numToField(e.fineGrams));
    asQuote = e?.asQuote ?? true;
    procurement = _inst?.procurementOrDefault ?? 'LOKAL';
    _prefillMetal();
  }

  Instrument? get _inst => instrumentId == null ? null : appStore.instruments[instrumentId];
  bool get _isNew => instrumentId == newMetalItem;
  bool get _isMetal => _isNew || (_inst?.valuation == 'METALL') || (_inst?.metal.isNotEmpty ?? false);

  void _prefillMetal() {
    final i = _inst;
    if (i == null || i.metal.isEmpty) return;
    if (article.text.isEmpty) article.text = i.name;
    if (grams.text.isEmpty && i.fineGrams > 0) grams.text = numToField(i.fineGrams);
  }

  void _save() {
    if (!_form.currentState!.validate() || instrumentId == null) return;
    final money = type == 'DIVIDENDE' || type == 'GEBUEHR';
    var iid = instrumentId!;
    final g = parseUserNum(grams.text) ?? 0;
    if (_isNew) {
      final name = article.text.trim();
      var id = _slug(name);
      final base = id;
      var n = 2;
      while (appStore.instruments.containsKey(id)) {
        id = '$base-${n++}';
      }
      appStore.upsertInstrument(Instrument(
          id: id,
          name: name,
          kind: 'EDELMETALL',
          metal: newMetal,
          fineGrams: g,
          valuation: 'METALL',
          procurement: procurement));
      iid = id;
    } else if (_isMetal && (_inst?.fineGrams ?? 0) <= 0 && g > 0) {
      _inst!.fineGrams = g;
    }
    if (!_isNew && _isMetal && _inst != null && _inst!.valuation == 'METALL') _inst!.procurement = procurement;
    Navigator.pop(
      context,
      Txn(
        id: widget.existing?.id ?? appStore.newId(),
        date: date,
        type: type,
        instrumentId: iid,
        quantity: parseUserNum(qty.text) ?? 0,
        price: parseUserNum(price.text) ?? 0,
        fees: parseUserNum(fees.text) ?? 0,
        note: note.text.trim(),
        article: _isMetal ? article.text.trim() : '',
        fineGrams: _isMetal ? g : 0,
        source: money ? '' : source.text.trim(),
        asQuote: asQuote,
      ),
    );
  }

  /// Gesamtbetrag der Buchung (Menge × Preis, Gebühren getrennt) – ab 0.6.0 live angezeigt.
  String _total() {
    final q = parseUserNum(qty.text), p = parseUserNum(price.text);
    if (q == null || p == null) return '';
    final f = parseUserNum(fees.text) ?? 0;
    final g = parseUserNum(grams.text) ?? 0;
    final parts = <String>[
      'Gesamt ${fmtEur(q * p)}',
      if (f != 0) 'mit Gebühren ${fmtEur(q * p + (type == 'VERKAUF' ? -f : f))}',
      if (_isMetal && g > 0) '${numToField(double.parse((q * g).toStringAsFixed(4)))} g fein',
    ];
    return parts.join(' · ');
  }

  String? _num(String? v, {bool required = true}) {
    if ((v ?? '').trim().isEmpty) return required ? 'Pflichtfeld' : null;
    return parseUserNum(v!) == null ? 'Keine Zahl' : null;
  }

  String _perGram() {
    final p = parseUserNum(price.text), g = parseUserNum(grams.text);
    if (p == null || g == null || g <= 0) return '';
    final metal = _isNew ? newMetal : (_inst?.metal ?? '');
    final spot = appStore.spotPerGram(metal, date);
    final s = 'entspricht ${fmtEur(p / g)} je Gramm Feingewicht';
    if (spot == null) return s;
    return '$s · Metallpreis am Tag ${fmtEur(spot)}/g · Aufschlag ${fmtPct(p / (g * spot) - 1)}';
  }

  @override
  Widget build(BuildContext context) {
    final money = type == 'DIVIDENDE' || type == 'GEBUEHR';
    final insts = appStore.instruments.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Buchung erfassen' : 'Buchung bearbeiten'),
        actions: [TextButton(onPressed: _save, child: const Text('Speichern'))],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: pagePadding(context), children: [
          DropdownButtonFormField<String>(
            value: instrumentId,
            isExpanded: true,
            decoration: _dec('Position'),
            items: [
              for (final i in insts) DropdownMenuItem(value: i.id, child: Text(i.name)),
              const DropdownMenuItem(value: newMetalItem, child: Text('+ Neuer Gold-/Silberartikel')),
            ],
            onChanged: widget.existing != null
                ? null
                : (v) => setState(() {
                      instrumentId = v;
                      article.clear();
                      grams.clear();
                      procurement = _inst?.procurementOrDefault ?? 'LOKAL';
                      _prefillMetal();
                    }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: type,
            decoration: _dec('Art der Buchung'),
            items: [for (final e in txnLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => type = v!),
          ),
          const SizedBox(height: 12),
          DateField(label: 'Datum', value: date, onChanged: (d) => setState(() => date = d)),
          if (_isMetal && !money) ...[
            const SizedBox(height: 16),
            Text('Edelmetall-Artikel', style: Theme.of(context).textTheme.titleSmall),
            if (_isNew) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: newMetal,
                decoration: _dec('Metall'),
                items: [for (final e in metalLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => newMetal = v!),
              ),
            ],
            const SizedBox(height: 8),
            TextFormField(
              controller: article,
              decoration: _dec('Artikel', 'z. B. Krügerrand 1 oz, Maple Leaf, Barren 100 g Heraeus'),
              validator: (v) => _isNew && (v ?? '').trim().isEmpty ? 'Bitte Artikel angeben' : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: grams,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Reingewicht (Feingewicht) je Stück in Gramm', '1 oz = 31,1035 g'),
              onChanged: (_) => setState(() {}),
              validator: (v) => (parseUserNum(v ?? '') ?? 0) <= 0 ? 'Feingewicht angeben' : null,
            ),
            const SizedBox(height: 4),
            gramChips(grams, () => setState(() {})),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: procurement,
              isExpanded: true,
              decoration: _dec('Beschaffungsart',
                  'Lokal: Bewertung mit Händlerpreisen · Online (Goldkonto): Bewertung zum Online-Preis'),
              items: [for (final e in procurementLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => procurement = v!),
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: qty,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _dec(money ? 'Menge (bei Beträgen 1)' : 'Menge / Stück'),
            validator: _num,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: _dec(
                money ? 'Betrag in €' : 'Preis je Stück in € (ohne Gebühren)',
                _isMetal && !money
                    ? _perGram()
                    : (type == 'KAUF' ? 'Gebühren separat im nächsten Feld' : null)),
            validator: _num,
          ),
          if (!money && _total().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(_total(), style: Theme.of(context).textTheme.titleSmall),
            ),
          if (_isMetal && (type == 'KAUF' || type == 'VERKAUF') && procurement == 'LOKAL')
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: asQuote,
              onChanged: (v) => setState(() => asQuote = v ?? true),
              title: Text(type == 'KAUF' ? 'Kaufpreis als Stichtagspreis „Händler verkauft“ verwenden'
                  : 'Verkaufserlös als Stichtagspreis „Händler kauft“ verwenden'),
              subtitle: const Text('Aus: Preis zählt nur fürs Ergebnis, z. B. bei Sonderpreisen oder Erbschaft'),
            ),
          const SizedBox(height: 12),
          TextFormField(
            controller: fees,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _dec(type == 'DIVIDENDE' ? 'Steuern in € (optional)' : 'Gebühren in € (optional)',
                'z. B. Versand, Ordergebühr, Verwahrung'),
            validator: (v) => _num(v, required: false),
          ),
          if (!money) ...[
            const SizedBox(height: 12),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: source.text),
              optionsBuilder: (v) {
                final known = {for (final t in appStore.transactions) if (t.source.isNotEmpty) t.source}.toList()..sort();
                final q = v.text.toLowerCase();
                return known.where((k) => q.isEmpty || k.toLowerCase().contains(q));
              },
              onSelected: (v) => source.text = v,
              fieldViewBuilder: (context, c, focus, onSubmit) {
                return TextFormField(
                  controller: c,
                  focusNode: focus,
                  onChanged: (v) => source.text = v,
                  decoration: _dec(type == 'VERKAUF' ? 'Käufer (optional)' : 'Verkäufer / Herkunft (optional)',
                      'z. B. Händlername, Bank, Depot, Erbschaft – erscheint im Beschaffungsbericht'),
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(controller: note, decoration: _dec('Notiz (optional)')),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ Händlerkurs (Gold/Silber)

Future<DealerQuote?> editDealerQuote(BuildContext context,
    {DealerQuote? existing, String? instrumentId, String? metal, DateTime? date}) {
  return showDialog<DealerQuote>(
    context: context,
    builder: (_) =>
        DealerQuoteDialog(existing: existing, instrumentId: instrumentId, metal: metal, date: date),
  );
}

/// Händlerkurs am Stichtag: Artikel, Feingewicht je Artikel, Ankauf- und/oder Verkaufspreis.
/// Ohne Position gilt er für alle Positionen dieses Metalls (umgerechnet je Gramm).
class DealerQuoteDialog extends StatefulWidget {
  final DealerQuote? existing;
  final String? instrumentId;
  final String? metal;
  final DateTime? date;
  const DealerQuoteDialog({super.key, this.existing, this.instrumentId, this.metal, this.date});
  @override
  State<DealerQuoteDialog> createState() => _DealerQuoteDialogState();
}

class _DealerQuoteDialogState extends State<DealerQuoteDialog> {
  late DateTime date;
  late String metal;
  late String instrumentId; // '' = alle Positionen des Metalls
  late final TextEditingController article, grams, buy, sell, dealer;
  String? error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final inst = widget.instrumentId == null ? null : appStore.instruments[widget.instrumentId];
    date = e?.date ?? widget.date ?? today();
    metal = e?.metal ?? widget.metal ?? (inst?.metal.isNotEmpty == true ? inst!.metal : 'GOLD');
    instrumentId = e?.instrumentId ?? widget.instrumentId ?? '';
    article = TextEditingController(text: e?.article ?? inst?.name ?? '');
    grams = TextEditingController(
        text: e != null ? numToField(e.fineGrams) : (inst != null && inst.fineGrams > 0 ? numToField(inst.fineGrams) : ''));
    buy = TextEditingController(text: e?.buy == null ? '' : numToField(e!.buy!));
    sell = TextEditingController(text: e?.sell == null ? '' : numToField(e!.sell!));
    dealer = TextEditingController(text: e?.dealer ?? '');
  }

  String _info() {
    final g = parseUserNum(grams.text);
    if (g == null || g <= 0) return '';
    final b = parseUserNum(buy.text), v = parseUserNum(sell.text);
    final spot = appStore.spotPerGram(metal, date);
    final parts = <String>[
      if (b != null) 'Ankauf ${fmtEur(b / g)}/g',
      if (v != null) 'Verkauf ${fmtEur(v / g)}/g',
      if (b != null && v != null && v > 0) 'Spanne ${fmtNum((1 - b / v) * 100, digits: 1)} %',
      if (spot != null) 'Metallpreis ${fmtEur(spot)}/g',
      if (spot != null && b != null) 'Ankauf ${fmtPct(b / (g * spot) - 1)} zum Metallpreis',
      if (spot != null && v != null) 'Verkauf ${fmtPct(v / (g * spot) - 1)} zum Metallpreis',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final metalInsts = appStore.instruments.values.where((i) => i.metal == metal).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (instrumentId.isNotEmpty && !metalInsts.any((i) => i.id == instrumentId)) instrumentId = '';
    return AlertDialog(
      title: Text(widget.existing == null ? 'Händlerpreis erfassen' : 'Händlerpreis bearbeiten'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DateField(label: 'Stichtag', value: date, onChanged: (d) => setState(() => date = d)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: metal,
              decoration: _dec('Metall'),
              items: [for (final e in metalLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => metal = v!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: instrumentId,
              isExpanded: true,
              decoration: _dec('Gilt für', 'Eigene Kurse einer Position haben Vorrang vor Kursen je Metall'),
              items: [
                DropdownMenuItem(value: '', child: Text('alle ${metalLabels[metal]}-Positionen (je Gramm)')),
                for (final i in metalInsts) DropdownMenuItem(value: i.id, child: Text('nur ${i.name}')),
              ],
              onChanged: (v) => setState(() => instrumentId = v ?? ''),
            ),
            const SizedBox(height: 12),
            TextField(controller: article, decoration: _dec('Artikel', 'z. B. Krügerrand 1 oz')),
            const SizedBox(height: 12),
            TextField(
              controller: grams,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: _dec('Feingewicht je Artikel in Gramm'),
            ),
            const SizedBox(height: 4),
            gramChips(grams, () => setState(() {})),
            const SizedBox(height: 12),
            TextField(
              controller: buy,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: _dec('Ankaufpreis des Händlers in € (er kauft von dir)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: sell,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: _dec('Verkaufspreis des Händlers in € (du kaufst)'),
            ),
            const SizedBox(height: 12),
            TextField(controller: dealer, decoration: _dec('Händler / Quelle')),
            const SizedBox(height: 8),
            Text(_info(), style: Theme.of(context).textTheme.bodySmall),
            if (error != null)
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            final g = parseUserNum(grams.text);
            final b = parseUserNum(buy.text), v = parseUserNum(sell.text);
            if (g == null || g <= 0) {
              setState(() => error = 'Bitte Feingewicht je Artikel angeben');
              return;
            }
            if ((b ?? 0) <= 0 && (v ?? 0) <= 0) {
              setState(() => error = 'Bitte Ankauf- und/oder Verkaufspreis angeben');
              return;
            }
            Navigator.pop(
              context,
              DealerQuote(
                id: widget.existing?.id ?? appStore.newId(),
                date: date,
                metal: metal,
                article: article.text.trim(),
                fineGrams: g,
                buy: (b ?? 0) > 0 ? b : null,
                sell: (v ?? 0) > 0 ? v : null,
                dealer: dealer.text.trim(),
                instrumentId: instrumentId,
                onlineEurPerGram: widget.existing != null && widget.existing!.date == date
                    ? widget.existing!.onlineEurPerGram ?? appStore.onlinePerGram(metal, date)
                    : appStore.onlinePerGram(metal, date),
              ),
            );
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Stichtagspreis

Future<ManualPrice?> editManualPrice(BuildContext context,
    {ManualPrice? existing, String? instrumentId, DateTime? date, String? kind}) {
  return showDialog<ManualPrice>(
    context: context,
    builder: (_) => ManualPriceDialog(existing: existing, instrumentId: instrumentId, date: date, kind: kind),
  );
}

class ManualPriceDialog extends StatefulWidget {
  final ManualPrice? existing;
  final String? instrumentId;
  final DateTime? date;
  final String? kind;
  const ManualPriceDialog({super.key, this.existing, this.instrumentId, this.date, this.kind});
  @override
  State<ManualPriceDialog> createState() => _ManualPriceDialogState();
}

class _ManualPriceDialogState extends State<ManualPriceDialog> {
  late DateTime date;
  late String kind;
  String? instrumentId;
  late final TextEditingController price, source, grams, article;
  String? error;

  Instrument? get _inst => instrumentId == null ? null : appStore.instruments[instrumentId];
  bool get _metal => _inst?.valuation == 'METALL';

  /// €/g, Abweichung zum Online-Preis am Stichtag (ab 0.6.0).
  String _info() {
    final p = parseUserNum(price.text);
    final i = _inst;
    if (p == null || i == null || !_metal) return '';
    final g = parseUserNum(grams.text) ?? i.fineGrams;
    if (g <= 0) return '';
    final o = appStore.onlinePerGram(i.metal, date);
    return '${fmtEur(p / g)}/g'
        '${o == null ? ' · Online-Preis nicht geladen' : ' · Online ${fmtEur(o)}/g · Abweichung ${fmtPct(p / g / o - 1)}'}';
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    instrumentId = e?.instrumentId ?? widget.instrumentId ??
        (appStore.instruments.isEmpty ? null : appStore.instruments.keys.first);
    date = e?.date ?? widget.date ?? today();
    final inst = instrumentId == null ? null : appStore.instruments[instrumentId];
    kind = e?.kind ?? widget.kind ?? (inst?.valuation == 'METALL' ? 'ANKAUF' : 'KURS');
    price = TextEditingController(text: e == null ? '' : numToField(e.price));
    source = TextEditingController(text: e?.source ?? '');
    final g = (e?.fineGrams ?? 0) > 0 ? e!.fineGrams : (inst?.fineGrams ?? 0);
    grams = TextEditingController(text: g > 0 ? numToField(g) : '');
    article = TextEditingController(text: e?.article ?? (inst?.valuation == 'METALL' ? inst!.name : ''));
  }

  @override
  Widget build(BuildContext context) {
    final insts = appStore.instruments.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    return AlertDialog(
      title: Text(widget.existing == null ? 'Stichtagspreis erfassen' : 'Stichtagspreis bearbeiten'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: instrumentId,
              isExpanded: true,
              decoration: _dec('Position'),
              items: [for (final i in insts) DropdownMenuItem(value: i.id, child: Text(i.name))],
              onChanged: (v) => setState(() {
                instrumentId = v;
                final i = _inst;
                if (i != null && i.valuation == 'METALL') {
                  grams.text = i.fineGrams > 0 ? numToField(i.fineGrams) : '';
                  article.text = i.name;
                }
              }),
            ),
            const SizedBox(height: 12),
            if (_inst != null && needsMetalConversion(_inst!))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                    'Diese Position wird nach Börsenkurs bewertet. Gewicht und Händlerpreise wirken erst nach '
                    '„Auf Metallbewertung umstellen“ auf der Positionsseite.',
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            DateField(label: 'Stichtag', value: date, onChanged: (d) => setState(() => date = d)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: kind,
              isExpanded: true,
              decoration: _dec('Preisart'),
              items: [for (final e in priceKindLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => kind = v!),
            ),
            const SizedBox(height: 12),
            if (_metal) ...[
              TextField(controller: article, decoration: _dec('Artikel', 'auf den sich der Preis bezieht')),
              const SizedBox(height: 12),
              TextField(
                controller: grams,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: _dec('Feingewicht des Artikels in Gramm', 'darf vom Artikel der Position abweichen'),
              ),
              const SizedBox(height: 4),
              gramChips(grams, () => setState(() {})),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: price,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: _metal ? 'Preis je Artikel in €' : 'Preis je Stück in €',
                  errorText: error,
                  helperText: _info().isEmpty ? null : _info(),
                  helperMaxLines: 2),
            ),
            const SizedBox(height: 12),
            TextField(controller: source, decoration: _dec('Quelle (z. B. Händler)')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            final p = parseUserNum(price.text);
            if (p == null || instrumentId == null) {
              setState(() => error = 'Bitte einen Preis angeben');
              return;
            }
            Navigator.pop(
              context,
              ManualPrice(
                id: widget.existing?.id ?? appStore.newId(),
                date: date,
                instrumentId: instrumentId!,
                kind: kind,
                price: p,
                source: source.text.trim(),
                fineGrams: _metal ? (parseUserNum(grams.text) ?? 0) : 0,
                article: _metal ? article.text.trim() : '',
                onlineEurPerGram: _metal ? appStore.onlinePerGram(_inst!.metal, date) : null,
              ),
            );
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Kachel

class TileResult {
  final TileConfig? tile;
  final bool delete;
  final Set<String> dashboards; // IDs der Dashboards, in denen die Kachel erscheint
  const TileResult(this.tile, {this.delete = false, this.dashboards = const {}});
}

/// Kachel anlegen/bearbeiten – ab 0.5.1 im Widget-Editor mit Reitern „Inhalt“ und „Darstellung“.
Future<TileResult?> editTile(BuildContext context, [TileConfig? existing, String? dashboardId]) {
  return Navigator.push<TileResult>(
    context,
    MaterialPageRoute(builder: (_) => WidgetEditorPage(existing: existing, dashboardId: dashboardId)),
  );
}

/// Übernimmt ein Dialogergebnis in den Bestand (Kachel speichern/löschen, Dashboards zuordnen).
Future<void> applyTileResult(TileResult r, [TileConfig? existing]) async {
  if (r.delete && existing != null) {
    appStore.deleteTile(existing.id);
  } else if (r.tile != null) {
    final t = r.tile!;
    final i = appStore.tiles.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      appStore.tiles[i] = t;
    } else {
      appStore.tiles.add(t);
    }
    for (final d in appStore.dashboards) {
      final want = r.dashboards.contains(d.id);
      final has = d.tileIds.contains(t.id);
      if (want && !has) d.tileIds.add(t.id);
      if (!want && has) d.tileIds.remove(t.id);
    }
  }
  await appStore.commit();
}
