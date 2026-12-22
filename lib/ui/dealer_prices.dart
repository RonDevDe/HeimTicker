// Händlerpreise erfassen (ab 0.6.0): Tabelle je Größe mit Verkauf/Ankauf, Ø €/g, Abweichung zum
// Online-Preis und Spanne. Optional: Händlerseite öffnen oder auslesen (prüfen, dann speichern).

import 'package:flutter/material.dart';

import '../core/dealer_import.dart';
import '../core/engine.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';
import 'data_sources_page.dart' show confirmDealerTerms;
import 'files.dart';
import 'links.dart';
import 'wiki_page.dart';

/// Öffnet die Erfassung; Rückgabe = Anzahl gespeicherter Händlerpreise.
Future<int?> openDealerPrices(BuildContext context, {String? metal, String? instrumentId, String? forInstrument}) =>
    Navigator.push<int>(
        context,
        MaterialPageRoute(
            builder: (_) => DealerPricesPage(metal: metal, instrumentId: instrumentId ?? forInstrument)));

const defaultSizes = {
  'GOLD': [1.0, 2.0, 2.5, 5.0, 10.0, 20.0, 31.1035, 50.0, 100.0], // ab 0.9.1: 1 oz, 50 g, 100 g
  'SILBER': [31.1035, 100.0, 250.0, 500.0, 1000.0], // ab 0.9.1: 500 g
  'PLATIN': [1.0, 10.0, 31.1035],
  'PALLADIUM': [1.0, 10.0, 31.1035],
  'KUPFER': [31.1035, 100.0, 250.0, 500.0, 1000.0],
};

class _Row {
  final TextEditingController article, grams, sell, buy;
  String est = ''; // ab 0.6.2: BUY/SELL = Wert aus dem Aufschlag geschätzt
  _Row({String a = '', double? g, double? s, double? b})
      : article = TextEditingController(text: a),
        grams = TextEditingController(text: g == null ? '' : numToField(g)),
        sell = TextEditingController(text: s == null ? '' : numToField(s)),
        buy = TextEditingController(text: b == null ? '' : numToField(b));
  double? get g => parseUserNum(grams.text);
  double? get s => parseUserNum(sell.text);
  double? get b => parseUserNum(buy.text);
}

class DealerPricesPage extends StatefulWidget {
  final String? metal;
  final String? instrumentId;
  const DealerPricesPage({super.key, this.metal, this.instrumentId});
  @override
  State<DealerPricesPage> createState() => _DealerPricesPageState();
}

