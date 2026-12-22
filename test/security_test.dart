// Sicherheitshelfer (ab 0.7.1) – dieselben Fälle wie reference/test_core.py. Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/csv_io.dart';
import 'package:tvlight/core/security.dart';

void main() {
  test('CSV: Schutz vor Formeln, Rückweg beim Einlesen', () {
    expect(csvSafeCell('=HYPERLINK("http://x")'), "'=HYPERLINK(\"http://x\")");
    expect(csvSafeCell('+1'), "'+1");
    expect(csvSafeCell('@SUM(A1)'), "'@SUM(A1)");
    expect(csvSafeCell('-12,50'), '-12,50');
    expect(csvSafeCell('-cmd'), "'-cmd");
    expect(csvSafeCell('Goldbarren 5 g'), 'Goldbarren 5 g');
    expect(csvUnprotect("'=A1"), '=A1');
    expect(csvUnprotect("'normal"), "'normal");
    final rows = readCsv(writeCsv(['a', 'b'], [['=1+1', '-3,5']]));
    expect(rows, [{'a': '=1+1', 'b': '-3,5'}]);
  });

  test('Entitäten aus fremden Seiten ohne Absturz', () {
    expect(charFromCode('8364'), '€');
    expect(charFromCode('20AC', radix: 16), '€');
    expect(charFromCode('99999999999999999999'), '�');
    expect(charFromCode('1114112'), '�');
    expect(charFromCode('55296'), '�');
    expect(charFromCode('0'), '�');
  });

  test('Symbole, Links, Skript-JSON, Schlüssel in Meldungen', () {
    expect(safeSymbol(' GC=F '), 'GC=F');
    expect(safeSymbol('^GDAXI'), '^GDAXI');
    expect(safeSymbol('XETR:SAP'), 'XETR:SAP');
    expect(safeSymbol('../x?y=1#z'), '..xy=1z');
    expect(safeSymbol('A' * 50), 'A' * 40);
    expect(safeWebUri('https://example.com/a'), isNotNull);
    expect(safeWebUri('http://example.com'), isNotNull);
    for (final bad in ['file:///etc/passwd', 'javascript:alert(1)', 'intent://x#Intent;end', 'smb://h/s', 'nix']) {
      expect(safeWebUri(bad), isNull, reason: bad);
    }
    expect(jsonForScript('{"s":"</script><script>x()</script>"}').contains('</script>'), isFalse);
    expect(redactSecrets('uri=https://finnhub.io/api?symbol=A&token=geheim123'),
        'uri=https://finnhub.io/api?symbol=A&token=***');
    expect(redactSecrets('x?apikey=abc&f=1'), 'x?apikey=***&f=1');
    expect(safeImageExt('PNG'), 'png');
    expect(safeImageExt('../x'), 'jpg');
    expect(safeImageExt(null), 'jpg');
  });
}
