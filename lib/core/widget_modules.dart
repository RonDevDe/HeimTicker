import 'security.dart';
import 'simulation.dart';
import 'analysis.dart';
import 'company.dart';
import 'models.dart';
import 'snapshot.dart' show priceChart, sample, sampleList, compareColors, colorPrice;
import 'store.dart';

void fillWidgetModule(AppStore s, TileConfig t, Map<String, dynamic> base, DateTime now, DateTime from) {
  final inst = s.instruments[t.instrumentId];
  if (inst == null) {
    base['sub'] = 'Position nicht gefunden';
    return;
  }
  final module = t.module.isNotEmpty
      ? t.module
      : t.type == 'SPEZIAL'
          ? 'RSI'
          : 'UEBERSICHT';
  if (t.title.isEmpty) base['title'] = '${_labels[module] ?? module}: ${inst.name}';
  late final full = s.analysisSeries(inst).where((p) => !p.date.isAfter(now)).toList();
  late final start = t.range == '1T' && full.length >= 2 ? full[full.length - 2].date : from;
  late final view = full.where((p) => !p.date.isBefore(start)).toList();
  if (t.type == 'SPEZIAL') {
    _technical(t, module, base, full, view);
  } else if (module == 'CHART') {
    if (view.isEmpty) {
      base['sub'] = 'Keine Kurse im Zeitraum';
      return;
    }
    final change = view.length < 2 || view.first.value == 0 ? null : view.last.value / view.first.value - 1;
    base['headline'] = fmtEur(view.last.value);
    base['sub'] = '${isoDay(view.last.date)} · ${fmtPct(change)}';
    base['up'] = change == null ? null : change >= 0;
    base['chart'] = priceChart(inst.name, view);
    base['spark'] = sample([for (final p in view) p.value], 60);
  } else {
    switch (module) {
      case 'BESTAND':
      case 'SIMULATION':
        _holding(s, t, inst, base, now);
      case 'BERICHTE':
      case 'NACHRICHTEN':
        _messages(s, t, base);
      case 'UEBERSICHT':
      case 'KENNZAHLEN':
      case 'BEWERTUNG':
        _figures(s, inst, module, base, now, full);
      default:
        base['sub'] = 'Unbekanntes Firmenmodul';
    }
  }
}

Map<String, dynamic> _row(String label, String value, {String change = '', bool? up}) =>
    {'label': label, 'value': value, 'change': change, 'up': up};

const _labels = {
  'RSI': 'RSI (14)',
  'MACD': 'MACD',
  'SMA': 'Gleitende Durchschnitte',
  'BOLLINGER': 'Bollinger-Bänder',
  'FIB': 'Fibonacci',
  'DRAWDOWN': 'Drawdown',
  'SAISON': 'Saisonalität',
  'UEBERSICHT': 'Übersicht',
  'CHART': 'Chart',
  'BESTAND': 'Bestand',
  'SIMULATION': 'Simulation',
  'KENNZAHLEN': 'Kennzahlen',
  'BERICHTE': 'Berichte',
  'NACHRICHTEN': 'Nachrichten',
  'BEWERTUNG': 'Bewertung',
};

