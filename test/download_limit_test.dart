// S9 (ab 0.9.0): Antworten werden schon beim Laden auf maxDownloadBytes begrenzt.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvlight/core/providers.dart';

void main() {
  final uri = Uri.https('example.org', '/x');

  test('Kleine Antwort kommt vollständig an', () async {
    final c = MockClient((_) async => http.Response('{"ok":true}', 200));
    final r = await limitedGet(c, uri, const {}, const Duration(seconds: 5));
    expect(r.statusCode, 200);
    expect(r.body, '{"ok":true}');
  });

  test('Zu große Antwort wird abgebrochen (laufende Zählung)', () async {
    // Antwort ohne Content-Length in Blöcken zu 64 KB
    final c = MockClient.streaming((req, _) async {
      final ctrl = StreamController<List<int>>();
      () async {
        for (var i = 0; i < 40 && !ctrl.isClosed; i++) {
          ctrl.add(Uint8List(64 * 1024));
          await Future<void>.delayed(Duration.zero);
        }
        await ctrl.close();
      }();
      return http.StreamedResponse(ctrl.stream, 200);
    });
    expect(() => limitedGet(c, uri, const {}, const Duration(seconds: 5), max: 1024 * 1024), throwsException);
  });

  test('Zu große Antwort laut Content-Length wird gar nicht erst gelesen', () async {
    final c = MockClient.streaming(
        (req, _) async => http.StreamedResponse(Stream.value(Uint8List(10)), 200, contentLength: 50 * 1024 * 1024));
    expect(() => limitedGet(c, uri, const {}, const Duration(seconds: 5)), throwsException);
  });
}
