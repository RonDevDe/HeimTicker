// Einstellungen › Datenquellen (ab 0.11.0, Mockup-Zeichenfläche 16):
// Quelle je Datenart, Anbieterkarten mit persönlicher Einrichtung, Schlüssel und Verbindungstest,
// Händlerprofile, Nutzungshinweis beim ersten Start.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../core/dealer_profiles.dart';
import '../core/market_data.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';
import 'files.dart';
import 'links.dart';
import 'wiki_page.dart' show MarkdownText;

/// Kurzfassung für „Über“ und Diagnose.
String dataSourceSummary() {
  final s = appStore.settings;
  String n(String id) => id == sourceOff ? 'aus' : (providerById(id)?.name ?? id);
  final q = s.isOn(s.srcQuotes) ? n(s.srcQuotes) : '${n(s.srcQuotes)} (nicht eingerichtet)';
  return 'Kurse: $q · Wechselkurse: ${n(s.srcFx)} · Edelmetall-Bezugskurse: '
      '${s.srcMetal == providerYahoo && !appStore.yahooActive ? 'aus (Yahoo nicht eingerichtet)' : n(s.srcMetal)}. '
      'Für jeden Anbieter gelten dessen Nutzungsbedingungen; HeimTicker ruft nur von diesem Gerät aus ab.';
}

/// NUTZUNGSHINWEISE.md (liegt als Datei im Paket und im Quellcode) anzeigen.
Future<void> showUsageNotes(BuildContext context) async {
  String text;
  try {
    text = await rootBundle.loadString('NUTZUNGSHINWEISE.md');
  } catch (_) {
    text = 'Die Nutzungshinweise konnten nicht geladen werden. Sie liegen im Quellcode als NUTZUNGSHINWEISE.md.';
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Nutzungshinweise')),
        body: ListView(padding: const EdgeInsets.all(16), children: [MarkdownText(text)]),
      ),
    ),
  );
}

/// Hinweis beim ersten Start (B120) – auch einmal nach dem Update bestehender Installationen.
Future<void> maybeShowUsageNotice(BuildContext context) async {
  if (appStore.settings.noticeAck.isNotEmpty) return;
  final legacy = appStore.yahooActive; // bestehende Installation: Yahoo läuft schon
  final r = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UsageNoticeDialog(yahooPreset: legacy),
  );
  if (r == null) return;
  final s = appStore.settings;
  s.noticeAck = isoDay(today());
  final was = appStore.yahooActive;
  s.providerOn[providerYahoo] = r;
  if (r) s.providerAck[providerYahoo] = isoDay(today());
  await appStore.commit();
  if (r && !was) await appStore.refreshPrices(force: true);
}

class _UsageNoticeDialog extends StatefulWidget {
  final bool yahooPreset;
  const _UsageNoticeDialog({required this.yahooPreset});
  @override
  State<_UsageNoticeDialog> createState() => _UsageNoticeDialogState();
}

class _UsageNoticeDialogState extends State<_UsageNoticeDialog> {
  bool _read = false;
  late bool _yahoo = widget.yahooPreset;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final yahoo = providerById(providerYahoo)!;
    return AlertDialog(
      title: Text(widget.yahooPreset ? 'Hinweis zu den Datenquellen' : 'Willkommen bei HeimTicker'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                'HeimTicker bereitet Kurse auf, die dein Gerät selbst bei den gewählten Anbietern abruft – ohne Server, '
                'ohne Konto bei uns. Für jeden Anbieter gelten dessen Nutzungsbedingungen.',
                style: t.bodyMedium),
            const SizedBox(height: 8),
            Text('Yahoo Finance (Voreinstellung): ${yahoo.hint}', style: t.bodySmall),
            const SizedBox(height: 8),
            Text('Andere Anbieter richtest du unter Einstellungen › Datenquellen mit eigenem Schlüssel ein.', style: t.bodySmall),
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              TextButton(onPressed: () => showUsageNotes(context), child: const Text('Nutzungshinweise lesen')),
              TextButton(onPressed: () => openUrl(context, yahoo.termsUrl), child: const Text('Yahoo-Nutzungsbedingungen')),
            ]),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _read,
              onChanged: (v) => setState(() => _read = v ?? false),
              title: const Text('Ich habe die Nutzungshinweise gelesen.'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _yahoo,
              onChanged: (v) => setState(() => _yahoo = v ?? false),
              title: const Text('Yahoo Finance für meinen persönlichen Gebrauch einrichten'),
              subtitle: const Text('später unter Einstellungen › Datenquellen änderbar; ohne Yahoo gibt es Kurse erst, '
                  'wenn ein anderer Anbieter eingerichtet ist'),
            ),
          ]),
        ),
      ),
      actions: [
        FilledButton(onPressed: _read ? () => Navigator.pop(context, _yahoo) : null, child: const Text('Weiter')),
      ],
    );
  }
}

