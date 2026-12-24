import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';

import '../core/autostart.dart';
import '../core/backup_crypto.dart';
import '../core/models.dart';
import '../core/snapshot.dart';
import '../core/store.dart';
import '../core/style.dart';
import 'common.dart';
import 'company_figures.dart' show editFigureOrder;
import 'dashboard_page.dart';
import 'data_sources_page.dart';
import 'diagnostics_page.dart';
import 'forms.dart';
import 'files.dart';
import 'themes.dart';
import 'widget_editor.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? dataPath;
  final _pSell = <String, TextEditingController>{};
  final _pBuy = <String, TextEditingController>{};
  final _mk = <String, TextEditingController>{}; // ab 0.6.2: Aufschlag Verkauf über Ankauf
  final _finnhub = TextEditingController(text: appStore.apiKeys['finnhub'] ?? '');
  final _alpha = TextEditingController(text: appStore.apiKeys['alphavantage'] ?? '');

  bool _showKeys = false;
  // ab 0.9.0 (Z2): Verkaufsgebühr für Börsenwerte
  late final _feeFix = TextEditingController(text: numToField(appStore.settings.saleFeeFixed));
  late final _feePct = TextEditingController(text: numToField(appStore.settings.saleFeePct * 100));
  double? _zoomDraft; // Regler: erst beim Loslassen anwenden, sonst springt die Oberfläche unter dem Finger

  @override
  void initState() {
    super.initState();
    appStore.dataDir().then((d) {
      if (mounted) setState(() => dataPath = d.path);
    });
    for (final m in metalLabels.keys) {
      final ps = appStore.settings.pauschalSell[m] ?? defaultPauschalSell[m] ?? 1.05;
      final pb = appStore.settings.pauschalBuy[m] ?? defaultPauschalBuy[m] ?? 0.95;
      _pSell[m] = TextEditingController(text: numToField(double.parse(((ps - 1) * 100).toStringAsFixed(2))));
      _pBuy[m] = TextEditingController(text: numToField(double.parse(((pb - 1) * 100).toStringAsFixed(2))));
      _mk[m] = TextEditingController(text: numToField(double.parse((appStore.settings.markupFor(m) * 100).toStringAsFixed(2))));
    }
  }

  Future<void> _export(String name, String Function() content) async {
    try {
      final p = await saveTextFile(name, content());
      if (mounted && p != null) toast(context, 'Gespeichert: $p');
    } catch (e) {
      if (mounted) toast(context, 'Export fehlgeschlagen: $e');
    }
  }

  /// Ab 0.9.0: Kennwort für die Sicherung abfragen. [confirm] = zweimal eingeben (beim Verschlüsseln).
  /// Rückgabe: Kennwort, '' = ohne Kennwort, null = abgebrochen.
  Future<String?> _askPassword({required bool confirm}) async {
    final a = TextEditingController(), b = TextEditingController();
    String? err;
    final r = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(confirm ? 'Sicherung mit Kennwort schützen?' : 'Kennwort der Sicherung'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (confirm)
                const Text('Mit Kennwort ist die Datei ohne dieses Kennwort nicht lesbar (AES-256). '
                    'Ein vergessenes Kennwort lässt sich nicht wiederherstellen.'),
              TextField(controller: a, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Kennwort')),
              if (confirm)
                TextField(controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Kennwort wiederholen')),
              if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: TextStyle(color: Theme.of(c).colorScheme.error))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            if (confirm) TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Ohne Kennwort')),
            FilledButton(
              onPressed: () {
                if (a.text.isEmpty) return set(() => err = 'Bitte ein Kennwort eingeben.');
                if (confirm && a.text.length < 8) return set(() => err = 'Mindestens 8 Zeichen.');
                if (confirm && a.text != b.text) return set(() => err = 'Die Eingaben stimmen nicht überein.');
                Navigator.pop(c, a.text);
              },
              child: Text(confirm ? 'Verschlüsseln' : 'Öffnen'),
            ),
          ],
        ),
      ),
    );
    // Controller nicht sofort freigeben: der Dialog wird noch ausgeblendet und greift dabei darauf zu.
    return r;
  }

  Future<void> _exportBackup(String name) async {
    final pw = await _askPassword(confirm: true);
    if (pw == null || !mounted) return;
    final plain = appStore.exportBackupJson();
    if (pw.isEmpty) return _export(name, () => plain);
    toast(context, 'Verschlüssele …');
    try {
      final enc = await Isolate.run(() => encryptBackup(plain, pw));
      if (!mounted) return;
      await _export(name.replaceAll('.json', '_verschluesselt.json'), () => enc);
    } catch (e) {
      if (mounted) toast(context, 'Verschlüsseln fehlgeschlagen: $e');
    }
  }

  Future<void> _importBackup() async {
    if (!await confirm(context, 'Bestand ersetzen?',
        'Die Sicherung ersetzt alle Positionen, Buchungen, Stichtagspreise, Kacheln und Einstellungen.')) {
      return;
    }
    try {
      var text = await pickTextFile(['json']);
      if (text == null || !mounted) return;
      if (isEncryptedBackup(text)) {
        final pw = await _askPassword(confirm: false);
        if (pw == null || pw.isEmpty || !mounted) return;
        final enc = text;
        try {
          text = await Isolate.run(() => decryptBackup(enc, pw));
        } on FormatException catch (e) {
          if (mounted) toast(context, e.message);
          return;
        }
      }
      final msg = appStore.importBackupJson(text);
      await appStore.commit();
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Import'),
            content: SingleChildScrollView(child: Text(msg)),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
    } catch (e) {
      if (mounted) toast(context, 'Import fehlgeschlagen: $e');
    }
  }

  Future<void> _import(List<String> ext, String Function(String) apply,
      {bool replaces = false, String? confirmTitle, String? confirmText}) async {
    if (replaces &&
        !await confirm(context, confirmTitle ?? 'Bestand ersetzen?',
            confirmText ?? 'Die Sicherung ersetzt alle Positionen, Buchungen, Stichtagspreise, Kacheln und Einstellungen.')) {
      return;
    }
    try {
      final text = await pickTextFile(ext);
      if (text == null) return;
      final msg = apply(text);
      await appStore.commit();
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Import'),
            content: SingleChildScrollView(child: Text(msg)),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
    } catch (e) {
      if (mounted) toast(context, 'Import fehlgeschlagen: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = appStore.settings;
    final theme = Theme.of(context);
    final stamp = isoDay(DateTime.now());
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) => ListView(padding: pagePadding(context), children: [
        Text('HeimTicker $appVersion · Build $appBuild', style: theme.textTheme.titleLarge),
        const SizedBox(height: 16),
        Text('Portfolioentwicklung', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          value: s.pointsPerYear,
          decoration: const InputDecoration(
            labelText: 'Messpunkte pro Jahr',
            helperText: 'Gemessen wird am Periodenende, dazu am Erstkauf und heute. '
                'Für 10–20 Jahre reicht quartalsweise.',
          ),
          items: [
            for (final e in pointsPerYearLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) async {
            s.pointsPerYear = v!;
            await appStore.commit();
          },
        ),
        const SizedBox(height: 12),
        // ab 0.9.0 (Z2)
        Text('Verkaufswert von Aktien/ETF: Verkaufsgebühr abziehen (optional)', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 150,
            child: TextField(
              controller: _feeFix,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'fest je Position', suffixText: '€'),
            ),
          ),
          SizedBox(
            width: 150,
            child: TextField(
              controller: _feePct,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'vom Kurswert', suffixText: '%'),
            ),
          ),
          FilledButton.tonal(
            onPressed: () async {
              final f = parseUserNum(_feeFix.text) ?? 0.0, p = parseUserNum(_feePct.text) ?? 0.0;
              if (f < 0 || f > 1000 || p < 0 || p > 10) {
                toast(context, 'Gebühr: 0–1.000 € bzw. 0–10 %.');
                return;
              }
              s.saleFeeFixed = f;
              s.saleFeePct = p / 100;
              await appStore.commit();
              if (context.mounted) toast(context, 'Verkaufsgebühr gespeichert.');
            },
            child: const Text('Übernehmen'),
          ),
        ]),
        Text('Gilt für „Verkaufswert“ und Entwicklung; Edelmetall nutzt ohnehin den Händler-Ankaufspreis. '
            'Standard 0 (keine Gebühr).',
            style: theme.textTheme.bodySmall),
        const Divider(height: 40),
        Text('Edelmetall', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: s.metalBasis,
          decoration: const InputDecoration(
            labelText: 'Bewertung von Gold- und Silberprodukten',
            helperText: 'Ankaufswert = was ein Händler beim Verkauf zahlen würde (Standard)',
          ),
          items: [
            for (final e in metalBasisLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) async {
            s.metalBasis = v!;
            await appStore.commit();
          },
        ),
        const SizedBox(height: 16),
        Text('Pauschalabweichung zum Online-Preis in % – gilt vor dem ersten Stichtag einer Position und '
            'liefert die Spanne, solange keine Stichtage mit beiden Seiten erfasst sind.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        for (final m in metalLabels.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(width: 90, child: Text(m.value)),
              Expanded(
                child: TextField(
                  controller: _pSell[m.key],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Händler verkauft', suffixText: '%'),
                  onSubmitted: (_) => _savePauschal(),
                  onEditingComplete: _savePauschal,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _pBuy[m.key],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Händler kauft', suffixText: '%'),
                  onSubmitted: (_) => _savePauschal(),
                  onEditingComplete: _savePauschal,
                ),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        Text('Händlerpreise mit nur einer Seite (Seitenimport oder Tabelle): Verkauf liegt so viel über Ankauf',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(spacing: 12, runSpacing: 8, children: [
          for (final m in metalLabels.entries)
            SizedBox(
              width: 130,
              child: TextField(
                controller: _mk[m.key],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: m.value, suffixText: '%'),
                onSubmitted: (_) => _savePauschal(),
                onEditingComplete: _savePauschal,
              ),
            ),
        ]),
        const SizedBox(height: 8),
        // ab 0.11.0: Händlerseiten als Händlerprofile unter „Datenquellen“ (keine voreingerichteten Händler)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.storefront_outlined),
          title: const Text('Händlerprofile'),
          subtitle: Text(s.dealerProfiles.isEmpty
              ? 'keine eingerichtet – importieren oder eigene Seite eintragen'
              : '${s.dealerProfiles.where((p) => p.enabled).length} von ${s.dealerProfiles.length} eingeschaltet · '
                  '${s.dealerLinks.length} Seiten'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DataSourcesPage(scrollToDealers: true))),
        ),
        // ab 0.13.0 (B137): Reihenfolge der Abschnitte in den Geschäftszahlen
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.reorder),
          title: const Text('Geschäftszahlen: Abschnitte ordnen'),
          subtitle: const Text('Wachstum, Vom Umsatz zum Gewinn, Cash, Je Aktie, Bilanz, Bewertung'),
          onTap: () => editFigureOrder(context),
        ),
        const Divider(height: 40),
        Text('Darstellung', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: s.density,
          decoration: const InputDecoration(
              labelText: 'Dichte', helperText: 'Kompakt: engere Abstände, mehr Inhalt pro Seite (Tablet/kleine Bildschirme)'),
          items: [for (final e in densityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) async {
            s.density = v!;
            await appStore.commit();
          },
        ),
        Row(children: [
          const Text('Anzeigegröße'),
          Expanded(
            child: Slider(
              value: _zoomDraft ?? s.uiZoom,
              min: 0.7,
              max: 1.3,
              divisions: 12,
              label: '${((_zoomDraft ?? s.uiZoom) * 100).round()} %',
              onChanged: (v) => setState(() => _zoomDraft = (v * 20).round() / 20),
              onChangeEnd: (v) async {
                s.uiZoom = (v * 20).round() / 20;
                setState(() => _zoomDraft = null);
                await appStore.commit();
              },
            ),
          ),
          SizedBox(
              width: 52, child: Text('${((_zoomDraft ?? s.uiZoom) * 100).round()} %', textAlign: TextAlign.right)),
        ]),
        Wrap(spacing: 8, children: [
          for (final z in const [0.8, 0.9, 1.0])
            ActionChip(
              label: Text('${(z * 100).round()} %'),
              onPressed: () async {
                s.uiZoom = z;
                await appStore.commit();
              },
            ),
        ]),
        Text('Verkleinert die ganze Oberfläche, z. B. auf 90 %, wenn unten Knöpfe abgeschnitten sind.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        ..._designSection(context),
        const Divider(height: 32),
        ..._categorySection(context),
        if (Platform.isLinux) ...[
          const Divider(height: 32),
          Text('Linux', style: theme.textTheme.titleMedium),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mini-Fenster beim Anmelden starten'),
            subtitle: const Text('Für Linux Mint (Cinnamon), Ubuntu/Fedora (GNOME) und XFCE, wo es kein KDE-Widget gibt. '
                'Legt ~/.config/autostart/heimticker-mini.desktop an.'),
            value: autostartEnabled(),
            onChanged: (v) async {
              final err = setAutostart(v);
              s.autostartMini = v && err == null;
              await appStore.commit();
              if (err != null && mounted) toast(this.context, 'Autostart: $err');
            },
          ),
        ],
        const Divider(height: 32),
        Text('Nachrichten', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final e in newsSourceLabels.entries)
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(e.value),
            value: s.newsSources.contains(e.key),
            onChanged: (v) async {
              v ? s.newsSources.add(e.key) : s.newsSources.remove(e.key);
              await appStore.commit();
            },
          ),
        if (s.newsSources.contains('FINNHUB') || s.newsSources.contains('ALPHAVANTAGE')) ...[
          if (s.newsSources.contains('FINNHUB'))
            TextField(
              controller: _finnhub,
              obscureText: !_showKeys,
              decoration: const InputDecoration(
                  labelText: 'Finnhub API-Schlüssel', helperText: 'kostenlos unter finnhub.io; nur private Nutzung'),
              onSubmitted: (v) => _saveKey('finnhub', v),
            ),
          if (s.newsSources.contains('ALPHAVANTAGE'))
            TextField(
              controller: _alpha,
              obscureText: !_showKeys,
              decoration: const InputDecoration(
                  labelText: 'Alpha Vantage API-Schlüssel',
                  helperText: 'kostenlos unter alphavantage.co; wenige Abrufe am Tag – je Position einer'),
              onSubmitted: (v) => _saveKey('alphavantage', v),
            ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Schlüssel anzeigen'),
            value: _showKeys,
            onChanged: (v) => setState(() => _showKeys = v ?? false),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.key),
              label: const Text('Schlüssel speichern'),
              onPressed: () async {
                if (s.newsSources.contains('FINNHUB')) await _saveKey('finnhub', _finnhub.text);
                if (s.newsSources.contains('ALPHAVANTAGE')) await _saveKey('alphavantage', _alpha.text);
              },
            ),
          ),
          Text('Schlüssel liegen nur im Schlüsselspeicher dieses Geräts und gehen nicht in Sicherungen. '
              'Der Alpha-Vantage-Schlüssel gilt auch für Kurse (Einstellungen › Datenquellen). '
              'Finnhub und Alpha Vantage liefern vor allem US-Werte.',
              style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: s.newsScope,
          decoration: const InputDecoration(labelText: 'Nachrichten holen für'),
          items: [for (final e in newsScopeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) async {
            s.newsScope = v!;
            await appStore.commit();
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          value: const [7, 14, 30, 60, 90].contains(s.newsDays) ? s.newsDays : 30,
          decoration: const InputDecoration(labelText: 'Schlagzeilen aufbewahren'),
          items: [for (final d in const [7, 14, 30, 60, 90]) DropdownMenuItem(value: d, child: Text('$d Tage'))],
          onChanged: (v) async {
            s.newsDays = v!;
            await appStore.commit();
          },
        ),
        const SizedBox(height: 4),
        Text('Gespeichert werden nur Schlagzeile, Quelle, Zeit und Link. EQS-Meldungen werden über die '
            'Google-News-Suche auf eqs-news.com gefunden; der Suchbegriff je Position ist in der Position einstellbar.',
            style: theme.textTheme.bodySmall),
        const Divider(height: 32),
        Text('Analysen', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButton<String>(
          isExpanded: true,
          value: s.benchmark,
          items: [
            for (final e in benchmarkLabels.entries)
              DropdownMenuItem(value: e.key, child: Text('${e.value} · ${e.key}', overflow: TextOverflow.ellipsis)),
            if (!benchmarkLabels.containsKey(s.benchmark))
              DropdownMenuItem(value: s.benchmark, child: Text('Eigenes Symbol · ${s.benchmark}', overflow: TextOverflow.ellipsis)),
            if (s.benchmark != '__eigen__')
              const DropdownMenuItem(value: '__eigen__', child: Text('Eigenes Yahoo-Symbol …')),
          ],
          onChanged: (v) async {
            if (v == null) return;
            final symbol = v == '__eigen__'
                ? await askText(context, 'Vergleichsmaßstab', 'Yahoo-Symbol',
                    benchmarkLabels.containsKey(s.benchmark) ? '' : s.benchmark)
                : v;
            if (!mounted || symbol == null || symbol.isEmpty) return;
            if (!RegExp(r'^[A-Za-z0-9^][A-Za-z0-9.=_^-]{0,39}$').hasMatch(symbol)) {
              toast(context, 'Bitte ein gültiges Börsensymbol eingeben.');
              return;
            }
            setState(() => s.benchmark = symbol);
            await appStore.commit();
          },
        ),
        Text('Vergleichsmaßstab: ${s.benchmark} · Laden über „Kurse aktualisieren“. '
            'Kursvergleich, keine automatische Wiederanlage von Ausschüttungen.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: s.secContact,
          decoration: const InputDecoration(
            labelText: 'E-Mail für SEC-Abrufe (Geschäftszahlen US-Firmen)',
            helperText: 'Die SEC verlangt eine Kontaktangabe im Abruf; sie verlässt das Gerät nur in Richtung sec.gov.',
          ),
          onFieldSubmitted: (v) async {
            s.secContact = v.trim();
            await appStore.commit();
          },
          onChanged: (v) => s.secContact = v.trim(),
        ),
        const Divider(height: 32),
        Text('Online-Chart', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: s.tradingView,
          decoration: const InputDecoration(
            labelText: 'Online-Chart eines externen Anbieters anbieten',
            helperText: 'Online-Ansicht mit Daten des Anbieters; nicht Teil der lokalen Auswertung.',
          ),
          items: [for (final e in tradingViewLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) async {
            s.tradingView = v!;
            await appStore.commit();
          },
        ),
        const SizedBox(height: 4),
        Text('Eingebettet wird das kostenlose Chart-Widget des Anbieters (Hinweis des Anbieters bleibt sichtbar, siehe Datenquellen). '
            'Unter Linux und Windows öffnet sich der Chart im Browser.',
            style: theme.textTheme.bodySmall),
        const Divider(height: 32),
        Text('Export', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
            onPressed: () => _export('bestandsveraenderungen_$stamp.csv', appStore.exportTransactionsCsv),
            child: const Text('Bestandsveränderungen (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _export('stichtagspreise_$stamp.csv', appStore.exportManualPricesCsv),
            child: const Text('Stichtagspreise (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _export('haendlerkurse_$stamp.csv', appStore.exportDealerQuotesCsv),
            child: const Text('Händlerpreise Gold/Silber (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _export('portfoliohistorie_$stamp.csv', appStore.exportHistoryCsv),
            child: const Text('Portfoliohistorie (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _export('listen_$stamp.csv', appStore.exportListsCsv),
            child: const Text('Listen (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _export('heimticker-einstellungen_$stamp.json', appStore.exportSettingsJson),
            child: const Text('Einstellungen, Listen, Widgets (JSON)'),
          ),
          OutlinedButton(
            onPressed: () => _exportBackup('heimticker-sicherung_$stamp.json'),
            child: const Text('Komplettsicherung (JSON, optional mit Kennwort)'),
          ),
        ]),
        const SizedBox(height: 24),
        Text('Import', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
            onPressed: () => _import(['csv', 'txt'], appStore.importTransactionsCsv),
            child: const Text('Bestandsveränderungen (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _import(['csv', 'txt'], appStore.importManualPricesCsv),
            child: const Text('Stichtagspreise (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _import(['csv', 'txt'], appStore.importDealerQuotesCsv),
            child: const Text('Händlerpreise Gold/Silber (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _import(['csv', 'txt'], appStore.importListsCsv),
            child: const Text('Listen (CSV)'),
          ),
          OutlinedButton(
            onPressed: () => _import(['json'], appStore.importSettingsJson,
                replaces: true,
                confirmTitle: 'Einstellungen übernehmen?',
                confirmText: 'Ersetzt Einstellungen, Kacheln und Dashboards. Listen werden nach Namen ergänzt '
                    'bzw. ersetzt. Bestand, Buchungen und API-Schlüssel bleiben unverändert.'),
            child: const Text('Einstellungen, Listen, Widgets (JSON)'),
          ),
          OutlinedButton(
            onPressed: _importBackup,
            child: const Text('Komplettsicherung (JSON, auch verschlüsselt)'),
          ),
        ]),
        const SizedBox(height: 8),
        Text('CSV-Format: UTF-8, Semikolon, Dezimalkomma, Datum JJJJ-MM-TT. '
            'Importierte Buchungen und Listen werden ergänzt, nicht ersetzt. '
            'Die Einstellungsdatei enthält keinen Bestand und keine API-Schlüssel – gut zum Übertragen auf ein anderes Gerät.',
            style: theme.textTheme.bodySmall),
        const Divider(height: 40),
        AndroidWidgetSection(onChanged: appStore.commit),
        const Divider(height: 40),
        Text('Meine Widgets und Dashboards', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text('Jede Kachel ist als Android- und KDE-Widget wählbar; Dashboards gruppieren Kacheln für die '
            'Übersicht, das Mini-Fenster und das KDE-Widget im Dashboard-Modus.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        for (final t in appStore.tiles)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(_tileIcon(t.type)),
            title: Text(_tileTitle(t)),
            trailing: IconButton(tooltip: 'Widget duplizieren', icon: const Icon(Icons.copy_outlined),
                onPressed: () => openWidgetEditor(context, preset: t)),
            subtitle: Text('${tileTypeLabels[t.type] ?? t.type} · ${widgetRangeLabels[t.range] ?? t.range} · ${cellLabels[t.cellsOrDefault] ?? t.size} · '
                'in: ${appStore.dashboards.where((d) => d.tileIds.contains(t.id)).map((d) => d.name).join(', ').ifEmpty('kein Dashboard')}'),
            onTap: () async {
              final r = await editTile(context, t);
              if (r != null) await applyTileResult(r, t);
            },
          ),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Widget anlegen'),
            onPressed: () async {
              final r = await editTile(context);
              if (r != null) await applyTileResult(r);
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.dashboard_customize_outlined),
            label: const Text('Dashboard anlegen'),
            onPressed: () async {
              final name = await askText(context, 'Neues Dashboard', 'Name', '');
              if (name == null || name.isEmpty) return;
              appStore.dashboards.add(Dashboard(id: appStore.newId(), name: name));
              await appStore.commit();
            },
          ),
        ]),
        const SizedBox(height: 8),
        Text(_widgetHelp(), style: theme.textTheme.bodySmall),
        const Divider(height: 40),
        Text('Über', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text('HeimTicker $appVersion · Datenordner: ${dataPath ?? '…'} (Startprotokoll: startup.log)\n'
            '${dataSourceSummary()} Keine Anlageberatung.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.hub_outlined),
              label: const Text('Datenquellen'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DataSourcesPage())),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.gavel_outlined),
              label: const Text('Nutzungshinweise'),
              onPressed: () => showUsageNotes(context),
            ),
            OutlinedButton.icon(
            icon: const Icon(Icons.monitor_heart_outlined),
            label: const Text('Diagnose: Datenquellen'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DiagnosticsPage())),
          ),
          ]),
        ),
        const SizedBox(height: 12),
        Text('Datenschutz', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
            [
              privacyNotice,
              if (Platform.isAndroid) 'Android-Sicherung (Google-Konto, Geräteübertragung) ist für HeimTicker abgeschaltet.',
              'Sicherungsdateien lassen sich mit Kennwort verschlüsseln; CSV-Exporte sind unverschlüsselt.',
            ].join(' '),
            style: theme.textTheme.bodySmall),
      ]),
    );
  }

  Future<void> _saveKey(String name, String v) async {
    final ok = await appStore.saveApiKey(name, v);
    if (mounted) {
      toast(context, ok ? 'Schlüssel gespeichert' : 'Kein Schlüsselspeicher erreichbar – Schlüssel gilt nur bis zum Beenden');
    }
  }

  Future<void> _savePauschal() async {
    for (final m in metalLabels.keys) {
      final vs = parseUserNum(_pSell[m]!.text), vb = parseUserNum(_pBuy[m]!.text);
      if (vs != null) appStore.settings.pauschalSell[m] = 1 + vs / 100;
      if (vb != null) appStore.settings.pauschalBuy[m] = 1 + vb / 100;
      final mk = parseUserNum(_mk[m]!.text);
      if (mk != null && mk >= 0) appStore.settings.importMarkup[m] = mk / 100;
    }
    await appStore.commit();
    if (mounted) toast(context, 'Pauschalwerte gespeichert');
  }

  String _tileTitle(TileConfig t) {
    if (t.title.isNotEmpty) return t.title;
    final inst = appStore.instruments[t.instrumentId];
    return inst?.name ?? tileTypeLabels[t.type] ?? t.type;
  }

  // ------------------------------------------------------------------ Design (ab 0.5.1)

  List<Widget> _designSection(BuildContext context) {
    final s = appStore.settings;
    final theme = Theme.of(context);
    Widget designCard(String id) {
      final p = id == 'SYSTEM' ? palettes['KLASSIK']! : palettes[id]!;
      final p2 = id == 'SYSTEM' ? palettes['NACHTBLAU']! : p;
      final sel = s.theme == id;
      return InkWell(
        onTap: () async {
          s.theme = id;
          await appStore.commit();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 128,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? theme.colorScheme.primary : theme.dividerColor, width: sel ? 3 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 54,
                child: Row(children: [
                  for (final q in {p, p2})
                    Expanded(
                      child: Container(
                        color: hx(q.bg),
                        padding: const EdgeInsets.all(6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(height: 8, width: 40, color: hx(q.accent)),
                          const SizedBox(height: 4),
                          Container(height: 18, decoration: BoxDecoration(color: hx(q.panel), borderRadius: BorderRadius.circular(3))),
                          const SizedBox(height: 3),
                          Row(children: [
                            Container(height: 4, width: 14, color: hx(q.up)),
                            const SizedBox(width: 3),
                            Container(height: 4, width: 14, color: hx(q.down)),
                          ]),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            Text(themeLabels[id]!.split(' (').first, style: theme.textTheme.labelLarge),
            Text(id == 'SYSTEM' ? 'hell/dunkel automatisch' : (p.dark ? 'dunkel' : 'hell'), style: theme.textTheme.bodySmall),
          ]),
        ),
      );
    }

    return [
      Text('Design (aus Heimora)', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(spacing: 10, runSpacing: 10, children: [for (final id in themeLabels.keys) designCard(id)]),
      const SizedBox(height: 16),
      Text('Hintergrund der Übersicht', style: theme.textTheme.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final e in backgroundLabels.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: effectiveBackground(s) == e.key,
            onSelected: (_) async {
              if (e.key == 'EIGEN') {
                await _pickBackground();
                return;
              }
              s.background = e.key;
              await appStore.commit();
            },
          ),
      ]),
      if (effectiveBackground(s) != 'KEIN') ...[
        Row(children: [
          const Text('Abdunkeln'),
          Expanded(
            child: Slider(
              value: s.backgroundDim,
              max: 0.8,
              divisions: 16,
              label: '${(s.backgroundDim * 100).round()} %',
              onChanged: (v) {
                s.backgroundDim = v;
                appStore.touch();
              },
              onChangeEnd: (_) => appStore.commit(),
            ),
          ),
          SizedBox(width: 48, child: Text('${(s.backgroundDim * 100).round()} %', textAlign: TextAlign.right)),
        ]),
      ],
      const SizedBox(height: 8),
      Text('Kachelstil', style: theme.textTheme.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final e in tileStyleLabels.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: s.tileStyle == e.key,
            onSelected: (_) async {
              s.tileStyle = e.key;
              await appStore.commit();
            },
          ),
      ]),
      const SizedBox(height: 10),
      // Vorschau: Hintergrund mit zwei Beispielkacheln im gewählten Stil
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 150,
          child: DashboardBackground(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                for (final (t, v, up) in const [('Mein Portfolio', '+12,4 %', true), ('Silber 1 oz', '−1,8 %', false)])
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.all(4),
                      padding: const EdgeInsets.all(12),
                      decoration: tileDecoration(context, overImage: backgroundImage(s) != null),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t, style: theme.textTheme.titleSmall),
                        const Spacer(),
                        Text(v, style: theme.textTheme.headlineSmall?.copyWith(color: changeColor(context, up))),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ];
  }

  Future<void> _pickBackground() async {
    try {
      final r = await pickImageFile();
      if (r == null) return;
      final (bytes, ext) = r;
      final d = await appStore.dataDir();
      final f = File('${d.path}${Platform.pathSeparator}hintergrund.$ext');
      await f.writeAsBytes(bytes, flush: true);
      imageCache.clear();
      imageCache.clearLiveImages();
      appStore.settings
        ..background = 'EIGEN'
        ..backgroundPath = f.path;
      await appStore.commit();
    } catch (e) {
      if (mounted) toast(context, 'Bild konnte nicht übernommen werden: $e');
    }
  }

  // ------------------------------------------------------------------ Kategorien (ab 0.5.1)

  List<Widget> _categorySection(BuildContext context) {
    final s = appStore.settings;
    final theme = Theme.of(context);
    final used = {for (final i in appStore.instruments.values) assetClassOf(i)};
    return [
      Text('Assetkategorien', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      Text('Für Berichte und Aufteilung. Jede Position hat eine Kategorie – automatisch aus der Art oder in der Position gewählt.',
          style: theme.textTheme.bodySmall),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final c in s.assetClasses)
          InputChip(
            label: Text(c),
            onDeleted: used.contains(c) && defaultAssetClasses.contains(c)
                ? null
                : () async {
                    s.assetClasses.remove(c);
                    for (final i in appStore.instruments.values.where((i) => i.assetClass == c)) {
                      i.assetClass = '';
                    }
                    await appStore.commit();
                  },
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('Kategorie'),
          onPressed: () async {
            final name = await askText(context, 'Neue Assetkategorie', 'Name, z. B. Anleihen', '');
            if (name == null || name.isEmpty || s.assetClasses.contains(name)) return;
            s.assetClasses.add(name);
            await appStore.commit();
          },
        ),
      ]),
    ];
  }

  IconData _tileIcon(String type) => switch (type) {
        'PORTFOLIO_CHART' || 'KURSCHART' => Icons.show_chart,
        'PORTFOLIO_BENCH' || 'KURS_BENCH' => Icons.stacked_line_chart,
        'AMPEL' || 'ANALYSE' => Icons.traffic_outlined,
        'FIRMA' => Icons.business_outlined,
        'SPEZIAL' => Icons.insights_outlined,
        'POSITIONEN' => Icons.table_chart_outlined,
        'FAVORITEN' => Icons.star_outline,
        'LISTE' => Icons.format_list_bulleted,
        'VERGLEICH' => Icons.stacked_line_chart,
        'PORTFOLIO' => Icons.account_balance_wallet_outlined,
        _ => Icons.widgets_outlined,
      };

  String _widgetHelp() {
    final tiles = appStore.tiles.length;
    if (Platform.isAndroid) {
      return 'Startbildschirm lange drücken › Widgets › HeimTicker. Beim Platzieren ein eigenes Android-Widget '
          'oder eine vorhandene Kachel auswählen. Werte aktualisieren sich, wenn die App Kurse lädt.';
    }
    if (Platform.isLinux) {
      return 'KDE Plasma: Rechtsklick auf den Desktop › Miniprogramme hinzufügen › „HeimTicker“. In den Einstellungen '
          'des Miniprogramms wählst du eine der $tiles Kacheln oder ein ganzes Dashboard. '
          'Datei: ${linuxWidgetPath() ?? '–'}\n'
          'Andere Desktops: Mini-Fenster mit „heimticker --mini“ starten.';
    }
    return 'Mini-Fenster: Startmenü › „HeimTicker Mini“ oder „HeimTicker.exe --mini“. Es bleibt im Vordergrund und '
        'aktualisiert alle 15 Minuten.';
  }
}

extension _IfEmpty on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
