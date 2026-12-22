import 'dart:convert';
import 'dart:io';
import 'package:tvlight/core/backup_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/store.dart';

void main() {
  test('0.13.0: Stückzahl, Gebühren, ISIN und Notizen bleiben erhalten', () {
    // Synthetischer Export aus der unveränderten 0.13.0+26, keine Benutzerdaten.
    final encrypted = File('test/fixtures/legacy013.json').readAsStringSync();
    final plain = decryptBackup(encrypted, 'synthetic-fixture-only');
    expect(jsonDecode(plain)['appVersion'], '0.13.0');
    final restored = AppStore()..importBackupJson(plain);
    expect(restored.manualPrices.single.price, 76);
    expect(restored.transactions.single.quantity, 1.75);
    expect(restored.transactions.single.fees, 2);
    expect(restored.instruments['etf']!.isin, 'IE00B3RBWM25');
    expect(restored.wikiNotes['id'], 'Test');
    expect(
        () => restored.importBackupJson(jsonEncode({'format': backupFormat})),
        throwsFormatException);
    expect(restored.transactions, hasLength(1));
  });
  test(
      'Ungültiger Import darf den bestehenden Datenbestand nicht teilweise leeren',
      () {
    final store = AppStore();
    store.wikiNotes['id'] = 'nicht löschen';
    final broken = AppStore().toBackup()..['history'] = [false];
    expect(() => store.importBackupJson(jsonEncode(broken)), throwsA(anything));
    expect(store.wikiNotes['id'], 'nicht löschen');
  });
}