class _DealerPricesPageState extends State<DealerPricesPage> {
  late DateTime date;
  late String metal;
  String scope = ''; // '' = alle Positionen des Metalls (Gewichtsklasse), sonst Positions-ID
  int? link; // Index in settings.dealerLinks: Verkaufsseite (oder Ankaufseite, wenn so markiert)
  int? buyLink; // ab 0.7.0: zweite Seite mit Ankaufspreisen desselben Händlers
  bool asManual = true; // ab 0.7.0: auch als Stichtagspreise der passenden Positionen speichern
  final _pages = <(String, bool)>[]; // geladene Seiten: (HTML, Ankaufseite)
  final dealer = TextEditingController();
  final rows = <_Row>[];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    date = today();
    final inst = widget.instrumentId == null ? null : appStore.instruments[widget.instrumentId];
    metal = widget.metal ?? (inst?.metal.isNotEmpty == true ? inst!.metal : 'GOLD');
    _resetRows();
  }

  /// Ab 0.9.1: Standardgrößen plus alle Größen im Bestand dieses Metalls (je Gewichtsklasse einmal).
  void _resetRows() {
    final sizes = <double>[...defaultSizes[metal] ?? const [1.0]];
    for (final i in appStore.instruments.values) {
      if (i.metal != metal || i.valuation != 'METALL') continue;
      final held = {
        if (i.fineGrams > 0) i.fineGrams,
        for (final l in metalLots(i, appStore.sortedTxns, today())) if (l.qty > 1e-12) l.grams,
      };
      for (final g in held) {
        if (!sizes.any((x) => sameWeightClass(g, x))) sizes.add(g);
      }
    }
    // ab 0.11.0: Produkte eingeschalteter Händlerprofile
    for (final p in appStore.settings.dealerProfiles.where((p) => p.enabled)) {
      for (final x in p.products) {
        if (x.metal == metal && !sizes.any((g) => sameWeightClass(g, x.fineGrams))) sizes.add(x.fineGrams);
      }
    }
    sizes.sort();
    rows
      ..clear()
      ..addAll([for (final g in sizes) _Row(a: _articleName(g), g: g)]);
  }

  String _articleName(double g) {
    final m = metal == 'SILBER' ? 'Silber' : (metalLabels[metal] ?? metal);
    if ((g - 31.1035).abs() < 0.01) return '$m 1 oz';
    if (g >= 1000) return '${m}barren ${numToField(g / 1000)} kg';
    return '${m}barren ${numToField(g)} g';
  }

  double? get online => appStore.onlinePerGram(metal, date);

  ({double? sell, double? buy}) _avg() {
    double sg = 0, sp = 0, bg = 0, bp = 0;
    for (final r in rows) {
      final g = r.g;
      if (g == null || g <= 0) continue;
      if ((r.s ?? 0) > 0) {
        sg += g;
        sp += r.s!;
      }
      if ((r.b ?? 0) > 0) {
        bg += g;
        bp += r.b!;
      }
    }
    return (sell: sg > 0 ? sp / sg : null, buy: bg > 0 ? bp / bg : null);
  }

  Future<void> _fetch({bool fromFile = false}) async {
    String? html;
    var name = dealer.text.trim();
    _pages.clear();
    setState(() => busy = true);
    try {
      if (fromFile) {
        final t = await pickTextFile(['html', 'htm', 'txt']);
        if (t == null) return;
        html = t;
      } else {
        final links = appStore.settings.dealerLinks;
        final l = link == null ? null : links[link!];
        final lb = buyLink == null ? null : links[buyLink!];
        if (l == null && lb == null) {
          if (mounted) toast(context, 'Bitte zuerst eine Händlerseite auswählen.');
          return;
        }
        if (name.isEmpty) name = (l ?? lb)!.name.split('–').first.trim();
        // ab 0.11.0: vor dem ersten Abruf eines Händlerprofils Hinweis auf die Händlerbedingungen
        for (final x in [l, lb]) {
          if (x == null) continue;
          final prof = appStore.settings.profileOfLink(x);
          if (prof == null || prof.ackAt.isNotEmpty) continue;
          if (!mounted) return;
          final ok = await confirmDealerTerms(context, prof);
          if (!ok) return;
          prof.ackAt = isoDay(today());
          await appStore.commit();
        }
        // Verkaufsseite und Ankaufseite nacheinander laden; Ankaufspreise als „Händler kauft“ markieren
        final buf = StringBuffer();
        for (final x in [l, lb]) {
          if (x == null) continue;
          final page = await appStore.provider.getText(Uri.parse(x.url), {
            'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) HeimTicker/$appVersion',
            'Accept': 'text/html,application/xhtml+xml',
            'Accept-Language': 'de-DE,de;q=0.9',
          });
          _pages.add((page, x.buyPage || identical(x, lb)));
          buf.write(page);
        }
        html = buf.toString();
      }
    } catch (e) {
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Abruf fehlgeschlagen'),
            content: Text('$e\n\nAlternative: Seite im Browser öffnen, mit Strg+S als „Webseite, nur HTML“ '
                'speichern und hier über „Gespeicherte Seite laden“ einlesen.'),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (html == null) return;
    final pages = fromFile ? [(html, false)] : List.of(_pages);
    _pages.clear();
    final all = <DealerOffer>[];
    for (final (page, isBuy) in pages) {
      for (final o in parseDealerPage(page)) {
        // Preise einer Ankaufseite zählen als „Händler kauft“
        all.add(isBuy && o.buy == null ? DealerOffer(o.name, o.metal, o.grams, null, o.sell, o.source) : o);
      }
    }
    // ab 0.8.1: derselbe Artikel von Verkaufs- und Ankaufseite wird zusammengeführt und nach Preis geordnet
    final found = completeOffers(mergeOffers(all.where((o) => o.metal == metal).toList()), appStore.settings.markupFor);
    if (!mounted) return;
    if (found.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Keine Preise erkannt'),
          content: Text(all.isEmpty
              ? 'Auf der Seite wurden keine Artikel mit Gewicht und Preis gefunden. Manche Shops laden Preise erst '
                  'im Browser nach. Bitte die Preise von Hand eintragen oder die im Browser gespeicherte Seite laden.'
              : '${all.length} Artikel gefunden, aber keiner für ${metalLabels[metal]}. Anderes Metall wählen?'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      return;
    }
    final picked = await showDialog<List<DealerOffer>>(
      context: context,
      builder: (_) => _OfferReview(found, online),
    );
    if (picked == null || picked.isEmpty) return;
    setState(() {
      if (name.isNotEmpty) dealer.text = name;
      _apply(picked);
    });
  }

  void _apply(List<DealerOffer> picked) {
    final groups = <String, List<DealerOffer>>{};
    for (final o in picked) {
      groups.putIfAbsent(o.grams.toStringAsFixed(3), () => []).add(o);
    }
    for (final g in groups.values) {
      final grams = g.first.grams;
      double? avg(Iterable<double?> xs) {
        final v = xs.whereType<double>().toList();
        return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
      }

      // Echte Preise (auch von der zweiten Seite) gehen vor geschätzten
      final realS = avg(g.where((o) => o.estimated != 'SELL').map((o) => o.sell));
      final realB = avg(g.where((o) => o.estimated != 'BUY').map((o) => o.buy));
      var s = realS ?? avg(g.map((o) => o.sell)), b = realB ?? avg(g.map((o) => o.buy));
      if (s != null && b != null && b > s) (s, b) = (b, s); // ab 0.8.1: höherer Preis = Händler verkauft
      final est = realB == null && b != null ? 'BUY' : (realS == null && s != null ? 'SELL' : '');
      final name = g.length == 1 ? g.first.name : '${g.first.name} (Ø ${g.length} Artikel)';
      final i = rows.indexWhere((r) => (r.g ?? -1) > 0 && (r.g! - grams).abs() / grams < 0.01);
      final row = i >= 0 ? rows[i] : (_Row(g: grams)..article.text = name);
      if (i < 0) rows.add(row);
      row.article.text = name;
      // Geschätzte Werte überschreiben keine echten, bereits eingetragenen Preise.
      final keepBuy = est == 'BUY' && row.b != null && row.est != 'BUY';
      final keepSell = est == 'SELL' && row.s != null && row.est != 'SELL';
      if (s != null && !keepSell) row.sell.text = numToField(double.parse(s.toStringAsFixed(2)));
      if (b != null && !keepBuy) row.buy.text = numToField(double.parse(b.toStringAsFixed(2)));
      row.est = (est == 'BUY' && keepBuy) || (est == 'SELL' && keepSell) ? '' : est;
    }
    rows.sort((a, b) => (a.g ?? 1e9).compareTo(b.g ?? 1e9));
  }

  /// Zeilen mit nur einem Preis: andere Seite aus dem Aufschlag schätzen (ab 0.6.2).
  void _estimateMissing() {
    final m = appStore.settings.markupFor(metal);
    var n = 0;
    setState(() {
      for (final r in rows) {
        final s = r.s, b = r.b;
        if ((s ?? 0) > 0 && (b ?? 0) <= 0) {
          r.buy.text = numToField(double.parse((s! / (1 + m)).toStringAsFixed(2)));
          r.est = 'BUY';
          n++;
        } else if ((b ?? 0) > 0 && (s ?? 0) <= 0) {
          r.sell.text = numToField(double.parse((b! * (1 + m)).toStringAsFixed(2)));
          r.est = 'SELL';
          n++;
        }
      }
    });
    toast(context, n == 0 ? 'Keine Zeile mit nur einem Preis.' : '$n Preise geschätzt – bitte prüfen.');
  }

  /// Händlerpreise aus einer CSV-Datei einlesen (gleiches Format wie Einstellungen › Import).
  Future<void> _importCsv() async {
    final text = await pickTextFile(['csv', 'txt']);
    if (text == null || !mounted) return;
    final msg = appStore.importDealerQuotesCsv(text);
    await appStore.commit();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('CSV-Import Händlerpreise'),
        content: SingleChildScrollView(child: Text(msg)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  /// Händlerpreis zusätzlich als Stichtagspreise der Positionen gleicher Größe speichern (ab 0.7.0).
  int _asStichtag(_Row r, double g, double? s, double? b, double? online) {
    final targets = appStore.instruments.values.where((i) {
      if (i.metal != metal || i.valuation != 'METALL') return false;
      if (scope.isNotEmpty) return i.id == scope;
      final sizes = {i.fineGrams, for (final l in metalLots(i, appStore.sortedTxns, today())) l.grams};
      return sizes.any((x) => sameWeightClass(g, x));
    }).toList();
    var n = 0;
    for (final i in targets) {
      for (final (kind, price) in [('VERKAUF', s), ('ANKAUF', b)]) {
        if ((price ?? 0) <= 0) continue;
        appStore.manualPrices.removeWhere((x) =>
            x.instrumentId == i.id && x.date == date && x.kind == kind && (x.fineGrams - g).abs() < 1e-6);
        appStore.manualPrices.add(ManualPrice(
          id: appStore.newId(),
          date: date,
          instrumentId: i.id,
          kind: kind,
          price: price!,
          source: '${dealer.text.trim()}${(kind == 'ANKAUF' && r.est == 'BUY') || (kind == 'VERKAUF' && r.est == 'SELL') ? ' (geschätzt)' : ''}',
          fineGrams: g,
          article: r.article.text.trim(),
          onlineEurPerGram: online,
        ));
        n++;
      }
    }
    return n;
  }

  /// Händlerseite direkt hier ergänzen (ab 0.7.0); landet in Einstellungen › Edelmetall.
  Future<void> _addLink() async {
    final name = TextEditingController(), url = TextEditingController(text: 'https://');
    var buy = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Händlerseite hinzufügen'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name, z. B. „Händler X – Ankauf Gold“')),
            TextField(controller: url, decoration: const InputDecoration(labelText: 'Adresse')),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: buy,
              onChanged: (v) => set(() => buy = v ?? false),
              title: const Text('Seite zeigt Ankaufspreise (Händler kauft)'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hinzufügen')),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !url.text.trim().startsWith('http')) return;
    // ab 0.11.0: selbst eingetragene Seiten gehören zum Profil „Eigene Händlerseiten“
    final added = DealerLink(name.text.trim(), url.text.trim(), buyPage: buy, metal: metal);
    appStore.settings.ownDealerProfile()
      ..enabled = true
      ..pages.add(added);
    await appStore.commit();
    setState(() {
      final i = appStore.settings.dealerLinks.indexOf(added);
      if (buy) {
        buyLink = i;
      } else {
        link = i;
      }
    });
  }

  Future<void> _save() async {
    final o = online;
    var n = 0, m = 0;
    for (final r in rows) {
      final g = r.g, s = r.s, b = r.b;
      if (g == null || g <= 0 || ((s ?? 0) <= 0 && (b ?? 0) <= 0)) continue;
      appStore.upsertDealerQuote(DealerQuote(
        id: appStore.newId(),
        date: date,
        metal: metal,
        article: r.article.text.trim().isEmpty ? _articleName(g) : r.article.text.trim(),
        fineGrams: g,
        sell: (s ?? 0) > 0 ? s : null,
        buy: (b ?? 0) > 0 ? b : null,
        dealer: '${dealer.text.trim()}${r.est == 'BUY' ? ' (Ankauf geschätzt)' : r.est == 'SELL' ? ' (Verkauf geschätzt)' : ''}',
        instrumentId: scope,
        onlineEurPerGram: o,
      ));
      n++;
      if (asManual) m += _asStichtag(r, g, s, b, o);
    }
    if (n == 0) {
      toast(context, 'Bitte mindestens einen Verkaufs- oder Ankaufspreis eintragen.');
      return;
    }
    await appStore.commit();
    if (mounted) {
      if (m > 0) toast(context, '$m Stichtagspreise übernommen.');
      Navigator.pop(context, n);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final links = appStore.settings.dealerLinks;
    final metalInsts = appStore.instruments.values.where((i) => i.metal == metal && i.valuation == 'METALL').toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (scope.isNotEmpty && !metalInsts.any((i) => i.id == scope)) scope = '';
    final o = online;
    final avg = _avg();
    String dev(double? perG) => perG == null || o == null ? '–' : fmtPct(perG / o - 1);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Händlerpreise erfassen'),
        actions: [
          IconButton(tooltip: 'Erklärung', icon: const Icon(Icons.help_outline), onPressed: () => openWiki(context, 'haendlerpreise')),TextButton(onPressed: busy ? null : _save, child: const Text('Speichern'))],
      ),
      body: ListView(padding: pagePadding(context), children: [
        Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(width: 200, child: DateField(label: 'Stichtag', value: date, onChanged: (d) => setState(() => date = d))),
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String>(
              value: metal,
              decoration: const InputDecoration(labelText: 'Metall'),
              items: [for (final e in metalLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() {
                metal = v!;
                _resetRows();
              }),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<int?>(
          value: link,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Händlerseite – Verkauf (Händler verkauft)'),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('– keine –')),
            for (var i = 0; i < links.length; i++)
              if (!links[i].buyPage)
                DropdownMenuItem<int?>(value: i, child: Text(links[i].name, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            link = v;
            if (v != null) {
              final prefix = links[v].name.split('–').first.trim();
              dealer.text = prefix;
              // passende Ankaufseite desselben Händlers vorschlagen
              final j = links.indexWhere((x) => x.buyPage && x.name.split('–').first.trim() == prefix);
              if (j >= 0) buyLink = j;
            }
          }),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int?>(
          value: buyLink,
          isExpanded: true,
          decoration: InputDecoration(
              labelText: 'Händlerseite – Ankauf (Händler kauft), optional',
              helperText: 'Ohne Ankaufseite wird der Ankauf geschätzt: Verkauf liegt '
                  '${fmtNum(appStore.settings.markupFor(metal) * 100, digits: 0)} % über Ankauf'),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('– keine, Ankauf schätzen –')),
            for (var i = 0; i < links.length; i++)
              if (links[i].buyPage)
                DropdownMenuItem<int?>(value: i, child: Text(links[i].name, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => buyLink = v),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(icon: const Icon(Icons.add_link), label: const Text('Händlerseite hinzufügen'), onPressed: _addLink),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: const Text('Seite öffnen'),
            onPressed: link == null && buyLink == null ? null : () => openUrl(context, links[(link ?? buyLink)!].url),
          ),
          FilledButton.tonalIcon(
            icon: busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download),
            label: const Text('Von Seite abrufen'),
            onPressed: busy || (link == null && buyLink == null) ? null : () => _fetch(),
          ),
          TextButton.icon(
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Gespeicherte Seite laden'),
            onPressed: busy ? null : () => _fetch(fromFile: true),
          ),
          TextButton.icon(
            icon: const Icon(Icons.table_view_outlined),
            label: const Text('CSV importieren'),
            onPressed: busy ? null : _importCsv,
          ),
        ]),
        const SizedBox(height: 12),
        TextField(controller: dealer, decoration: const InputDecoration(labelText: 'Händler / Quelle')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: scope,
          isExpanded: true,
          decoration: const InputDecoration(
              labelText: 'Gilt für',
              helperText: 'Je Metall: für Positionen derselben Gewichtsklasse (±5 %), sonst nur für die Spanne'),
          items: [
            DropdownMenuItem(value: '', child: Text('alle ${metalLabels[metal]}-Positionen')),
            for (final i in metalInsts) DropdownMenuItem(value: i.id, child: Text('nur ${i.name}')),
          ],
          onChanged: (v) => setState(() => scope = v ?? ''),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: asManual,
          onChanged: (v) => setState(() => asManual = v ?? true),
          title: const Text('Auch als Stichtagspreise übernehmen'),
          subtitle: const Text('Je Position derselben Größe ein Stichtagspreis „Händler verkauft“ und „Händler kauft“'),
        ),
        const SizedBox(height: 16),
        Text('Preise je Artikel in €', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        for (var k = 0; k < rows.length; k++) _rowCard(k, o, small),
        Wrap(spacing: 8, children: [
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Größe'),
            onPressed: () => setState(() => rows.add(_Row())),
          ),
          TextButton.icon(
            icon: const Icon(Icons.auto_fix_high),
            label: Text('Fehlende Preise schätzen (Verkauf ${fmtNum(appStore.settings.markupFor(metal) * 100, digits: 0)} % über Ankauf)'),
            onPressed: _estimateMissing,
          ),
        ]),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Auswertung', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Text('Online-Preis am Stichtag: ${o == null ? 'nicht geladen – Kurse aktualisieren' : '${fmtEur(o)}/g'}'),
              Text('Ø Händler verkauft: ${avg.sell == null ? '–' : '${fmtEur(avg.sell)}/g'} (${dev(avg.sell)} zum Online-Preis)'),
              Text('Ø Händler kauft: ${avg.buy == null ? '–' : '${fmtEur(avg.buy)}/g'} (${dev(avg.buy)} zum Online-Preis)'),
              if (avg.sell != null && avg.buy != null)
                Text('Spanne Ankauf/Verkauf: ${fmtNum((1 - avg.buy! / avg.sell!) * 100, digits: 1)} %'),
              const SizedBox(height: 6),
              Text(
                  'Ø je Gramm = Summe der Preise ÷ Summe der Gramm (gewichtet). Der Online-Preis wird mit jedem '
                  'Händlerpreis gespeichert, damit die Abweichung später nachvollziehbar bleibt.',
                  style: small),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _rowCard(int k, double? o, TextStyle? small) {
    final r = rows[k];
    final g = r.g;
    String perG(double? p) => p == null || g == null || g <= 0
        ? ''
        : '${fmtEur(p / g)}/g${o == null ? '' : ' (${fmtPct(p / g / o - 1)})'}';
    final s = perG(r.s) + (r.est == 'SELL' ? ' · geschätzt' : ''), b = perG(r.b) + (r.est == 'BUY' ? ' · geschätzt' : '');
    void changed(String _) => setState(() {});
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: TextField(controller: r.article, decoration: const InputDecoration(labelText: 'Artikel'))),
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
              child: TextField(
                controller: r.grams,
                onChanged: changed,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Gramm fein'),
              ),
            ),
            IconButton(
              tooltip: 'Zeile entfernen',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => rows.removeAt(k)),
            ),
          ]),
          Row(children: [
            Expanded(
              child: TextField(
                controller: r.sell,
                onChanged: (_) => setState(() => r.est = r.est == 'SELL' ? '' : r.est),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Händler verkauft', helperText: s.isEmpty ? null : s),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: r.buy,
                onChanged: (_) => setState(() => r.est = r.est == 'BUY' ? '' : r.est),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Händler kauft', helperText: b.isEmpty ? null : b),
              ),
            ),
            const SizedBox(width: 44),
          ]),
        ]),
      ),
    );
  }
}

