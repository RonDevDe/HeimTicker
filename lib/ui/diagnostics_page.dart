// Diagnose (ab 0.9.0, Z7): Datenquellen mit letztem Abruf, letztem gelieferten Wert, Quelle und Fehler.
// Macht Ausfälle wie den stehenden Goldpreis (Terminkontrakt-Wechsel) sofort sichtbar.

import 'package:flutter/material.dart';

import '../core/market_data.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'common.dart';
import 'data_sources_page.dart' show dataSourceSummary;

class DiagnosticsPage extends StatelessWidget {
  const DiagnosticsPage({super.key});

  String _time(DateTime t) {
    final l = t.toLocal();
    return '${deDay(l)} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnose: Datenquellen'),
        actions: [
          ListenableBuilder(
            listenable: appStore,
            builder: (context, _) => IconButton(
              tooltip: 'Kurse jetzt abrufen',
              icon: appStore.busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              onPressed: appStore.busy ? null : () => appStore.refreshPrices(),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: appStore,
        builder: (context, _) {
          final theme = Theme.of(context);
          final list = appStore.sources.values.toList()
            ..sort((a, b) => a.ok == b.ok ? a.label.compareTo(b.label) : (a.ok ? 1 : -1));
          final now = DateTime.now().toUtc();
          final bad = list.where((s) => !s.ok).length;
          return ListView(padding: pagePadding(context), children: [
            Text(
                appStore.pricesUpdatedAt == null
                    ? 'In dieser Sitzung wurden noch keine Kurse abgerufen – oben rechts „Kurse jetzt abrufen“.'
                    : 'Letzter Kursabruf: ${_time(appStore.pricesUpdatedAt!)} · ${list.length} Quellen'
                        '${bad == 0 ? ', alle in Ordnung' : ', $bad mit Problem'}',
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('Online-Preise Edelmetall: zuerst Terminkurs (z. B. GC=F), bei Ausfall oder Stillstand über 4 Tage der '
                'Spotkurs (z. B. XAUUSD=X). Automatische Aktualisierung alle 30 Minuten, solange die App läuft.',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 6),
            // ab 0.11.0: Zustand der Anbieter (Pause nach HTTP 429, Tageskontingent)
            for (final m in marketProviders)
              if (m.id == providerFrankfurter || appStore.settings.isOn(m.id))
                Text('${m.name}: ${appStore.gate.statusText(m).isEmpty ? 'bereit' : appStore.gate.statusText(m)}',
                    style: theme.textTheme.bodySmall),
            Text(dataSourceSummary(), style: theme.textTheme.bodySmall),
            const Divider(height: 24),
            for (final s in list)
              ListTile(
                dense: true,
                leading: Icon(s.ok ? Icons.check_circle_outline : Icons.error_outline,
                    color: s.ok ? changeColor(context, true) : theme.colorScheme.error),
                title: Text(s.label),
                subtitle: Text([
                  s.source,
                  'Abruf ${_time(s.checkedAt)}',
                  if (s.lastData != null)
                    'letzter Wert ${deDay(s.lastData!)}${now.difference(s.lastData!).inDays > 4 ? ' (älter als 4 Tage)' : ''}',
                  if (s.error != null) 'Fehler: ${s.error}',
                ].join(' · ')),
              ),
            if (list.isEmpty) const Text('Noch keine Abrufe protokolliert.'),
            const Divider(height: 24),
            Text('Was die Datenquellen sehen', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(privacyNotice, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Text('Abgefragte Symbole: ${_symbols().join(', ')}', style: theme.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }

  List<String> _symbols() {
    final out = <String>{};
    for (final i in appStore.instruments.values) {
      if (i.valuation == 'KURS' && i.symbol.isNotEmpty) out.add(i.symbol);
    }
    for (final m in appStore.spotSource.values) {
      out.add(m);
    }
    if (appStore.settings.benchmark.isNotEmpty) out.add(appStore.settings.benchmark);
    return out.toList()..sort();
  }
}

/// Datenschutz-Hinweis (ab 0.9.0): was beim Abruf das Gerät verlässt.
const privacyNotice =
    'Beim Kursabruf erfahren Yahoo Finance und die EZB (über frankfurter.dev) die Symbole aller Positionen, '
    'Favoriten und Listen sowie deine IP-Adresse – ohne Unterschied zwischen Bestand und Beobachtung. '
    'Mengen, Kaufpreise und Werte verlassen das Gerät nie. Nachrichtenquellen (z. B. Google News) sehen die '
    'Suchbegriffe; mit eigenem Finnhub- oder Alpha-Vantage-Schlüssel ist die Symbolliste deinem Konto zuordenbar. '
    'Händlerseiten werden nur auf deinen Abruf geladen. Die Firmenbewertung (ab 0.10.0) fragt nur auf Knopfdruck '
    'SEC, GLEIF, filings.xbrl.org und Wikipedia nach Firmenname, Kürzel, ISIN bzw. LEI. '
    'Es gibt keine Telemetrie und keinen eigenen Server.';