void _technical(TileConfig t, String module, Map<String, dynamic> base, List<PricePoint> full, List<PricePoint> view) {
  if (view.isEmpty) {
    base['sub'] = 'Keine Kurse im Zeitraum';
    return;
  }
  final closes = [for (final p in full) p.value];
  final values = [for (final p in view) p.value];
  // Erst auf der ganzen Historie rechnen. Alle Linien danach gemeinsam kürzen und abtasten.
  void chart(Map<String, List<double?>> lines) {
    final indices = sampleList(List.generate(view.length, (i) => i), 80);
    base['chart'] = {
      'dates': [for (final i in indices) isoDay(view[i].date)],
      'labels': lines.keys.toList(),
      'colors': [colorPrice, ...compareColors.take(lines.length - 1)],
      'lines': [
        for (final line in lines.values) [for (final i in indices) line[line.length - view.length + i]]
      ],
      'bars': null,
    };
    base['spark'] =
        sample(lines.values.first.skip(lines.values.first.length - view.length).whereType<double>().toList(), 60);
  }

  base['sub'] = 'Zu wenige Kurse';
  switch (module) {
    case 'RSI':
    case 'MACD':
      final lines = <String, List<double?>>{};
      if (module == 'RSI') {
        lines['RSI 14'] = rsi(closes);
      } else {
        final m = macd(closes);
        lines.addAll({'MACD': m.macd, 'Signal': m.signal, 'Histogramm': m.hist});
      }
      if (lines.values.first.last == null) return;
      String value(double? v) => v == null ? '–' : fmtNum(v, digits: module == 'RSI' ? 2 : 4);
      base['headline'] = value(lines.values.first.last);
      base['sub'] =
          module == 'RSI' ? 'RSI 14 · ${deDay(view.last.date)}' : 'Signal ${value(lines['Signal']!.last)} · 12/26/9';
      base['rows'] = [for (final e in lines.entries) _row(e.key, value(e.value.last))];
      chart(lines);
    case 'SMA':
    case 'BOLLINGER':
      final selected = t.indicators.split(',').map((v) => v.trim().toUpperCase()).where((v) => v.isNotEmpty).toSet();
      if (selected.isEmpty) selected.addAll(module == 'SMA' ? ['SMA50', 'SMA200'] : ['BOLLINGER']);
      final lines = <String, List<double?>>{'Kurs': closes};
      for (final n in [50, 200]) {
        if (selected.contains('SMA$n')) lines['SMA $n'] = sma(closes, n);
      }
      if (selected.contains('BOLLINGER')) {
        final b = bollinger(closes);
        lines.addAll({'Band oben': b.upper, 'SMA 20': b.mid, 'Band unten': b.lower});
      }
      base['headline'] = fmtEur(closes.last);
      base['sub'] = [
        if (selected.contains('KERZEN')) 'Kerzen als Linie',
        ...lines.keys.skip(1),
        if (lines.values.any((l) => l.last == null)) 'zu wenige Kurse'
      ].join(' · ');
      base['rows'] = [for (final e in lines.entries.skip(1)) _row(e.key, fmtEur(e.value.last))];
      chart(lines);
    case 'FIB':
      final f = fibonacci(values);
      if (f == null) {
        base['sub'] = 'Keine Kursspanne';
        return;
      }
      String label(double ratio) => '${fmtNum(ratio * 100, digits: 1)} %';
      base['headline'] = fmtEur(values.last);
      base['sub'] = 'Tief ${fmtEur(f.lo)} · Hoch ${fmtEur(f.hi)}';
      base['rows'] = [for (final (r, p) in f.levels) _row(label(r), fmtEur(p))];
      chart({'Kurs': values, for (final (r, p) in f.levels) label(r): List.filled(values.length, p)});
    case 'DRAWDOWN':
      if (values.length < 2) return;
      final dd = maxDrawdown(values);
      base['headline'] = fmtPct(dd.max);
      base['sub'] = 'Maximum · aktuell ${fmtPct(dd.current)}';
      base['rows'] = [
        if (dd.max < 0)
          for (final i in [dd.peak, dd.trough]) _row(deDay(view[i].date), fmtEur(values[i]))
      ];
      var high = values.first;
      final declines = <double>[];
      for (final v in values) {
        if (v > high) high = v;
        declines.add(high == 0 ? 0 : (v / high - 1) * 100);
      }
      chart({'Drawdown (%)': declines});
    case 'SAISON':
      final (means, counts) = seasonality(view);
      if (means.every((v) => v == null)) return;
      const months = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];
      base['headline'] = 'Ø Monatsrendite';
      base['sub'] = '${deDay(view.first.date)} – ${deDay(view.last.date)}';
      base['rows'] = [
        for (var i = 0; i < 12; i++)
          _row(months[i], fmtPct(means[i]), change: 'n=${counts[i]}', up: means[i] == null ? null : means[i]! >= 0)
      ];
    default:
      base['sub'] = 'Unbekanntes Analysemodul';
  }
}

