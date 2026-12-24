import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'core/startup_log.dart';
import 'core/store.dart';
import 'ui/app.dart';

bool get isDesktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

// Ab 0.3.1: Die Oberfläche startet sofort (Ladeanzeige), die Daten werden danach geladen.
// Jeder Fehler beim Start erscheint als Meldung und im startup.log statt eines schwarzen Bildschirms.
Future<void> main(List<String> args) async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await loadAppVersion();
    startupLog.step('main: Start (${Platform.operatingSystem}, Argumente $args)');
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      startupLog.error(details.exception, details.stack);
    };
    ErrorWidget.builder = (details) => Material(
          color: const Color(0xFFFFF3F0),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              child: Text('Anzeigefehler:\n${details.exception}',
                  style: const TextStyle(color: Color(0xFFB00020), fontSize: 13)),
            ),
          ),
        );

    final mini = args.contains('--mini');
    String? dash;
    for (final a in args) {
      if (a.startsWith('--dashboard=')) dash = a.substring('--dashboard='.length);
    }
    if (isDesktop) {
      try {
        await windowManager.ensureInitialized();
        final options = mini
            ? const WindowOptions(
                size: Size(380, 600),
                minimumSize: Size(280, 280),
                alwaysOnTop: true,
                title: 'HeimTicker – Mini',
              )
            : const WindowOptions(
                size: Size(1200, 820),
                minimumSize: Size(420, 520),
                title: 'HeimTicker',
              );
        unawaited(windowManager.waitUntilReadyToShow(options, () async {
          await windowManager.show();
          await windowManager.focus();
        }));
        startupLog.step('Fenster vorbereitet');
      } catch (e, st) {
        startupLog.error('Fensterverwaltung: $e', st);
      }
    }
    runApp(StartupGate(mini: mini, dashboard: dash));
  }, (e, st) => startupLog.error(e, st));
}

/// Zeigt zuerst eine Ladeanzeige, lädt dann die Daten; bei Fehlern eine Meldung mit "Trotzdem starten".
class StartupGate extends StatefulWidget {
  final bool mini;
  final String? dashboard;
  const StartupGate({super.key, this.mini = false, this.dashboard});
  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => startupLog.step('erstes Bild gezeichnet'));
    _start();
  }

  Future<void> _start() async {
    try {
      startupLog.attach(await appStore.dataDir());
      startupLog.step('Daten laden …');
      await appStore.load().timeout(const Duration(seconds: 30));
      startupLog.step('Daten geladen: ${appStore.instruments.length} Positionen, '
          '${appStore.transactions.length} Buchungen, ${appStore.news.length} Nachrichten');
    } catch (e, st) {
      startupLog.error('Laden: $e', st);
      _error = '$e';
    }
    if (!mounted) return;
    setState(() => _ready = _error == null);
    if (_error != null) return;
    _afterStart();
  }

  Future<void> _afterStart() async {
    try {
      await appStore.publishSnapshots();
      final updated = appStore.pricesUpdatedAt;
      if (updated == null || DateTime.now().difference(updated) > const Duration(hours: 6)) {
        unawaited(appStore.refreshPrices());
      }
      startupLog.step('Start abgeschlossen');
    } catch (e, st) {
      startupLog.error('Nach dem Start: $e', st);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return TvlApp(mini: widget.mini, dashboard: widget.dashboard);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2E6DB4), useMaterial3: true),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _error == null
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset('assets/branding/hometicker_icon.png', width: 96, height: 96),
                    const SizedBox(height: 20),
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    const Text('HeimTicker startet …'),
                  ])
                : SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.error_outline, size: 48, color: Colors.red),
                      const SizedBox(height: 12),
                      const Text('Beim Start ist ein Fehler aufgetreten:', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      SelectableText(_error!),
                      const SizedBox(height: 8),
                      if (startupLog.path != null) SelectableText('Protokoll: ${startupLog.path}'),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          setState(() {
                            _error = null;
                            _ready = true;
                          });
                          _afterStart();
                        },
                        child: const Text('Trotzdem starten'),
                      ),
                    ]),
                  ),
          ),
        ),
      ),
    );
  }
}
