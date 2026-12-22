// Zeichenbausteine für die Analysen (ab 0.3.0): Kurs-/Kerzenchart mit Überlagerungen,
// Indikator-Panels (RSI, MACD), Saisonalitäts-Balken, Kreisdiagramm, Heatmap, Korrelationsmatrix.

import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/analysis.dart';
import '../core/models.dart';
import 'common.dart';
import 'wiki_page.dart';

class OverlayLine {
  final String label;
  final List<double?> values;
  final Color color;
  final double width;
  const OverlayLine(this.label, this.values, this.color, {this.width = 1.5});
}

/// Ab 0.10.0: waagerechte Linie mit Beschriftung (Fibonacci, Allzeithoch, eigene Linie) ab Index [from].
class ChartLevel {
  final double value;
  final Color color;
  final String label;
  final int from;
  final bool dashed;
  const ChartLevel(this.value, this.color, this.label, {this.from = 0, this.dashed = true});
}

/// Ab 0.10.0: Kursbereich als Fläche von Index [from] bis [to] (-1 = bis zum Ende).
class ChartZone {
  final double lo, hi;
  final int from, to;
  final Color color;
  final String label;
  const ChartZone(this.lo, this.hi, this.color, this.label, {this.from = 0, this.to = -1});
}

/// Ab 0.10.0: Linie zwischen zwei Punkten (Index, Kurs).
class ChartSegment {
  final int i1, i2;
  final double v1, v2;
  final Color color;
  const ChartSegment(this.i1, this.v1, this.i2, this.v2, this.color);
}

/// Ab 0.10.0: Beschriftung an einem Punkt (z. B. Welle 1–5).
class ChartNote {
  final int i;
  final double v;
  final String text;
  final Color color;
  const ChartNote(this.i, this.v, this.text, this.color);
}

/// Ab 0.12.0: Griff einer ausgewählten Marke im Bearbeiten-Modus (Ecke einer Zone, Endpunkt einer Linie, Mitte).
class ChartHandle {
  final int i;
  final double v;
  final Color color;
  final bool square; // Ecke (eckig) oder Punkt (rund)
  final bool center; // Mitte: verschiebt die ganze Marke
  const ChartHandle(this.i, this.v, this.color, {this.square = false, this.center = false});
}

/// Lage des zuletzt gezeichneten Charts – für „lange drücken“ (Datum und Kurs an der Stelle).
class ChartGeom {
  double w = 0, h = 0, lo = 0, hi = 1;
  int n = 0;
}

/// Ein Chartbereich mit gemeinsamer x-Achse (Index = Handelstag).
class ChartPanel {
  final List<OverlayLine> lines;
  final List<Candle>? candles;
  final List<double?>? hist; // Balken um 0 (MACD-Histogramm)
  final double? fixedMin, fixedMax;
  final List<double> hlines; // Hilfslinien, z. B. 30/70 beim RSI
  final List<ChartMarker> events; // ab 0.7.2 Käufe, ab 0.7.3 auch Verkäufe: senkrechte Linie, Punkt beim Preis
  final List<ChartLevel> levels; // ab 0.10.0
  final List<ChartZone> zones; // ab 0.10.0
  final List<ChartSegment> segments; // ab 0.10.0
  final List<ChartNote> notes; // ab 0.10.0
  final int? todayIndex; // ab 0.12.0: letzter Kurstag; rechts davon Zukunftsbereich (B130)
  final List<ChartHandle> handles; // ab 0.12.0: Griffe der ausgewählten Marke (B131)
  final List<int> selectedZones; // ab 0.12.0: Index in [zones], gestrichelt umrandet
  const ChartPanel(
      {this.lines = const [],
      this.candles,
      this.hist,
      this.fixedMin,
      this.fixedMax,
      this.hlines = const [],
      this.events = const [],
      this.levels = const [],
      this.zones = const [],
      this.segments = const [],
      this.notes = const [],
      this.todayIndex,
      this.handles = const [],
      this.selectedZones = const []});
}