void _figures(
    AppStore s, Instrument inst, String module, Map<String, dynamic> base, DateTime now, List<PricePoint> full) {
  final f = s.companyDataOf(inst);
  // Die Analysekurse sind in Euro. Fremdwährungen nur aus dem bereits umgerechneten Cache.
  final prices = f == null || f.currency == 'EUR'
      ? full
      : (s.companyPrices['${inst.id}|${f.currency}'] ?? const <PricePoint>[])
          .where((p) => !p.date.isAfter(now))
          .toList();
  final m = f == null ? const CompanyMetrics() : companyMetrics(f, prices.lastOrNull?.value, asOf: now);
  final asOf = m.asOf ?? f?.lastEnd;
  base['sub'] = f == null
      ? 'Keine Geschäftszahlen geladen'
      : [f.source, if (asOf != null) deDay(asOf), if (prices.isEmpty) 'Kein Kurs in ${f.currency}'].join(' · ');
  if (module == 'BEWERTUNG') {
    final from = DateTime.utc(now.year - 5, now.month, now.day);
    final mean = f == null
        ? null
        : meanOf(peHistory(f, prices.where((p) => !p.date.isBefore(from)).toList())
            .map((p) => p.value)
            .where((v) => v > 0 && v < 1000));
    final ratings = companyRating(m, peMean5: mean, closes: [for (final p in full) p.value]);
    final count = ratings.where((r) => r.level != 'N').length;
    base['headline'] = '$count von ${ratings.length} bewertet';
    const levels = {'G': 'Grün', 'Y': 'Gelb', 'R': 'Rot', 'N': '–'};
    base['rows'] = [
      for (final r in ratings)
        _row(r.label, levels[r.level] ?? '–',
            change: r.text,
            up: r.level == 'G'
                ? true
                : r.level == 'R'
                    ? false
                    : null)
    ];
    return;
  }
  String money(double? v) => v == null ? '–' : '${fmtNum(v)} ${f!.currency}';
  final overview = module == 'UEBERSICHT';
  final profile = s.companyProfiles[inst.id];
  if (overview) {
    base['headline'] = fmtEur(full.lastOrNull?.value);
    if (full.isNotEmpty) base['sub'] = 'Kurs ${deDay(full.last.date)} · ${base['sub']}';
  } else if (f != null) {
    base['headline'] = m.epsTtm == null ? 'Kennzahlen (${f.currency})' : 'EPS ${money(m.epsTtm)}';
  }
  base['rows'] = [
    if (overview && inst.isin.isNotEmpty) _row('ISIN', inst.isin),
    if (overview && profile != null && profile.sicDescription.isNotEmpty) _row('Branche', profile.sicDescription),
    if (f != null) ...[
      _row('KGV', m.pe == null ? '–' : fmtNum(m.pe!)),
      _row('Umsatz (TTM)', money(m.revenueTtm)),
      _row('Gewinn (TTM)', money(m.netIncomeTtm)),
      _row('Nettomarge', fmtPct(m.netMargin)),
      _row('Dividendenrendite', fmtPct(m.divYield)),
      if (!overview) ...[
        _row('Eigenkapitalquote', fmtPct(m.equityRatio)),
        _row('Free Cashflow (TTM)', money(m.fcfTtm)),
        _row('Marktkapitalisierung', money(m.marketCap)),
      ],
    ],
  ];
}

