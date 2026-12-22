// Ab 0.9.0 (Datenschutz): Sicherungsdatei optional mit Kennwort verschlüsselt.
// Verfahren: Schlüssel aus dem Kennwort mit PBKDF2-HMAC-SHA256 (600 000 Durchläufe, 16 Byte Salz, Empfehlung OWASP),
// Inhalt mit AES-256-GCM (12 Byte Nonce, 128-Bit-Prüfwert). Ohne Kennwort ist die Datei nicht lesbar; ein
// vergessenes Kennwort lässt sich nicht wiederherstellen. Gegenstück zum Entschlüsseln ohne App:
// reference/hometicker_core.py (decrypt_backup).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

const backupCryptFormat = 'heimticker-sicherung-verschluesselt-1';
const backupKdfIterations = 600000;

bool isEncryptedBackup(String text) {
  final t = text.trimLeft();
  if (!t.startsWith('{')) return false;
  try {
    final j = jsonDecode(t);
    return j is Map && j['format'] == backupCryptFormat;
  } catch (_) {
    return false;
  }
}

Uint8List _random(int n) {
  final r = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

Uint8List _key(String password, Uint8List salt, int iterations) {
  final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, iterations, 32));
  return kdf.process(Uint8List.fromList(utf8.encode(password)));
}

Uint8List _gcm(bool encrypt, Uint8List key, Uint8List nonce, Uint8List data, Uint8List aad) {
  final c = GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, aad));
  return c.process(data);
}

/// Verschlüsselt den Sicherungstext; Ergebnis ist wieder JSON (mit Kennzeichen, Salz, Nonce, Daten in Base64).
String encryptBackup(String plain, String password, {int iterations = backupKdfIterations, Uint8List? salt, Uint8List? nonce}) {
  if (password.isEmpty) throw ArgumentError('Kennwort fehlt');
  final s = salt ?? _random(16), n = nonce ?? _random(12);
  final aad = Uint8List.fromList(utf8.encode(backupCryptFormat));
  final data = _gcm(true, _key(password, s, iterations), n, Uint8List.fromList(utf8.encode(plain)), aad);
  return const JsonEncoder.withIndent(' ').convert({
    'format': backupCryptFormat,
    'kdf': 'PBKDF2-HMAC-SHA256',
    'iterations': iterations,
    'salt': base64Encode(s),
    'cipher': 'AES-256-GCM',
    'nonce': base64Encode(n),
    'data': base64Encode(data),
  });
}

/// Entschlüsselt; falsches Kennwort oder veränderte Datei → FormatException.
String decryptBackup(String text, String password) {
  final j = jsonDecode(text) as Map<String, dynamic>;
  if (j['format'] != backupCryptFormat) throw const FormatException('Keine verschlüsselte HeimTicker-Sicherung');
  final it = (j['iterations'] as num?)?.toInt() ?? backupKdfIterations;
  if (it < 100000 || it > 10000000) throw const FormatException('Ungültige Anzahl Durchläufe');
  try {
    final aad = Uint8List.fromList(utf8.encode(backupCryptFormat));
    final out = _gcm(false, _key(password, base64Decode(j['salt'] as String), it), base64Decode(j['nonce'] as String),
        base64Decode(j['data'] as String), aad);
    return utf8.decode(out);
  } on ArgumentError {
    throw const FormatException('Kennwort falsch oder Datei beschädigt');
  } on InvalidCipherTextException {
    throw const FormatException('Kennwort falsch oder Datei beschädigt');
  } on StateError {
    throw const FormatException('Kennwort falsch oder Datei beschädigt');
  }
}