class IndicatorChart extends StatelessWidget {
  final List<DateTime> dates;
  final ChartPanel panel;
  final double height;
  final bool showDates;
  final String? title;
  /// Ab 0.10.0: lange drücken liefert Datum und Kurs an dieser Stelle (eigene Chartmarke setzen).
  final void Function(DateTime date, double value)? onLongPress;
  /// Ab 0.12.0: Lage nach außen geben (Bearbeiten mit Griffen).
  final ChartGeom? geom;
  const IndicatorChart(
      {super.key,
      required this.dates,
      required this.panel,
      this.height = 260,
      this.showDates = true,
      this.title,
      this.onLongPress,
      this.geom});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final geom = this.geom ?? ChartGeom();
    final paint = CustomPaint(
      painter: _PanelPainter(dates, panel, showDates, theme.textTheme.labelSmall ?? const TextStyle(fontSize: 10),
          theme.colorScheme.outlineVariant, geom),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (title != null) withWikiHelp(Text(title!, style: theme.textTheme.labelMedium), title!),
      SizedBox(
        height: height,
        width: double.infinity,
        child: onLongPress == null
            ? paint
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (d) {
                  if (geom.n < 2 || geom.w <= 0 || geom.h <= 0) return;
                  final i = (d.localPosition.dx / geom.w * (geom.n - 1)).round().clamp(0, geom.n - 1);
                  final v = geom.lo + (4 + geom.h - d.localPosition.dy) / geom.h * (geom.hi - geom.lo);
                  onLongPress!(dates[i], v);
                },
                child: paint,
              ),
      ),
      if (panel.events.any((e) => !e.date.isBefore(dates.isEmpty ? e.date : dates.first)))
        Padding(padding: const EdgeInsets.only(top: 2), child: tradeLegend(context)),
      if (panel.lines.length > 1 || panel.candles != null)
        Wrap(spacing: 14, children: [
          for (final l in panel.lines)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 14, height: 3, color: l.color),
              const SizedBox(width: 5),
              Text(l.label, style: theme.textTheme.labelSmall),
            ]),
        ]),
    ]);
  }
}

class _PanelPainter extends CustomPainter {
  final List<DateTime> dates;
  final ChartPanel p;
  final bool showDates;
  final TextStyle style;
  final Color gridColor;
  final ChartGeom? geom;
  _PanelPainter(this.dates, this.p, this.showDates, this.style, this.gridColor, [this.geom]);

