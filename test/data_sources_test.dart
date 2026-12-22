// Händlerprofile, Schlüsselspeicher und Übernahme der Einstellungen (ab 0.11.0).
// Ausführen mit: flutter test

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/dealer_profiles.dart';
import 'package:tvlight/core/key_store.dart';
import 'package:tvlight/core/models.dart';

void main() {
  group('Händlerprofile', () {
    test('fiktives Beispiel aus examples/haendler lässt sich importieren, ist danach aus', () {
      final p = parseDealerProfile(File('examples/haendler/beispiel-fiktiv.json').readAsStringSync(), 'p1');
      expect(p.enabled, isFalse);
      expect(p.ackAt, isEmpty);
      expect(p.origin, 'IMPORT');
      expect(p.pages.length, 3);
      expect(p.pages[1].buyPage, isTrue);
      expect(p.products.first.fineGrams, 1);
    });

    test('Export und erneuter Import ergeben dasselbe Profil', () {
      final p = parseDealerProfile(File('examples/haendler/beispiel-fiktiv.json').readAsStringSync(), 'p1');
      final q = parseDealerProfile(exportDealerProfile(p), 'p2');
      expect(q.name, p.name);
      expect([for (final l in q.pages) l.url], [for (final l in p.pages) l.url]);
      expect(q.products.length, p.products.length);
      expect(exportDealerProfile(p), isNot(contains('enabled')));
    });

    test('ungültige Profile werden abgewiesen', () {
      Map<String, dynamic> base() => {
            'format': dealerProfileFormat,
            'name': 'Test',
            'pages': [
              {'name': 'A', 'url': 'https://example.com/a', 'metal': 'GOLD'}
            ],
          };
      expect(() => parseDealerProfile('kein json', 'x'), throwsA(isA<DealerProfileError>()));
      expect(() => parseDealerProfile(jsonEncode({...base(), 'format': 'anders'}), 'x'), throwsA(isA<DealerProfileError>()));
      expect(() => parseDealerProfile(jsonEncode({...base(), 'name': ''}), 'x'), throwsA(isA<DealerProfileError>()));
      expect(
          () => parseDealerProfile(
              jsonEncode({
                ...base(),
                'pages': [
                  {'name': 'A', 'url': 'http://example.com/a'}
                ]
              }),
              'x'),
          throwsA(isA<DealerProfileError>()));
      expect(
          () => parseDealerProfile(
              jsonEncode({
                ...base(),
                'products': [
                  {'metal': 'GOLD', 'label': 'x', 'fineGrams': -1}
                ]
              }),
              'x'),
          throwsA(isA<DealerProfileError>()));
      expect(() => parseDealerProfile('x' * (maxDealerProfileBytes + 1), 'x'), throwsA(isA<DealerProfileError>()));
      expect(parseDealerProfile(jsonEncode(base()), 'x').pages.single.metal, 'GOLD');
    });

    test('leeres Muster ist gültiges JSON im richtigen Format', () {
      final j = jsonDecode(dealerProfileTemplate()) as Map<String, dynamic>;
      expect(j['format'], dealerProfileFormat);
    });
  });

  group('Einstellungen aus 0.10.x', () {
    test('bisherige Händlerseiten werden als eingeschaltetes Profil übernommen, Yahoo bleibt an', () {
      final s = Settings.fromJson({
        'dealerLinks': [
          {'name': 'Händler A – Gold', 'url': 'https://example.com/gold'},
          {'name': 'Händler A – Ankauf', 'url': 'https://example.com/ankauf', 'buyPage': true},
        ],
      });
      expect(s.dealerProfiles.single.origin, 'UEBERNOMMEN');
      expect(s.dealerProfiles.single.enabled, isTrue);
      expect(s.dealerLinks.length, 2);
      expect(s.dealerLinks[1].buyPage, isTrue);
      expect(s.isOn('YAHOO'), isTrue);
      expect(s.srcQuotes, 'YAHOO');
      expect(s.noticeAck, isEmpty); // Hinweis einmal zeigen
      // nach dem Speichern bleibt es dabei
      final t = Settings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(t.dealerLinks.length, 2);
      expect(t.isOn('YAHOO'), isTrue);
      expect(jsonEncode(s.toJson()), isNot(contains('"dealerLinks"')));
    });

    test('neue Installation: keine Händler, Yahoo erst nach Bestätigung', () {
      final s = Settings();
      expect(s.dealerProfiles, isEmpty);
      expect(s.dealerLinks, isEmpty);
      expect(s.isOn('YAHOO'), isFalse);
      expect(s.isOn('FRANKFURTER'), isTrue);
      final t = Settings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(t.isOn('YAHOO'), isFalse);
    });

    test('eigene Händlerseite landet im Profil „Eigene Händlerseiten“', () {
      final s = Settings();
      s.ownDealerProfile().pages.add(DealerLink('Eigen', 'https://example.com/x'));
      expect(s.dealerLinks.single.name, 'Eigen');
      expect(identical(s.ownDealerProfile(), s.ownDealerProfile()), isTrue);
      expect(s.profileOfLink(s.dealerLinks.single)!.origin, 'EIGEN');
    });

    test('Symbol je Anbieter bleibt beim Speichern erhalten', () {
      final i = Instrument(id: 'sap', name: 'SAP', kind: 'AKTIE', symbol: 'SAP.DE', providerSymbols: {'EODHD': 'SAP.F'});
      final j = Instrument.fromJson(jsonDecode(jsonEncode(i.toJson())) as Map<String, dynamic>);
      expect(j.providerSymbols['EODHD'], 'SAP.F');
    });
  });

  group('Schlüsselspeicher', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('ht-keys'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('secrets.json wird übernommen und gelöscht', () async {
      final f = File('${dir.path}/secrets.json')..writeAsStringSync('{"alphavantage":"AV-SCHLUESSEL-1","finnhub":""}');
      final b = MemoryBackend();
      final k = KeyStore(b);
      await k.init(['alphavantage', 'eodhd']);
      expect(await k.migrateFile(f), 1);
      expect(f.existsSync(), isFalse);
      expect(b.data.values, contains('AV-SCHLUESSEL-1'));
      expect(k.get('alphavantage'), 'AV-SCHLUESSEL-1');
    });

    test('ohne Schlüsselspeicher: Datei bleibt, Schlüssel nur für die Sitzung', () async {
      final f = File('${dir.path}/secrets.json')..writeAsStringSync('{"alphavantage":"AV-SCHLUESSEL-2"}');
      final b = MemoryBackend()..fail = true;
      final k = KeyStore(b);
      await k.init(['alphavantage']);
      expect(k.unavailable, isTrue);
      await k.migrateFile(f);
      expect(f.existsSync(), isTrue);
      expect(k.get('alphavantage'), 'AV-SCHLUESSEL-2');
      expect(await k.set('eodhd', 'EOD-SCHLUESSEL'), isFalse);
      expect(k.get('eodhd'), 'EOD-SCHLUESSEL');
    });

    test('Speichern und Löschen', () async {
      final b = MemoryBackend();
      final k = KeyStore(b);
      expect(await k.set('eodhd', '  EOD-123456 '), isTrue);
      expect(b.data['heimticker.apikey.eodhd'], 'EOD-123456');
      expect(await k.set('eodhd', ''), isTrue);
      expect(b.data, isEmpty);
      expect(k.get('eodhd'), isEmpty);
    });
  });
}