/// Persönliche Einrichtung eines Anbieters: Bedingungen lesen und bestätigen.
Future<bool> confirmProviderTerms(BuildContext context, ProviderMeta m) async {
  var ok = false;
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('${m.name} einrichten'),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.hint.isNotEmpty) Text(m.hint),
            if (m.freeTier.isNotEmpty) ...[const SizedBox(height: 8), Text('Kostenloser Zugang: ${m.freeTier}.')],
            const SizedBox(height: 8),
            Text(
                m.keyMode == KeyMode.required
                    ? 'Du brauchst einen eigenen API-Schlüssel. Er bleibt nur auf diesem Gerät (Schlüsselspeicher) '
                        'und geht nicht in die Sicherung.'
                    : 'Abrufe laufen nur von diesem Gerät aus, für dich.',
                style: Theme.of(c).textTheme.bodySmall),
            TextButton(onPressed: () => openUrl(c, m.termsUrl), child: const Text('Nutzungsbedingungen öffnen')),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: ok,
              onChanged: (v) => set(() => ok = v ?? false),
              title: Text(m.personal
                  ? 'Ich habe die Nutzungsbedingungen gelesen und nutze ${m.name} nur für mich persönlich.'
                  : 'Ich habe die Nutzungsbedingungen gelesen.'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: ok ? () => Navigator.pop(c, true) : null, child: const Text('Einrichten')),
        ],
      ),
    ),
  );
  return r == true;
}

/// Hinweis vor dem ersten Abruf von einer Händlerseite bzw. beim Einschalten eines Händlerprofils.
Future<bool> confirmDealerTerms(BuildContext context, DealerProfile p) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Händlerprofil „${p.name}“'),
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Für Abrufe von der Händlerseite gelten die Nutzungsbedingungen des Händlers. Viele Händler '
              'untersagen automatisierte Abrufe. HeimTicker liest die Seite nur auf deinen Knopfdruck und zeigt die '
              'Preise vor dem Speichern zur Prüfung. Die Verantwortung für den Abruf liegt bei dir.'),
          if (p.terms.isNotEmpty)
            TextButton(onPressed: () => openUrl(c, p.terms), child: const Text('Bedingungen des Händlers öffnen')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Verstanden')),
      ],
    ),
  );
  return r == true;
}

class DataSourcesPage extends StatefulWidget {
  final bool scrollToDealers;
  const DataSourcesPage({super.key, this.scrollToDealers = false});
  @override
  State<DataSourcesPage> createState() => _DataSourcesPageState();
}

class _DataSourcesPageState extends State<DataSourcesPage> {
  final _dealersKey = GlobalKey();
  final Map<String, TextEditingController> _key = {};
  final Set<String> _show = {};
  final Set<String> _testing = {};