  void _text(Canvas c, String s, Offset o, {bool right = false, bool center = false}) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    var dx = o.dx;
    if (right) dx -= tp.width;
    if (center) dx -= tp.width / 2;
    tp.paint(c, Offset(dx, o.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = dates.length;
    if (n < 2) {
      _text(canvas, 'Zu wenig Kursdaten – bitte Kurse aktualisieren.', Offset(8, size.height / 2));
      return;
    }
    const right = 58.0;
    final bottom = showDates ? 18.0 : 4.0;
    final w = size.width - right, h = size.height - bottom - 4;
    var lo = double.infinity, hi = -double.infinity;
    void take(double? v) {
      if (v == null || !v.isFinite) return;
      lo = min(lo, v);
      hi = max(hi, v);
    }

    for (final l in p.lines) {
      l.values.forEach(take);
    }
    for (final c in p.candles ?? const <Candle>[]) {
      take(c.low);
      take(c.high);
    }
    if (p.hist != null) {
      p.hist!.forEach(take);
      take(0);
    }
    for (final l in p.levels) {
      take(l.value);
    }
    for (final z in p.zones) {
      take(z.lo);
      take(z.hi);
    }
    for (final sg in p.segments) {
      take(sg.v1);
      take(sg.v2);
    }
    for (final nt in p.notes) {
      take(nt.v);
    }
    // Käufe im sichtbaren Zeitraum: Index des ersten Handelstags am oder nach dem Kaufdatum.
    // Bestandsänderungen im sichtbaren Zeitraum: Index des ersten Handelstags am oder nach dem Datum
    // (Buchung am Wochenende → nächster Handelstag).
    final evAt = <(int, double, Color)>[];
    for (final e in p.events) {
      if (e.date.isBefore(dates.first) || !e.value.isFinite) continue;
      var i = dates.indexWhere((d) => !d.isBefore(e.date));
      if (i < 0) {
        if (e.date.difference(dates.last).inDays > 4) continue;
        i = dates.length - 1;
      }
      evAt.add((i, e.value, e.color));
      take(e.value);
    }
    if (p.fixedMin != null) lo = p.fixedMin!;
    if (p.fixedMax != null) hi = p.fixedMax!;
    if (!lo.isFinite || !hi.isFinite) return;
    if (hi == lo) {
      hi += 1;
      lo -= 1;
    }
    final pad = p.fixedMin == null ? (hi - lo) * 0.05 : 0.0;
    lo -= pad;
    hi += pad;
    double x(int i) => w * i / (n - 1);
    double y(double v) => 4 + h - (v - lo) / (hi - lo) * h;
    if (geom != null) {
      geom!
        ..w = w
        ..h = h
        ..lo = lo
        ..hi = hi
        ..n = n;
    }
    // ab 0.12.0: Zukunftsbereich rechts vom letzten Kurstag (B130)
    final ti = p.todayIndex;
    if (ti != null && ti >= 0 && ti < n - 1) {
      canvas.drawRect(Rect.fromLTRB(x(ti), 4, w, 4 + h), Paint()..color = gridColor.withAlpha(45));
      final dash = Paint()
        ..color = gridColor
        ..strokeWidth = 1;
      for (var yy = 4.0; yy < 4 + h; yy += 7) {
        canvas.drawLine(Offset(x(ti), yy), Offset(x(ti), min(yy + 3, 4 + h)), dash);
      }
      _text(canvas, 'heute · Zukunft →', Offset(x(ti) + 4, 12));
    }
    // ab 0.10.0: Zonen unter allem anderen
    for (var zi = 0; zi < p.zones.length; zi++) {
      final z = p.zones[zi];
      final to = z.to < 0 || z.to >= n ? n - 1 : z.to;
      final from = z.from.clamp(0, n - 1);
      final r = Rect.fromLTRB(x(from), y(max(z.lo, z.hi)), x(to), y(min(z.lo, z.hi)));
      canvas.drawRect(r, Paint()..color = z.color.withAlpha(40));
      if (p.selectedZones.contains(zi)) {
        canvas.drawRect(
            r,
            Paint()
              ..color = z.color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2);
      }
      if (z.label.isNotEmpty) _text(canvas, z.label, Offset(x(from) + 4, y(max(z.lo, z.hi)) + 7));
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var g = 0; g <= 3; g++) {
      final v = lo + (hi - lo) * g / 3;
      canvas.drawLine(Offset(0, y(v)), Offset(w, y(v)), grid);
      _text(canvas, compactNum(v), Offset(w + 4, y(v)));
    }
    final help = Paint()
      ..color = gridColor
      ..strokeWidth = 1.2;
    for (final hl in p.hlines) {
      canvas.drawLine(Offset(0, y(hl)), Offset(w, y(hl)), help);
    }
    if (p.hist != null) {
      final bw = max(1.0, w / n * 0.7);
      for (var i = 0; i < n && i < p.hist!.length; i++) {
        final v = p.hist![i];
        if (v == null) continue;
        canvas.drawRect(Rect.fromPoints(Offset(x(i) - bw / 2, y(0)), Offset(x(i) + bw / 2, y(v))),
            Paint()..color = (v >= 0 ? Colors.green.shade400 : Colors.red.shade400));
      }
    }
    if (p.candles != null) {
      final bw = max(1.0, w / n * 0.65);
      for (var i = 0; i < n && i < p.candles!.length; i++) {
        final c = p.candles![i];
        final col = c.close >= c.open ? Colors.green.shade700 : Colors.red.shade700;
        final paint = Paint()
          ..color = col
          ..strokeWidth = 1;
        canvas.drawLine(Offset(x(i), y(c.high)), Offset(x(i), y(c.low)), paint);
        final top = y(max(c.open, c.close)), bot = y(min(c.open, c.close));
        canvas.drawRect(Rect.fromLTRB(x(i) - bw / 2, top, x(i) + bw / 2, max(bot, top + 1)), paint);
      }
    }
    for (final l in p.lines) {
      final path = Path();
      var started = false;
      for (var i = 0; i < n && i < l.values.length; i++) {
        final v = l.values[i];
        if (v == null || !v.isFinite) {
          started = false;
          continue;
        }
        if (!started) {
          path.moveTo(x(i), y(v));
          started = true;
        } else {
          path.lineTo(x(i), y(v));
        }
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = l.color
            ..strokeWidth = l.width
            ..style = PaintingStyle.stroke);
    }
    // ab 0.10.0: Linien, Strecken und Beschriftungen
    for (final l in p.levels) {
      final yy = y(l.value);
      final paint = Paint()
        ..color = l.color
        ..strokeWidth = 1.2;
      final from = x(l.from.clamp(0, n - 1));
      if (l.dashed) {
        for (var xx = from; xx < w; xx += 9) {
          canvas.drawLine(Offset(xx, yy), Offset(min(xx + 5, w), yy), paint);
        }
      } else {
        canvas.drawLine(Offset(from, yy), Offset(w, yy), paint);
      }
      if (l.label.isNotEmpty) _text(canvas, l.label, Offset(w - 4, yy - 7), right: true);
    }
    for (final sg in p.segments) {
      canvas.drawLine(
          Offset(x(sg.i1.clamp(0, n - 1)), y(sg.v1)),
          Offset(x(sg.i2.clamp(0, n - 1)), y(sg.v2)),
          Paint()
            ..color = sg.color
            ..strokeWidth = 1.8);
    }
    for (final nt in p.notes) {
      final o = Offset(x(nt.i.clamp(0, n - 1)), y(nt.v));
      canvas.drawCircle(o, 3, Paint()..color = nt.color);
      _text(canvas, nt.text, o.translate(0, -10), center: true);
    }
    for (final (i, _, c) in evAt) {
      canvas.drawLine(Offset(x(i), 4), Offset(x(i), 4 + h),
          Paint()
            ..color = c.withAlpha(130)
            ..strokeWidth = 1);
    }
    for (final (i, v, c) in evAt) {
      canvas.drawCircle(Offset(x(i), y(v)), 5.5, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(x(i), y(v)), 4, Paint()..color = c);
    }
    // ab 0.12.0: Griffe der ausgewählten Marke
    for (final hd in p.handles) {
      final o = Offset(x(hd.i.clamp(0, n - 1)), y(hd.v));
      if (hd.center) {
        canvas.drawCircle(o, 7, Paint()..color = hd.color.withAlpha(150));
        continue;
      }
      final fill = Paint()..color = Colors.white;
      final ring = Paint()
        ..color = hd.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      if (hd.square) {
        final r = Rect.fromCenter(center: o, width: 12, height: 12);
        canvas.drawRect(r, fill);
        canvas.drawRect(r, ring);
      } else {
        canvas.drawCircle(o, 6, fill);
        canvas.drawCircle(o, 6, ring);
      }
    }
    if (showDates) {
      final span = dates.last.difference(dates.first).inDays;
      for (var k = 0; k <= 4; k++) {
        final i = ((n - 1) * k / 4).round();
        final d = dates[i];
        final s = span > 700 ? '${d.month.toString().padLeft(2, '0')}/${d.year}' : deDay(d).substring(0, 6);
        _text(canvas, s, Offset(x(i), size.height - 8), center: k > 0 && k < 4, right: k == 4);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PanelPainter old) => true;
}

/// Ø-Monatsrendite je Kalendermonat als Balken.
class SeasonalityChart extends StatelessWidget {
  final List<double?> values;
  final List<int> counts;
  const SeasonalityChart({super.key, required this.values, required this.counts});

  static const months = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    final vals = values.map((v) => (v ?? 0) * 100).toList();
    final mx = max(1.0, vals.map((v) => v.abs()).fold<double>(0, max)) * 1.15;
    return SizedBox(
      height: 180,
      child: BarChart(BarChartData(
        minY: -mx,
        maxY: mx,
        barGroups: [
          for (var i = 0; i < 12; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                  toY: vals[i],
                  width: 12,
                  borderRadius: BorderRadius.zero,
                  color: values[i] == null ? Colors.grey : (vals[i] >= 0 ? Colors.green.shade600 : Colors.red.shade600)),
            ]),
        ],
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                '${months[g.x]}: ${fmtNum(rod.toY, digits: 1)} %\n${counts[g.x]} Jahre',
                const TextStyle(color: Colors.white, fontSize: 11)),
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
              sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 40,
                  getTitlesWidget: (v, m) => Text('${fmtNum(v, digits: 0)} %', style: style))),
          bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  getTitlesWidget: (v, m) => Text(months[v.toInt().clamp(0, 11)], style: style))),
        ),
      )),
    );
  }
}

