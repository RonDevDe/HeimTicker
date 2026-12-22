import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/store.dart';
import 'analysis_page.dart';
import 'dashboard_page.dart';
import 'data_sources_page.dart' show maybeShowUsageNotice;
import 'history_page.dart';
import 'lists_page.dart';
import 'reports_page.dart';
import 'holdings_page.dart';
import 'mini_view.dart';
import 'news_page.dart';
import 'settings_page.dart';
import 'wiki_page.dart';
import 'themes.dart';
import 'zoom.dart';

class TvlApp extends StatelessWidget {
  final bool mini;
  final String? dashboard;
  const TvlApp({super.key, this.mini = false, this.dashboard});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final (light, dark, mode) = themesFor(appStore.settings);
        return MaterialApp(
      title: 'HeimTicker',
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: mode,
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => ListenableBuilder(
        listenable: appStore,
        builder: (context, _) => AppZoom(zoom: appStore.settings.uiZoom, child: child ?? const SizedBox()),
      ),
      home: mini ? MiniView(dashboardName: dashboard) : const HomeShell(),
    );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  Timer? _auto;

  // ab 0.8.1: Kurse (auch Metallpreise) alle 30 Minuten selbst aktualisieren, solange die App offen ist.
  // Vorher nur beim Start und von Hand – Gold blieb dann auf dem Stand des Programmstarts.
  @override
  void initState() {
    super.initState();
    _auto = Timer.periodic(const Duration(minutes: 30), (_) {
      if (!appStore.busy) appStore.refreshPrices();
    });
    // ab 0.11.0 (B120): Nutzungshinweis beim ersten Start bzw. einmal nach dem Update
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowUsageNotice(context);
    });
  }

  @override
  void dispose() {
    _auto?.cancel();
    super.dispose();
  }

  static const _titles = [
    'Übersicht', 'Bestand', 'Listen', 'Entwicklung', 'Nachrichten', 'Analysen', 'Berichte', 'Einstellungen'
  ];
  static const _analysisTab = 5, _settingsTab = 7;
  // Hinweis: Reiter „Analysen“ enthält ab 0.4.0 „Einzelwert“, „Vergleich“ und „Portfolio“.
  static const _icons = [
    Icons.dashboard_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.format_list_bulleted,
    Icons.show_chart,
    Icons.newspaper,
    Icons.insights,
    Icons.summarize_outlined,
    Icons.settings_outlined,
  ];
  static const _newsTab = 4;

  /// Symbol mit Zahl ungelesener Nachrichten.
  Widget _icon(int i) {
    final icon = Icon(_icons[i]);
    if (i != _newsTab) return icon;
    return ListenableBuilder(
      listenable: appStore,
      builder: (context, _) {
        final n = appStore.unreadNews;
        return n == 0 ? icon : Badge(label: Text(n > 99 ? '99+' : '$n'), child: icon);
      },
    );
  }

  Future<void> _refresh() async {
    await appStore.refreshPrices(force: true);
    appStore.refreshNews(force: true);
    if (!mounted) return;
    final err = appStore.lastError;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err == null ? 'Kurse aktualisiert' : 'Teilweise fehlgeschlagen:\n$err'),
      duration: Duration(seconds: err == null ? 2 : 8),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      ListenableBuilder(
          listenable: appStore, builder: (_, __) => const DashboardBackground(child: DashboardPage())),
      const HoldingsPage(),
      _index == 2 ? const ListsPage() : const SizedBox.shrink(),
      const HistoryPage(),
      const NewsPage(),
      // Analysen und Berichte rechnen viel – nur aufbauen, solange der Reiter sichtbar ist.
      _index == _analysisTab ? const AnalysisPage() : const SizedBox.shrink(),
      _index == 6 ? const ReportsPage() : const SizedBox.shrink(),
      const SettingsPage(),
    ];
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 840;
      // Schmal: Einstellungen oben rechts statt in der unteren Leiste (8 Reiter wären zu eng).
      final navCount = wide ? _titles.length : _settingsTab;
      final appBar = AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          Image.asset('assets/branding/hometicker_icon.png', width: 28, height: 28),
          const SizedBox(width: 10),
          Text(_titles[_index]),
        ]),
        actions: [
          ListenableBuilder(
            listenable: appStore,
            builder: (context, _) => appStore.busy
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(
                    tooltip: 'Kurse aktualisieren',
                    icon: const Icon(Icons.refresh),
                    onPressed: _refresh,
                  ),
          ),
          IconButton(
            tooltip: 'Wissen – Erklärungen zu Analysen und Kennzahlen',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => openWiki(context),
          ),
          if (!wide)
            IconButton(
              tooltip: 'Einstellungen',
              isSelected: _index == _settingsTab,
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => setState(() => _index = _settingsTab),
            ),
        ],
      );
      final body = IndexedStack(index: _index, children: pages);
      if (wide) {
        return Scaffold(
          appBar: appBar,
          body: Row(children: [
            NavigationRail(
              selectedIndex: _index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [
                for (var i = 0; i < _titles.length; i++)
                  NavigationRailDestination(icon: _icon(i), label: Text(_titles[i])),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ]),
        );
      }
      return Scaffold(
        appBar: appBar,
        body: body,
        bottomNavigationBar: NavigationBar(
          labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
          // Einstellungen geöffnet: keine untere Auswahl markieren
          selectedIndex: _index < navCount ? _index : 0,
          indicatorColor: _index < navCount ? null : Colors.transparent,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            for (var i = 0; i < navCount; i++)
              NavigationDestination(icon: _icon(i), label: _titles[i]),
          ],
        ),
      );
    });
  }
}
