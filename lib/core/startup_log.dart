// Startprotokoll (ab 0.3.1): hält fest, wie weit der Start kommt, und sammelt Fehler.
// Datei: <Datenordner>/startup.log (wird bei über 200 KB gekürzt). Hilft bei "Bildschirm bleibt schwarz".

import 'dart:io';

import 'package:flutter/foundation.dart';

class StartupLog {
  final List<String> _buffer = [];
  File? _file;
  final List<String> errors = [];

  void step(String msg) => _write('  $msg');

  void error(Object e, [StackTrace? st]) {
    final text = '$e${st == null ? '' : '\n${st.toString().split('\n').take(12).join('\n')}'}';
    errors.add(text);
    _write('FEHLER $text');
  }

  void _write(String msg) {
    final line = '${DateTime.now().toIso8601String()} $msg';
    debugPrint('HeimTicker: $line');
    if (_file == null) {
      _buffer.add(line);
      return;
    }
    try {
      _file!.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  /// Ab hier wird in die Datei geschrieben (vorher gepuffert).
  void attach(Directory dir) {
    try {
      final f = File('${dir.path}${Platform.pathSeparator}startup.log');
      if (f.existsSync() && f.lengthSync() > 200 * 1024) f.writeAsStringSync('');
      f.writeAsStringSync('\n--- Start ${DateTime.now().toIso8601String()} ---\n${_buffer.map((l) => '$l\n').join()}',
          mode: FileMode.append, flush: true);
      _buffer.clear();
      _file = f;
    } catch (_) {}
  }

  String? get path => _file?.path;
}

final startupLog = StartupLog();