const slicePalette = [
  Color(0xFF2E6DB4), Color(0xFFE08A00), Color(0xFF3A9D5D), Color(0xFFB4442E), Color(0xFF7B5BB6),
  Color(0xFF1F9AA8), Color(0xFF9A7B1F), Color(0xFF7A7A7A),
];

/// Kreisdiagramm mit Legende (Anteile in %).
class AllocationPie extends StatelessWidget {
  final String title;
  final List<Slice> slices;
  const AllocationPie({super.key, required this.title, required this.slices});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = slices.fold<double>(0, (a, s) => a + s.value);
    if (total <= 0) return const SizedBox.shrink();
    return SizedBox(
      width: 300,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleSmall),
            SizedBox(
              height: 150,
              child: PieChart(PieChartData(
                sectionsSpace: 1,
                centerSpaceRadius: 32,
                sections: [
                  for (var i = 0; i < slices.length; i++)
                    PieChartSectionData(
                      value: slices[i].value,
                      color: slicePalette[i % slicePalette.length],
                      radius: 40,
                      title: slices[i].value / total >= 0.08 ? '${fmtNum(slices[i].value / total * 100, digits: 0)} %' : '',
                      titleStyle: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                ],
              )),
            ),
            for (var i = 0; i < slices.length; i++)
              Row(children: [
                Container(width: 10, height: 10, color: slicePalette[i % slicePalette.length]),
                const SizedBox(width: 6),
                Expanded(child: Text(slices[i].label, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis)),
                Text('${fmtNum(slices[i].value / total * 100, digits: 1)} %  ${fmtEur(slices[i].value)}',
                    style: theme.textTheme.bodySmall),
              ]),
          ]),
        ),
      ),
    );
  }
}

