// Austauschbare Datenquellen (ab 0.11.0): Symbolzuordnung, Antworten der Anbieter, Abrufbremse.
// Ausführen mit: flutter test

import 'package:flutter_test/flutter_test.dart';
import 'package:tvlight/core/market_data.dart';
import 'package:tvlight/core/security.dart';

void main() {
  test('Register: Yahoo mit optionalem Schlüssel, andere mit Pflichtschlüssel, EZB ohne', () {
    expect(providerById(providerYahoo)!.keyMode, KeyMode.optional);
    expect(providerById(providerYahoo)!.personal, isTrue);
    expect(providerById(providerYahoo)!.hint, contains('Schlüssel ergänzt werden'));
    for (final id in [providerEodhd, providerAlpha, providerTwelve]) {
      expect(providerById(id)!.keyMode, KeyMode.required, reason: id);
    }
    expect(providerById(providerFrankfurter)!.keyMode, KeyMode.none);
    expect([for (final p in providersFor(DataCap.fx)) p.id], [providerFrankfurter]);
    expect(keyNameOf(providerAlpha), 'alphavantage');
    expect(keyNameOf(providerEodhd), 'eodhd');
  });

  test('Symbolzuordnung aus dem Yahoo-Symbol', () {
    expect(providerSymbolFor(providerEodhd, 'SAP.DE'), 'SAP.XETRA');
    expect(providerSymbolFor(providerEodhd, 'NVDA'), 'NVDA.US');
    expect(providerSymbolFor(providerEodhd, 'VOD.L'), 'VOD.LSE');
    expect(providerSymbolFor(providerEodhd, 'EURUSD=X'), 'EURUSD.FOREX');
    expect(providerSymbolFor(providerEodhd, 'BTC-EUR'), 'BTC-EUR.CC');
    expect(providerSymbolFor(providerAlpha, 'SAP.DE'), 'SAP.DEX');
    expect(providerSymbolFor(providerAlpha, 'NVDA'), 'NVDA');
    expect(providerSymbolFor(providerAlpha, 'AIR.PA'), isNull);
    expect(providerSymbolFor(providerTwelve, 'SAP.DE'), 'SAP:XETR');
    expect(providerSymbolFor(providerTwelve, 'NVDA'), 'NVDA');
    // Indizes und Terminkontrakte nur bei Yahoo
    expect(providerSymbolFor(providerEodhd, '^GDAXI'), isNull);
    expect(providerSymbolFor(providerEodhd, 'GC=F'), isNull);
    expect(providerSymbolFor(providerYahoo, 'GC=F'), 'GC=F');
    // eigene Angabe je Wert hat Vorrang
    expect(providerSymbolFor(providerEodhd, 'SAP.DE', overrides: {providerEodhd: 'SAP.F'}), 'SAP.F');
  });

  test('Rückweg und Währung', () {
    expect(yahooSymbolFrom(providerEodhd, 'SAP', 'XETRA'), 'SAP.DE');
    expect(yahooSymbolFrom(providerEodhd, 'NVDA', 'US'), 'NVDA');
    expect(yahooSymbolFrom(providerAlpha, 'SAP.DEX', ''), 'SAP.DE');
    expect(yahooSymbolFrom(providerTwelve, 'SAP', 'XETR'), 'SAP.DE');
    expect(currencyForProviderSymbol(providerEodhd, 'SAP.XETRA', 'USD'), 'EUR');
    expect(currencyForProviderSymbol(providerEodhd, 'VOD.LSE', 'USD'), 'GBX');
    expect(currencyForProviderSymbol(providerTwelve, 'NVDA', 'EUR'), 'USD');
    final p = normalizePence('GBX', []);
    expect(p.currency, 'GBP');
  });

  test('EODHD: Tageskerzen und Suche', () {
    final c = parseEodhdEod('[{"date":"2026-12-10","open":1,"high":2,"low":0.5,"close":1.5},'
        '{"date":"2026-12-09","open":1,"high":1,"low":1,"close":1}]');
    expect(c.length, 2);
    expect(c.first.date, DateTime.utc(2026, 12, 9));
    expect(c.last.close, 1.5);
    final h = parseEodhdSearch('[{"Code":"SAP","Exchange":"XETRA","Name":"SAP SE","Type":"Common Stock","Currency":"EUR"}]');
    expect(h.single.symbol, 'SAP.DE');
    expect(h.single.providerSymbol, 'SAP.XETRA');
    expect(h.single.provider, providerEodhd);
    expect(() => parseEodhdEod('{"error":"x"}'), throwsA(isA<SourceProblem>()));
  });

  test('Alpha Vantage: Kursreihe, Grenze und Premium als Text', () {
    final c = parseAlphaDaily('{"Time Series (Daily)":{"2026-12-10":{"1. open":"10","2. high":"11","3. low":"9","4. close":"10.5"}}}');
    expect(c.single.close, 10.5);
    expect(() => parseAlphaDaily('{"Note":"Thank you … our standard API rate limit is 25 requests per day."}'),
        throwsA(isA<RateLimitHint>()));
    expect(() => parseAlphaDaily('{"Information":"This is a premium endpoint."}'), throwsA(isA<PremiumOnly>()));
    expect(() => parseAlphaDaily('{"Error Message":"Invalid API call."}'), throwsA(isA<SourceProblem>()));
  });

  test('Twelve Data: Reihe mit Währung, Fehlercodes', () {
    final (cur, c) = parseTwelveSeries('{"meta":{"currency":"USD"},"values":['
        '{"datetime":"2026-12-10","open":"1","high":"2","low":"1","close":"2"},'
        '{"datetime":"2026-12-09","open":"1","high":"1","low":"1","close":"1"}],"status":"ok"}');
    expect(cur, 'USD');
    expect(c.first.date, DateTime.utc(2026, 12, 9));
    expect(() => parseTwelveSeries('{"status":"error","code":429,"message":"limit"}'), throwsA(isA<RateLimitHint>()));
    expect(() => parseTwelveSeries('{"status":"error","code":401,"message":"key"}'), throwsA(isA<SourceProblem>()));
  });

  test('Abrufbremse: Tageslimit, Pause nach 429 wächst, Retry-After', () async {
    var t = DateTime.utc(2026, 12, 13, 10);
    final waits = <Duration>[];
    final gate = RateGate(now: () => t, sleep: (d) async => waits.add(d));
    final av = providerById(providerAlpha)!;
    await gate.before(av);
    await gate.before(av); // Mindestabstand
    expect(waits, isNotEmpty);
    gate.after(av, limited: true);
    expect(() => gate.before(av), throwsA(isA<RateLimited>()));
    expect(gate.stateOf(providerAlpha).blockedUntil, t.add(const Duration(minutes: 4)));
    t = t.add(const Duration(minutes: 5));
    await gate.before(av);
    gate.after(av, limited: true);
    expect(gate.stateOf(providerAlpha).blockedUntil, t.add(const Duration(minutes: 8)));
    t = t.add(const Duration(minutes: 9));
    await gate.before(av);
    gate.after(av, limited: true, retryAfter: '3600');
    expect(gate.stateOf(providerAlpha).blockedUntil, t.add(const Duration(hours: 1)));
    t = t.add(const Duration(hours: 2));
    await gate.before(av);
    gate.after(av, limited: false);
    expect(gate.stateOf(providerAlpha).strikes, 0);
    // Tageslimit 25
    final s = gate.stateOf(providerAlpha);
    s.count = av.dailyLimit;
    expect(() => gate.before(av), throwsA(isA<RateLimited>()));
    expect(gate.statusText(av), contains('25'));
  });

  test('Schlüssel erscheinen nicht in Fehlermeldungen', () {
    registerSecret('GEHEIM-1234567');
    expect(redactSecrets('Fehler bei https://x/?symbol=A&token=GEHEIM-1234567'), isNot(contains('GEHEIM')));
    expect(redactSecrets('Kopfzeile x-api-key: GEHEIM-1234567'), isNot(contains('GEHEIM')));
    final gate = RateGate();
    final m = providerById(providerEodhd)!;
    gate.after(m, limited: false, error: 'HTTP 401 für apiKey GEHEIM-1234567');
    expect(gate.statusText(m), isNot(contains('GEHEIM')));
  });

  test('Quelle je Kurs als JSON', () {
    final i = SeriesInfo(providerEodhd, 'SAP.XETRA', 'EUR', DateTime.utc(2026, 12, 13, 9));
    final j = SeriesInfo.fromJson(i.toJson())!;
    expect(j.provider, providerEodhd);
    expect(j.label, contains('EODHD'));
  });
}