  @override
  void initState() {
    super.initState();
    for (final m in marketProviders) {
      if (m.keyMode != KeyMode.none) _key[m.id] = TextEditingController(text: appStore.keyOf(m.id));
    }
    if (widget.scrollToDealers) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _dealersKey.currentContext;
        if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300));
      });
    }
  }

  @override
  void dispose() {
    for (final c in _key.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _setOn(ProviderMeta m, bool on) async {
    final s = appStore.settings;
    if (on && (s.providerAck[m.id] ?? '').isEmpty) {
      if (!await confirmProviderTerms(context, m)) return;
      s.providerAck[m.id] = isoDay(today());
    }
    s.providerOn[m.id] = on;
    await appStore.commit();
  }

  Future<void> _saveKey(ProviderMeta m) async {
    final ok = await appStore.saveProviderKey(m.id, _key[m.id]!.text);
    if (!mounted) return;
    toast(context, ok ? 'Schlüssel gespeichert (nur auf diesem Gerät)' : 'Kein Schlüsselspeicher erreichbar – der Schlüssel gilt nur bis zum Beenden.');
  }

  Future<void> _test(ProviderMeta m) async {
    setState(() => _testing.add(m.id));
    String msg;
    try {
      msg = await appStore.testProvider(m.id);
    } catch (e) {
      msg = '✘ $e';
    }
    if (!mounted) return;
    setState(() => _testing.remove(m.id));
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(m.name),
        content: Text(msg),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _setSource(String kind, String? id) async {
    if (id == null) return;
    final s = appStore.settings;
    switch (kind) {
      case 'quotes':
        s.srcQuotes = id;
      case 'search':
        s.srcSearch = id;
      case 'fx':
        s.srcFx = id;
      case 'metal':
        s.srcMetal = id;
    }
    await appStore.commit();
    if (!mounted || kind != 'quotes') return;
    if (!s.isOn(id)) {
      toast(context, '${providerById(id)?.name ?? id} ist noch nicht eingerichtet – unten einschalten.');
      return;
    }
    if (await confirm(context, 'Kurse neu laden?',
        'Positionen, Buchungen und die gespeicherte Historie bleiben erhalten. Die Kursreihen werden aus der neuen Quelle geladen.')) {
      await appStore.refreshPrices();
      if (mounted && appStore.lastError != null) toast(context, appStore.lastError!);
    }
  }

  Widget _sourceDropdown(String label, String kind, String value, List<String> ids) {
    final s = appStore.settings;
    final v = ids.contains(value) ? value : ids.first;
    return DropdownButtonFormField<String>(
      value: v,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final id in ids)
          DropdownMenuItem(
            value: id,
            child: Text(id == sourceOff
                ? 'aus (nur Händler- und Stichtagspreise)'
                : '${providerById(id)?.name ?? id}${s.isOn(id) ? '' : ' – nicht eingerichtet'}'),
          ),
      ],
      onChanged: (x) => _setSource(kind, x),
    );
  }

  Widget _tag(BuildContext context, String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(border: Border.all(color: c), borderRadius: BorderRadius.circular(9)),
        child: Text(t, style: TextStyle(fontSize: 11, color: c)),
      );

  Widget _providerCard(BuildContext context, ProviderMeta m) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = appStore.settings;
    final on = m.id == providerFrankfurter ? true : s.isOn(m.id);
    final status = appStore.gate.statusText(m);
    final ack = s.providerAck[m.id] ?? '';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(m.name, style: theme.textTheme.titleSmall)),
            Text(on ? 'aktiv' : 'aus', style: TextStyle(color: on ? Colors.green.shade600 : cs.outline, fontSize: 12)),
            Switch(
              value: on,
              onChanged: m.id == providerFrankfurter ? null : (v) => _setOn(m, v),
            ),
          ]),
          Wrap(spacing: 6, runSpacing: 4, children: [
            if (m.personal) _tag(context, 'persönliche Konfiguration', cs.primary),
            _tag(
                context,
                switch (m.keyMode) {
                  KeyMode.none => 'kein Schlüssel',
                  KeyMode.optional => 'Schlüssel optional',
                  KeyMode.required => 'Schlüssel Pflicht',
                },
                m.keyMode == KeyMode.required ? Colors.orange.shade700 : cs.outline),
            _tag(context, [for (final c in m.caps) capLabels[c]!].join(' · '), cs.outline),
          ]),
          const SizedBox(height: 8),
          if (m.personal)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orange.withAlpha(28),
                border: Border(left: BorderSide(color: Colors.orange.shade700, width: 3)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(m.hint, style: theme.textTheme.bodySmall),
            )
          else if (m.hint.isNotEmpty)
            Text(m.hint, style: theme.textTheme.bodySmall),
          if (m.freeTier.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Kostenloser Zugang: ${m.freeTier}.', style: theme.textTheme.bodySmall),
          ],
          if (ack.isNotEmpty)
            Text('Bedingungen bestätigt am ${deDay(parseDay(ack))}', style: theme.textTheme.bodySmall),
          if (m.keyMode != KeyMode.none) ...[
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: _key[m.id],
                  obscureText: !_show.contains(m.id),
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: m.keyMode == KeyMode.required
                        ? 'Eigener API-Schlüssel (Pflicht)'
                        : 'API-Schlüssel (optional – derzeit nicht nötig)',
                    helperText: 'nur auf diesem Gerät im Schlüsselspeicher, nicht in der Sicherung',
                    suffixIcon: IconButton(
                      icon: Icon(_show.contains(m.id) ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _show.contains(m.id) ? _show.remove(m.id) : _show.add(m.id)),
                    ),
                  ),
                  onSubmitted: (_) => _saveKey(m),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: () => _saveKey(m), child: const Text('Speichern')),
            ]),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            OutlinedButton.icon(
              icon: _testing.contains(m.id)
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_tethering, size: 18),
              label: const Text('Verbindung testen'),
              onPressed: _testing.contains(m.id) || !on ? null : () => _test(m),
            ),
            if (m.keyUrl.isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Schlüssel beantragen'),
                onPressed: () => openUrl(context, m.keyUrl),
              ),
            TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Nutzungsbedingungen'),
              onPressed: () => openUrl(context, m.termsUrl),
            ),
          ]),
          if (status.isNotEmpty) Text(status, style: theme.textTheme.bodySmall),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- Händlerprofile

  Future<void> _import() async {
    final text = await pickTextFile(['json']);
    if (text == null || !mounted) return;
    DealerProfile p;
    try {
      p = parseDealerProfile(text, appStore.newId());
    } catch (e) {
      if (mounted) toast(context, 'Nicht importiert: $e');
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Händlerprofil importieren'),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('„${p.name}“ · ${p.pages.length} Seiten · ${p.products.length} Produkte'),
            const SizedBox(height: 8),
            const Text('Für Abrufe von der Händlerseite gelten die Nutzungsbedingungen des Händlers. Viele Händler '
                'untersagen automatisierte Abrufe. HeimTicker liest die Seite nur auf deinen Knopfdruck und zeigt die '
                'Preise vor dem Speichern zur Prüfung. Die Verantwortung für den Abruf liegt bei dir.'),
            if (p.terms.isNotEmpty)
              TextButton(onPressed: () => openUrl(c, p.terms), child: const Text('Bedingungen des Händlers öffnen')),
            const Text('Das Profil ist nach dem Import ausgeschaltet.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Importieren')),
        ],
      ),
    );
    if (ok != true) return;
    appStore.settings.dealerProfiles.add(p);
    await appStore.commit();
  }

  Future<void> _toggleProfile(DealerProfile p, bool on) async {
    if (on && p.ackAt.isEmpty) {
      if (!await confirmDealerTerms(context, p)) return;
      p.ackAt = isoDay(today());
    }
    p.enabled = on;
    await appStore.commit();
  }

  Future<void> _export(DealerProfile p) async {
    final name = p.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    final path = await saveTextFile('haendlerprofil-${name.isEmpty ? 'profil' : name}.json', exportDealerProfile(p));
    if (path != null && mounted) toast(context, 'Gespeichert: $path');
  }

  Future<void> _addOwnPage() async {
    final name = TextEditingController();
    final url = TextEditingController(text: 'https://');
    var metal = 'GOLD';
    var buy = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Eigene Händlerseite'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name (z. B. Händler – Goldbarren)')),
              TextField(controller: url, decoration: const InputDecoration(labelText: 'Adresse (https://…)')),
              DropdownButtonFormField<String>(
                value: metal,
                decoration: const InputDecoration(labelText: 'Metall'),
                items: [for (final e in metalLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => set(() => metal = v!),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: buy,
                onChanged: (v) => set(() => buy = v ?? false),
                title: const Text('Seite zeigt Ankaufspreise (Händler kauft)'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hinzufügen')),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !url.text.trim().startsWith('http')) return;
    appStore.settings.ownDealerProfile()
      ..enabled = true
      ..pages.add(DealerLink(name.text.trim(), url.text.trim(), buyPage: buy, metal: metal));
    await appStore.commit();
  }

  Widget _dealerSection(BuildContext context) {
    final theme = Theme.of(context);
    final s = appStore.settings;
    const origins = {'IMPORT': 'importiert', 'UEBERNOMMEN': 'aus der bisherigen Version übernommen', 'EIGEN': 'selbst eingetragen'};
    return Column(key: _dealersKey, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Händlerprofile', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(
          'In HeimTicker ist kein Händler vorkonfiguriert. Händlerprofile sind JSON-Dateien, die du selbst importierst '
          '(Format und Beispiel im Quellcode unter examples/haendler/), oder eigene Seiten, die du einträgst. '
          'Importierte Profile sind zuerst aus. Manuell erfasste Händlerpreise bleiben davon unberührt und haben weiter '
          'Vorrang vor dem Bezugskurs.',
          style: theme.textTheme.bodySmall),
      for (final p in s.dealerProfiles)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            SwitchListTile(
              value: p.enabled,
              onChanged: (v) => _toggleProfile(p, v),
              title: Text(p.name),
              subtitle: Text('${origins[p.origin] ?? p.origin} · ${p.pages.length} Seiten · ${p.products.length} Produkte'
                  '${p.ackAt.isEmpty ? '' : ' · Hinweis bestätigt ${deDay(parseDay(p.ackAt))}'}'),
            ),
            for (final l in p.pages)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 24, right: 8),
                title: Text('${l.name}${l.buyPage ? ' · Ankaufspreise' : ''}${l.metal.isEmpty ? '' : ' · ${metalLabels[l.metal] ?? l.metal}'}'),
                subtitle: Text(l.url, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'Seite entfernen',
                  onPressed: () async {
                    p.pages.remove(l);
                    await appStore.commit();
                  },
                ),
              ),
            OverflowBar(alignment: MainAxisAlignment.end, children: [
              if (p.terms.isNotEmpty) TextButton(onPressed: () => openUrl(context, p.terms), child: const Text('Bedingungen')),
              TextButton(onPressed: () => _export(p), child: const Text('Exportieren')),
              TextButton(
                onPressed: () async {
                  if (!await confirm(context, 'Händlerprofil löschen?',
                      '„${p.name}“ wird entfernt. Gespeicherte Händlerpreise bleiben erhalten.')) {
                    return;
                  }
                  s.dealerProfiles.remove(p);
                  await appStore.commit();
                },
                child: const Text('Löschen'),
              ),
            ]),
          ]),
        ),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.tonalIcon(icon: const Icon(Icons.file_open_outlined), label: const Text('Händlerprofil importieren …'), onPressed: _import),
        OutlinedButton.icon(icon: const Icon(Icons.add_link), label: const Text('Eigene Seite eintragen'), onPressed: _addOwnPage),
        OutlinedButton.icon(
          icon: const Icon(Icons.description_outlined),
          label: const Text('Leeres Muster speichern'),
          onPressed: () async {
            final path = await saveTextFile('haendlerprofil-muster.json', dealerProfileTemplate());
            if (path != null && context.mounted) toast(context, 'Gespeichert: $path');
          },
        ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final theme = Theme.of(context);
        final s = appStore.settings;
        return Scaffold(
          appBar: AppBar(title: const Text('Datenquellen'), actions: [
            IconButton(tooltip: 'Nutzungshinweise', icon: const Icon(Icons.gavel_outlined), onPressed: () => showUsageNotes(context)),
          ]),
          body: ListView(padding: pagePadding(context), children: [
            if (appStore.keys.unavailable)
              Card(
                color: Colors.orange.withAlpha(30),
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Kein Schlüsselspeicher erreichbar (unter Linux: KWallet oder GNOME-Schlüsselbund mit '
                      'libsecret). Schlüssel gelten nur bis zum Beenden von HeimTicker.'),
                ),
              ),
            Text('Quelle je Datenart', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            _sourceDropdown('Aktien, ETF: Kurse und Historie', 'quotes', s.srcQuotes,
                [for (final p in providersFor(DataCap.history)) p.id]),
            _sourceDropdown('Wertsuche (Symbol finden)', 'search', s.srcSearch, [for (final p in providersFor(DataCap.search)) p.id]),
            _sourceDropdown('Wechselkurse', 'fx', s.srcFx, [for (final p in providersFor(DataCap.fx)) p.id]),
            _sourceDropdown('Edelmetall-Bezugskurse (Gold, Silber …)', 'metal', s.srcMetal,
                [for (final p in providersFor(DataCap.metal)) p.id, sourceOff]),
            const SizedBox(height: 6),
            Text(
                'Wechseln ändert nur, woher neue Kurse kommen. Positionen, Buchungen und gespeicherte Historie bleiben '
                'erhalten. Fällt eine Quelle aus oder bremst sie (HTTP 429), bleiben die zuletzt geladenen Kurse stehen '
                'und HeimTicker wartet mit wachsender Pause – es wechselt nicht selbst die Quelle. Symbole für andere '
                'Anbieter werden aus der Börsenendung gebildet (SAP.DE → SAP.XETRA) und lassen sich je Position ändern. '
                'Vergleichsindizes (^…) und Edelmetall-Bezugskurse gibt es nur über Yahoo.',
                style: theme.textTheme.bodySmall),
            const Divider(height: 32),
            Text('Anbieter', style: theme.textTheme.titleMedium),
            for (final m in marketProviders) _providerCard(context, m),
            const Divider(height: 32),
            _dealerSection(context),
            const SizedBox(height: 24),
          ]),
        );
      },
    );
  }
}