void _messages(AppStore s, TileConfig t, Map<String, dynamic> base) {
  final id = t.instrumentId;
  final limit = t.size == 'L' ? 12 : 6;
  String link(String url) => safeWebUri(url)?.toString() ?? '';
  if (t.module == 'NACHRICHTEN') {
    final items = s.news.where((n) => n.instrumentIds.contains(id)).toList();
    final unread = items.where((n) => !s.newsRead.contains(n.id)).length;
    base['headline'] = '$unread neu';
    base['sub'] = '${items.length} Meldungen';
    base['rows'] = [
      for (final n in items.take(limit))
        _row('${s.newsRead.contains(n.id) ? '' : '● '}${n.adhoc ? '[Ad-hoc] ' : ''}${n.title}',
            deDay(n.published.toLocal()),
            change: n.source)
    ];
    base['links'] = [for (final n in items.take(limit)) link(n.link)];
    return;
  }
  final reports = [
    for (final r in s.companyFilings[id] ?? const <Filing>[]) (r.filed, r.form, r.url, r.description),
    for (final r in s.companyManual[id]?.reports ?? const <OwnReport>[])
      (r.date, r.title, r.url, ownReportKinds[r.kind] ?? r.kind),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  base['headline'] = '${reports.length} Berichte';
  base['sub'] = reports.isEmpty ? 'Keine Berichte geladen' : 'Zuletzt ${deDay(reports.first.$1)}';
  base['rows'] = [for (final r in reports.take(limit)) _row(r.$2, deDay(r.$1), change: r.$4)];
  base['links'] = [for (final r in reports.take(limit)) link(r.$3)];
}

void _holding(AppStore s, TileConfig t, Instrument inst, Map<String, dynamic> base, DateTime now) {
  final h = holdingCost(inst.id, s.sortedTxns, now);
  String qty(double q) => '${fmtNum(q, digits: q == q.roundToDouble() ? 0 : 4)} Stück';
  if (t.module == 'BESTAND') {
    if (h.quantity <= 0) {
      base['sub'] = 'Kein Bestand';
      return;
    }
    final pos = s.resultOf(inst, now);
    final gain = pos.price == null ? null : pos.value - h.cost;
    base['headline'] = fmtEur(pos.price == null ? null : pos.value);
    base['sub'] = '${qty(h.quantity)} · G/V ${fmtEur(gain)}';
    base['up'] = gain == null ? null : gain >= 0;
    base['rows'] = [
      _row('Einstand', fmtEur(h.cost)),
      _row('Ø Kaufkurs', fmtEur(h.avgPrice)),
      _row('Kurs', fmtEur(pos.price)),
      _row('Gewinnschwelle', fmtEur(SimState(h.quantity, h.cost).breakEven(s.sellFeeRule)))
    ];
    return;
  }
  final scenarios = s.scenariosOf(inst.id);
  final x = scenarios.where((x) => t.scenarioId.isEmpty || x.id == t.scenarioId).firstOrNull;
  if (x == null) {
    base['sub'] = t.scenarioId.isEmpty ? 'Kein Szenario gespeichert' : 'Szenario nicht gefunden';
    return;
  }
  // Wie im Firmenreiter steht # für einen eigenen Kurs, die leere Kaufzone für keinen Nachkauf.
  final zones = {
    for (final z in s.marksOf(inst.id))
      if (z.kind == 'ZONE') z.id: z
  };
  final buy = zones[x.buyZoneId], sell = zones[x.sellZoneId];
  final own = x.buyZoneId == '#';
  if ([x.buyZoneId, x.sellZoneId].any((id) => id.isNotEmpty && id != '#' && !zones.containsKey(id))) {
    base['sub'] = '${x.name} · Zone nicht gefunden';
    return;
  }
  final result = simulate(
      holding: h,
      buyLo: own ? x.ownPrice : buy?.v1,
      buyHi: own ? x.ownPrice : buy?.v2,
      priceMode: own ? 'MID' : x.priceMode,
      ownPrice: x.ownPrice,
      qtyMode: x.qtyMode,
      qty: x.qty,
      tranches: own ? 1 : x.tranches,
      buyFee: buyFeeFor(x.feeMode, h, x.ownBuyFee),
      sellFee: x.sellFee ?? s.sellFeeRule,
      sellPrices: sell == null
          ? [if (x.sellZoneId == '#' && (x.ownSellPrice ?? 0) > 0) x.ownSellPrice!]
          : zonePrices(sell.v1, sell.v2 ?? sell.v1),
      wholeShares: x.qtyMode == 'BETRAG' && x.wholeShares);
  final after = result.after;
  final sales = <Map<String, dynamic>>[];
  if (after.quantity > 0) {
    for (final price in result.sellPrices) {
      final sale = after.sellAt(price, result.sellFee);
      sales.add(_row('G/V bei ${fmtEur(price)}', fmtEur(sale.$1), change: fmtPct(sale.$2), up: sale.$1 >= 0));
    }
  }
  base['headline'] = x.name;
  base['sub'] = 'Simulation · ${qty(after.quantity)}';
  base['rows'] = [
    _row('Nachkauf', fmtEur(result.buyCost), change: qty(result.buyQuantity)),
    _row('Einstand danach', fmtEur(after.cost)),
    _row('Gewinnschwelle', fmtEur(after.breakEven(result.sellFee))),
    ...sales,
  ];
}
