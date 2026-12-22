// Ab 0.9.0: verschlüsselte Sicherung; Testvektor identisch mit reference/test_core.py.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/backup_crypto.dart';

void main() {
  const plain = '{"format":"heimticker-sicherung","x":"Gold 10 g – 1.234,56 €"}';
  final salt = Uint8List.fromList(List.generate(16, (i) => i));
  final nonce = Uint8List.fromList(List.generate(12, (i) => 100 + i));
  const vector = 'H3zCBBdU19Zkpb3/+FHSFxwk7w4YvabDIiICv+WcXNxgYy91UgD9hyi3eggXnEIiH/P4PKpJdf9/'
      'uER7cDrGolvTEtfZ0Q05QkuyRMUr6sLhXw==';

  test('Gleiches Ergebnis wie die Python-Referenz', () {
    final e = encryptBackup(plain, 'Kennwort-123', iterations: 100000, salt: salt, nonce: nonce);
    expect((jsonDecode(e) as Map)['data'], vector);
    expect(isEncryptedBackup(e), isTrue);
    expect(isEncryptedBackup(plain), isFalse);
    expect(decryptBackup(e, 'Kennwort-123'), plain);
  });

  test('Falsches Kennwort oder veränderte Datei wird erkannt', () {
    final e = encryptBackup(plain, 'Kennwort-123', iterations: 100000, salt: salt, nonce: nonce);
    expect(() => decryptBackup(e, 'falsch'), throwsFormatException);
    final j = jsonDecode(e) as Map<String, dynamic>;
    final d = base64Decode(j['data'] as String)..[3] ^= 1;
    j['data'] = base64Encode(d);
    expect(() => decryptBackup(jsonEncode(j), 'Kennwort-123'), throwsFormatException);
    expect(() => encryptBackup(plain, ''), throwsArgumentError);
  });
}