/// Farbe für eine Veränderung (rot … grau … grün), gesättigt bei ±[cap].
Color changeHeat(double? v, {double cap = 0.05}) {
  if (v == null) return Colors.grey.shade400;
  final t = (v / cap).clamp(-1.0, 1.0);
  return t >= 0
      ? Color.lerp(Colors.grey.shade300, Colors.green.shade700, t)!
      : Color.lerp(Colors.grey.shade300, Colors.red.shade700, -t)!;
}

class HeatCell {
  final String label;
  final double weight; // Anteil am Portfolio 0..1
  final double? change;
  const HeatCell(this.label, this.weight, this.change);
}

/// Heatmap: Kachelbreite nach Gewicht, Farbe nach Veränderung.
class Heatmap extends StatelessWidget {
  final List<HeatCell> cells;
  final double cap;
  const Heatmap({super.key, required this.cells, this.cap = 0.05});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final full = c.maxWidth;
      return Wrap(spacing: 4, runSpacing: 4, children: [
        for (final cell in cells)
          Container(
            width: max(96.0, min(full, full * cell.weight * 1.6)),
            height: 64,
            padding: const EdgeInsets.all(6),
            color: changeHeat(cell.change, cap: cap),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cell.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
              const Spacer(),
              Text('${fmtPct(cell.change)} · ${fmtNum(cell.weight * 100, digits: 1)} %',
                  style: const TextStyle(color: Colors.white, fontSize: 11)),
            ]),
          ),
      ]);
    });
  }
}

/// Korrelationsmatrix als Tabelle mit Farbskala (−1 rot … +1 grün).
class CorrelationTable extends StatelessWidget {
  final List<String> labels;
  final List<List<double?>> m;
  const CorrelationTable({super.key, required this.labels, required this.m});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    String short(String s) => s.length > 12 ? '${s.substring(0, 11)}…' : s;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const FixedColumnWidth(64),
        columnWidths: const {0: FixedColumnWidth(120)},
        children: [
          TableRow(children: [
            const SizedBox(),
            for (final l in labels)
              Padding(padding: const EdgeInsets.all(4), child: Text(short(l), style: style, maxLines: 2)),
          ]),
          for (var i = 0; i < labels.length; i++)
            TableRow(children: [
              Padding(padding: const EdgeInsets.all(4), child: Text(short(labels[i]), style: style)),
              for (var j = 0; j < labels.length; j++)
                Container(
                  height: 32,
                  alignment: Alignment.center,
                  color: m[i][j] == null ? Colors.grey.shade200 : changeHeat(m[i][j], cap: 1),
                  child: Text(m[i][j] == null ? '–' : fmtNum(m[i][j]!, digits: 2),
                      style: style?.copyWith(color: m[i][j] == null ? null : Colors.white)),
                ),
            ]),
        ],
      ),
    );
  }
}