/// Prüfliste der ausgelesenen Artikel; vorausgewählt je Gewichtsklasse der günstigste Barren.
class _OfferReview extends StatefulWidget {
  final List<DealerOffer> offers;
  final double? online;
  const _OfferReview(this.offers, this.online);
  @override
  State<_OfferReview> createState() => _OfferReviewState();
}

class _OfferReviewState extends State<_OfferReview> {
  late Set<int> sel;

  @override
  void initState() {
    super.initState();
    sel = preselectOffers(widget.offers);
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.online;
    final xs = widget.offers;
    String line(DealerOffer x) {
      final parts = <String>[
        '${numToField(double.parse(x.grams.toStringAsFixed(4)))} g',
        if (x.sell != null) 'verkauft ${fmtEur(x.sell)} (${fmtEur(x.sellPerGram)}/g${o == null ? '' : ', ${fmtPct(x.sellPerGram! / o - 1)}'})${x.estimated == 'SELL' ? ' geschätzt' : ''}',
        if (x.buy != null) 'kauft ${fmtEur(x.buy)} (${fmtEur(x.buyPerGram)}/g)${x.estimated == 'BUY' ? ' geschätzt' : ''}',
      ];
      return parts.join(' · ');
    }

    return AlertDialog(
      title: Text('${xs.length} Artikel gefunden – bitte prüfen'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: ListView(children: [
          for (var i = 0; i < xs.length; i++)
            CheckboxListTile(
              dense: true,
              value: sel.contains(i),
              onChanged: (v) => setState(() => v == true ? sel.add(i) : sel.remove(i)),
              title: Text(xs[i].name),
              subtitle: Text(line(xs[i])),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () => Navigator.pop(context, [for (final i in sel.toList()..sort()) xs[i]]),
          child: Text('${sel.length} übernehmen'),
        ),
      ],
    );
  }
}
