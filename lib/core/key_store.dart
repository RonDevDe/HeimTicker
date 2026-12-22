// API-Schlüssel nur im Schlüsselspeicher des Geräts (ab 0.11.0, B123/B126).
//
// Android: Android-Keystore (flutter_secure_storage), Linux: Secret Service über libsecret (KWallet oder
// GNOME-Schlüsselbund), Windows: Anmeldeinformationsverwaltung/DPAPI. Ist kein Schlüsselspeicher erreichbar
// (z. B. Linux ohne laufenden Schlüsselbund), gilt ein Schlüssel nur für die laufende Sitzung.
// Schlüssel gehen nie in die Sicherung, in Protokolle oder Fehlermeldungen.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'security.dart';

abstract class SecretBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureBackend implements SecretBackend {
  final FlutterSecureStorage _s = const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// Nur für Tests.
class MemoryBackend implements SecretBackend {
  final Map<String, String> data = {};
  bool fail = false;
  @override
  Future<String?> read(String key) async {
    if (fail) throw Exception('kein Schlüsselbund');
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (fail) throw Exception('kein Schlüsselbund');
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (fail) throw Exception('kein Schlüsselbund');
    data.remove(key);
  }
}

class KeyStore {
  final SecretBackend backend;
  final Map<String, String> values = {};
  bool unavailable = false; // kein Schlüsselspeicher – Schlüssel nur für diese Sitzung
  KeyStore(this.backend);

  static String _k(String name) => 'heimticker.apikey.$name';

  /// Bekannte Schlüssel lesen.
  Future<void> init(Iterable<String> names) async {
    for (final n in names) {
      try {
        final v = await backend.read(_k(n));
        if (v != null && v.isNotEmpty) {
          values[n] = v;
          registerSecret(v);
        }
      } catch (_) {
        unavailable = true;
        return;
      }
    }
  }

  String get(String name) => values[name] ?? '';

  /// Speichern (leer = löschen). Liefert true, wenn der Schlüssel dauerhaft im Schlüsselspeicher liegt.
  Future<bool> set(String name, String value) async {
    final v = value.trim();
    if (v.isEmpty) {
      values.remove(name);
    } else {
      values[name] = v;
      registerSecret(v);
    }
    if (unavailable) return false;
    try {
      if (v.isEmpty) {
        await backend.delete(_k(name));
      } else {
        await backend.write(_k(name), v);
      }
      return true;
    } catch (_) {
      unavailable = true;
      return false;
    }
  }

  /// Bisherige Klartext-Datei secrets.json übernehmen (U167). Die Datei wird nur gelöscht, wenn alle Schlüssel
  /// im Schlüsselspeicher liegen; sonst bleibt sie und die Schlüssel gelten wie bisher.
  Future<int> migrateFile(File f) async {
    if (!f.existsSync()) return 0;
    Map<String, dynamic> j;
    try {
      j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return 0;
    }
    var ok = true;
    var n = 0;
    for (final e in j.entries) {
      final v = '${e.value}'.trim();
      if (v.isEmpty) continue;
      if (get(e.key).isEmpty) {
        if (!await set(e.key, v)) ok = false;
      } else {
        registerSecret(v);
      }
      n++;
    }
    if (ok && !unavailable) {
      try {
        f.deleteSync();
      } catch (_) {}
    } else {
      // ohne Schlüsselspeicher: Werte wenigstens für diese Sitzung
      for (final e in j.entries) {
        final v = '${e.value}'.trim();
        if (v.isNotEmpty) values.putIfAbsent(e.key, () => v);
      }
    }
    return n;
  }
}
