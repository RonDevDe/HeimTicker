import 'dart:math' as math;

// Gemeinsame UI-Bausteine: Kachel (Widget-Instanz), Sparkline, Linienchart, Eingabehilfen.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import 'themes.dart';

({double cw, double ch, int cols}) dashboardGrid(double maxW) {
  maxW = math.max(1.0, maxW);
  final cw = math.min(maxW / 4, 190.0);
  final cols = math.max(4, (maxW / cw).floor());
  final ch = (cw * 0.62).clamp(92.0, 120.0).toDouble();
  return (cw: maxW / cols, ch: ch, cols: cols);
}

Color changeColor(BuildContext context, bool? up) {
  if (up == null) return Theme.of(context).colorScheme.onSurfaceVariant;
  final c = htColors(context);
  if (c != null) return up ? c.up : c.down;
  return up ? Colors.green.shade700 : Colors.red.shade700;
}

/// Zeichnet eine Kachel aus ihrem Schnappschuss – dieselben Daten wie Android und Plasmoid.
/// [widgetLook]: Farben aus dem Widget-Stil (Vorschau im Widget-Editor); sonst App-Design.
class TileCard extends StatelessWidget {
  final Map<String, dynamic> tile;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? forceSize;
  final bool overImage;
  final bool widgetLook;
  /// ab 0.8.0: feste Höhe im Raster des Dashboards bzw. der Vorschau. Dann wird der Inhalt so gekürzt
  /// (erst Zeilen, dann Chart), dass er hineinpasst – nichts wird abgeschnitten.
  final double? height;
  const TileCard(
      {super.key,
      required this.tile,
      this.onTap,
      this.onLongPress,
      this.forceSize,
      this.overImage = false,
      this.widgetLook = false,
      this.height});

  @override
  Widget build(BuildContext context) {
    final style = (tile['style'] as Map<String, dynamic>?) ?? const {};
    if (!widgetLook || style.isEmpty) return _body(context, style);
    final base = Theme.of(context);
    final text = hexColor(style['text'] as String?, base.colorScheme.onSurface);
    final sec = hexColor(style['sec'] as String?, base.colorScheme.onSurfaceVariant);
    final ht = htColors(context);
    final data = base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      colorScheme: base.colorScheme.copyWith(
          onSurface: text, onSurfaceVariant: sec, primary: hexColor(style['accent'] as String?, base.colorScheme.primary)),
      extensions: [
        if (ht != null)
          ht.copyWith(
              up: hexColor(style['up'] as String?, ht.up), down: hexColor(style['down'] as String?, ht.down)),
      ],
    );
    return Theme(data: data, child: Builder(builder: (context) => _body(context, style)));
  }

  Widget _body(BuildContext context, Map<String, dynamic> style) {
    final size = forceSize ?? (tile['size'] as String? ?? 'M');
    final rows = (tile['rows'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final spark = (tile['spark'] as List<dynamic>? ?? []).map((e) => (e as num).toDouble()).toList();
    final up = tile['up'] as bool?;
    final theme = Theme.of(context);
    final layout = style['layout'] as String? ?? 'STANDARD';
    final showChartOpt = style['showChart'] as bool? ?? true;
    final chart = showChartOpt && layout != 'ZEILEN' && layout != 'RASTER' ? tile['chart'] as Map<String, dynamic>? : null;
    final table = tile['table'] as Map<String, dynamic>?;
    final showTable = table != null && size == 'L' && layout == 'STANDARD';
    final maxRows = showTable
        ? 0
        : (size == 'L' ? rows.length : (size == 'M' ? (chart != null ? 2 : (layout == 'ZEILEN' ? 6 : 4)) : 0));
    final deco = widgetLook && style.isNotEmpty
        ? BoxDecoration(
            color: hexColor(style['bg'] as String?, theme.colorScheme.surface)
                .withAlpha((((style['alpha'] as num?)?.toDouble() ?? 0.85) * 255).round()),
            borderRadius: BorderRadius.circular(18),
          )
        : tileDecoration(context, overImage: overImage);

    // ab 0.8.0: Titel ein/aus, Titelgröße, Schriftgröße (fest oder automatisch nach Rastergröße), kompakte Kopfzeile
    final f = (style['fontFactor'] as num?)?.toDouble() ?? 1.0;
    final tf = (style['titleFactor'] as num?)?.toDouble() ?? 1.0;
    final showTitle = style['showTitle'] as bool? ?? true;
    final compactHead = style['compactHeader'] as bool? ?? false;
    TextStyle? scaled(TextStyle? s, double k) => s == null ? null : s.copyWith(fontSize: (s.fontSize ?? 14) * k);
    final titleStyle = scaled(theme.textTheme.titleSmall, f * tf);
    final headStyle = scaled(theme.textTheme.headlineSmall, f * (compactHead ? 0.8 : 1.0));
    final bodyStyle = scaled(theme.textTheme.bodySmall, f);
    final titleText = tile['title'] as String? ?? '';
    final subText = tile['sub'] as String? ?? '';
    final head = <Widget>[
      if (compactHead)
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          if (showTitle)
            Expanded(child: Text(titleText, style: titleStyle, maxLines: 1, overflow: TextOverflow.ellipsis))
          else
            const Spacer(),
          const SizedBox(width: 8),
          Flexible(flex: 2, child: FittedBox(fit: BoxFit.scaleDown,
              child: Text(tile['headline'] as String? ?? '–', style: headStyle, maxLines: 1))),
        ])
      else ...[
        if (showTitle) ...[
          Text(titleText, style: titleStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
        ],
        Text(tile['headline'] as String? ?? '–', style: headStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
      if (subText.isNotEmpty)
        Text(subText,
            maxLines: height != null ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: bodyStyle?.copyWith(color: changeColor(context, up))),
    ];
    // Platzbudget im Raster: Höhe minus Rand/Innenabstand minus Kopf.
    final rowH = (bodyStyle?.fontSize ?? 12) * 1.45 + 4;
    double? avail;
    if (height != null) {
      final headH = (compactHead
              ? (headStyle?.fontSize ?? 24) * 1.3
              : (showTitle ? (titleStyle?.fontSize ?? 14) * 1.4 + 4 : 0) + (headStyle?.fontSize ?? 24) * 1.3) +
          (subText.isNotEmpty ? rowH : 0);
      avail = height! - 8 - 28 - headH;
    }
    final hasVisual = size != 'S' &&
        (chart != null || (spark.length >= 2 && layout != 'ZEILEN' && layout != 'RASTER' && showChartOpt));
    var visualH = chart != null ? (size == 'L' ? 200.0 : 120.0) : (size == 'L' ? 90.0 : 56.0);
    var gridRows = -1; // -1 = ohne Raster (alte Regel)
    if (avail != null) {
      if (hasVisual) {
        // Das Diagramm zuerst einplanen, erst danach zusätzliche Kennzahlen.
        final capacity = ((avail - 44 - 16) / rowH).floor();
        final keepRows = capacity.clamp(0, math.min(2, rows.length)).toInt();
        visualH = avail - 8 - keepRows * rowH - (keepRows > 0 ? 8 : 0);
        if (visualH < 44) {
          visualH = 0;
          gridRows = (avail / rowH).floor().clamp(0, rows.length).toInt();
        } else {
          gridRows = keepRows;
        }
      } else {
        gridRows = ((avail - 8) / rowH).floor().clamp(0, rows.length).toInt();
      }
    }
    // Große Kachel mit Tabelle (z. B. Positionen): Chart höchstens 45 % der Höhe, Rest für die Tabelle.
    if (avail != null && showTable) {
      if (hasVisual) {
        visualH = (avail * 0.45).clamp(0.0, 200.0).toDouble();
        if (visualH < 44) visualH = 0;
      }
      gridRows = 0;
    }
    final showVisual = hasVisual && visualH > 0;
    final visual = <Widget>[
      if (showVisual && chart != null) ...[
        const SizedBox(height: 8),
        SnapshotChart(chart: chart, height: visualH, legend: size == 'L' && visualH >= 160,
            fitHeight: height != null),
      ] else if (showVisual) ...[
        const SizedBox(height: 8),
        SizedBox(height: visualH, child: Sparkline(values: spark, color: changeColor(context, up))),
      ],
    ];
    Widget rowLine(Map<String, dynamic> r) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(
                child: Text(r['label'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: bodyStyle)),
            Flexible(flex: 2, child: Tooltip(message: r['value'] as String? ?? '',
                child: Text(r['value'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: bodyStyle))),
            if ((r['change'] as String? ?? '').isNotEmpty) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 64,
                child: Text(r['change'] as String,
                    textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: bodyStyle?.copyWith(color: changeColor(context, r['up'] as bool?))),
              ),
            ],
          ]),
        );
    Widget rowCell(Map<String, dynamic> r) => Container(
          width: 120,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurface.withAlpha(18),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(r['label'] as String? ?? '',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
            if ((r['value'] as String? ?? '').isNotEmpty) Text(r['value'] as String, style: theme.textTheme.bodySmall),
            Text(r['change'] as String? ?? '',
                style: theme.textTheme.titleSmall?.copyWith(color: changeColor(context, r['up'] as bool?))),
          ]),
        );
    final nRows = gridRows >= 0 ? gridRows : maxRows;
    final list = <Widget>[
      if (showTable) ...[const SizedBox(height: 8), SnapshotTable(table: table)],
      if (nRows > 0 && rows.isNotEmpty) ...[
        const SizedBox(height: 8),
        if (layout == 'RASTER')
          Wrap(spacing: 6, runSpacing: 6, children: [for (final r in rows.take(size == 'L' ? 12 : 6)) rowCell(r)])
        else
          for (final r in rows.take(nRows)) rowLine(r),
      ],
    ];
    final children = layout == 'CHARTOBEN' ? [...visual, const SizedBox(height: 6), ...head, ...list] : [...head, ...visual, ...list];
    return Container(
      margin: const EdgeInsets.all(4),
      height: height == null ? null : height! - 8,
      decoration: deco,
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: height == null
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children)
                // Im Raster: Rest abschneiden statt Überlauf-Fehler (Schätzung oben hält den Inhalt meist ganz drin).
                : SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
                  ),
          ),
        ),
      ),
    );
  }
}

class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  const Sparkline({super.key, required this.values, required this.color});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _SparkPainter(values, color), size: Size.infinite);
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  final Color color;
  _SparkPainter(this.v, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    var lo = v.reduce((a, b) => a < b ? a : b), hi = v.reduce((a, b) => a > b ? a : b);
    if (hi == lo) {
      hi += 1;
      lo -= 1;
    }
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = size.width * i / (v.length - 1);
      final y = size.height - (v[i] - lo) / (hi - lo) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.v != v || old.color != color;
}

String compactSeriesName(String label, [String identifier = '']) {
  final name = label.trim().characters;
  final short = name.length > 22 ? '${name.take(21)}…' : name.toString();
  final id = identifier.trim();
  return id.isEmpty || label.trim() == id ? short : '$id · $short';
}

String _hoverTime(DateTime d) {
  if (d.hour == 0 && d.minute == 0) return deDay(d);
  return '${deDay(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class ChartLine {
  final String label;
  final Color color;
  final List<PricePoint> points; // Wert NaN = Lücke
  final List<int>? dash; // ab 0.6.0: gestrichelt, z. B. [6, 4]
  final bool legend; // ab 0.6.0: false = nicht in der Legende (Teilstück einer anderen Linie)
  final double width;
  final String? hoverLabel;
  const ChartLine(this.label, this.color, this.points, {this.hoverLabel, this.dash, this.legend = true, this.width = 2});
}

/// Farben der Bestandsänderungen in allen Charts: Kauf blau (ab 0.7.2), Verkauf mit Gewinn grün,
/// Verkauf mit Verlust rot (ab 0.7.3).
const buyBlue = Color(0xFF1565C0);
const sellGainGreen = Color(0xFF2E7D32);
const sellLossRed = Color(0xFFC62828);

Color tradeColor(bool buy, bool? gain) => buy ? buyBlue : (gain == false ? sellLossRed : sellGainGreen);

/// Erklärung unter Charts mit Bestandsänderungen.
Widget tradeLegend(BuildContext context) {
  final style = Theme.of(context).textTheme.labelSmall;
  Widget item(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 2, height: 12, color: c),
        const SizedBox(width: 3),
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(t, style: style),
      ]);
  return Wrap(spacing: 14, runSpacing: 2, children: [
    item(buyBlue, 'Kauf'),
    item(sellGainGreen, 'Verkauf mit Gewinn'),
    item(sellLossRed, 'Verkauf mit Verlust'),
  ]);
}

/// Einzelpunkt im Chart (ab 0.6.0): Kauf, Stichtag, Händlerabruf.
class ChartMarker {
  final DateTime date;
  final double value;
  final Color color;
  final String shape; // KREIS, RAUTE, DREIECK
  final String label;
  const ChartMarker(this.date, this.value, this.color, {this.shape = 'KREIS', this.label = ''});
}

/// Seitenabstand für scrollende Seiten (ab 0.6.0): unten Platz für Systemleiste und Schaltflächen,
/// damit nichts von Navigationsleiste, Taskleiste oder „+“-Knopf verdeckt wird.
EdgeInsets pagePadding(BuildContext context, {double all = 16, bool fab = false}) {
  final bottom = MediaQuery.viewPaddingOf(context).bottom;
  return EdgeInsets.fromLTRB(all, all, all, all + bottom + 32 + (fab ? 80 : 0));
}

String compactNum(double v) {
  final a = v.abs();
  if (a >= 1e6) return '${fmtNum(v / 1e6, digits: 1)} Mio';
  if (a >= 1e4) return '${fmtNum(v / 1e3, digits: 0)} Tsd';
  return fmtNum(v, digits: a >= 100 ? 0 : 2);
}

/// Linienchart über Datum; x-Achse in Tagen seit 1970.
class DateLineChart extends StatelessWidget {
  final List<ChartLine> lines;
  final double height;
  final bool log; // ab 0.5.1: logarithmische y-Achse (Werte > 0)
  final String Function(double)? yLabel;
  final String hoverUnit;
  final int? highlight; // hervorgehobene Linie (andere blass)
  final ValueChanged<int?>? onLegendTap;
  final bool showLegend;
  final List<ChartMarker> markers; // ab 0.6.0
  /// Bestandsänderungen (ab 0.7.2 Käufe, ab 0.7.3 auch Verkäufe): dünne senkrechte Linie am Datum in der
  /// Farbe des Punkts, der Punkt liegt beim Buchungspreis. Alle im sichtbaren Zeitraum werden gezeigt.
  final List<ChartMarker> events;
  const DateLineChart(
      {super.key,
      required this.lines,
      this.markers = const [],
      this.events = const [],
      this.height = 260,
      this.log = false,
      this.yLabel,
      this.hoverUnit = '',
      this.highlight,
      this.onLegendTap,
      this.showLegend = true});

  @override
  Widget build(BuildContext context) {
    final all = lines.expand((l) => l.points).where((p) => !p.value.isNaN).toList();
    if (all.length < 2) {
      return SizedBox(
          height: height,
          child: const Center(child: Text('Noch keine Daten – Kurse aktualisieren oder Buchungen erfassen.')));
    }
    double x(DateTime d) => d.millisecondsSinceEpoch / 86400000.0;
    double y(double v) => log ? (v > 0 ? math.log(v) / math.ln10 : double.nan) : v;
    String yText(double v) {
      final raw = log ? math.pow(10, v).toDouble() : v;
      return yLabel != null ? yLabel!(raw) : compactNum(raw);
    }

    final firstX = all.map((p) => x(p.date)).reduce((a, b) => a < b ? a : b);
    final lastX = all.map((p) => x(p.date)).reduce((a, b) => a > b ? a : b);
    // Buchungen bis 7 Tage vor dem ersten bzw. nach dem letzten Kurspunkt (Wochenende, Feiertage, noch kein Kurs)
    // gehören noch zum Zeitraum; die Achse wird dafür erweitert.
    final inRange = [
      for (final e in events)
        if (x(e.date) >= firstX - 7 && x(e.date) <= lastX + 7 && e.value.isFinite && !y(e.value).isNaN) e
    ];
    final minX = [firstX, for (final e in inRange) x(e.date)].reduce(math.min);
    final maxX = [lastX, for (final e in inRange) x(e.date)].reduce(math.max);
    final span = (maxX - minX).abs() < 1 ? 1.0 : maxX - minX;
    final markers = [...this.markers, ...inRange]..sort((a, b) => a.date.compareTo(b.date));
    final style = Theme.of(context).textTheme.labelSmall;
    return Column(children: [
      SizedBox(
        height: height,
        child: LineChart(LineChartData(
          minX: minX,
          maxX: maxX,
          lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            maxContentWidth: 280,
            getTooltipItems: (spots) {
              String? previous;
              return spots.map((sp) {
                final k = sp.barIndex;
                final i = sp.spotIndex;
                final series = k < lines.length ? lines[k] : null;
                final point = series?.points[i];
                final marker = series == null ? markers[i] : null;
                final time = _hoverTime(point?.date ?? marker!.date);
                final header = time == previous ? '' : '$time\n';
                previous = time;
                final label = series?.hoverLabel ?? compactSeriesName(series?.label ?? marker!.label);
                final value = point?.value ?? marker!.value;
                final amount = fmtNum(value, digits: value.abs() < 1 ? 4 : 2);
                return LineTooltipItem('$header${label.isEmpty ? '' : '$label: '}$amount$hoverUnit',
                    TextStyle(color: series?.color ?? marker!.color, fontSize: 12));
              }).toList();
            },
          )),
          extraLinesData: ExtraLinesData(verticalLines: [
            for (final e in inRange) VerticalLine(x: x(e.date), color: e.color.withAlpha(130), strokeWidth: 1),
          ]),
          lineBarsData: [
            for (var k = 0; k < lines.length; k++)
              LineChartBarData(
                spots: [
                  for (final p in lines[k].points)
                    if (y(p.value).isNaN) FlSpot.nullSpot else FlSpot(x(p.date), y(p.value))
                ],
                color: highlight == null || highlight == k ? lines[k].color : lines[k].color.withAlpha(60),
                barWidth: highlight == k ? lines[k].width + 1.5 : lines[k].width,
                dashArray: lines[k].dash,
                isCurved: false,
                dotData: FlDotData(show: markers.isEmpty && lines[k].points.length <= 40),
              ),
            if (markers.isNotEmpty)
              LineChartBarData(
                spots: [for (final m in markers) FlSpot(x(m.date), y(m.value))],
                barWidth: 0,
                color: Colors.transparent,
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (spot, pct, bar, i) {
                    final m = markers[i];
                    return switch (m.shape) {
                      'RAUTE' => FlDotSquarePainter(size: 9, color: m.color, strokeWidth: 1.5, strokeColor: Colors.white),
                      'DREIECK' => FlDotCrossPainter(size: 10, color: m.color, width: 2.5),
                      _ => FlDotCirclePainter(radius: 5.5, color: m.color, strokeWidth: 1.5, strokeColor: Colors.white),
                    };
                  },
                ),
              ),
          ],
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 56,
                getTitlesWidget: (v, meta) => Text(yText(v), style: style),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                interval: span / 4,
                getTitlesWidget: (v, meta) {
                  final d = DateTime.fromMillisecondsSinceEpoch((v * 86400000).round(), isUtc: true);
                  final label = span > 400
                      ? '${d.year}'
                      : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${(d.year % 100).toString().padLeft(2, '0')}';
                  return Padding(padding: const EdgeInsets.only(top: 6), child: Text(label, style: style));
                },
              ),
            ),
          ),
        )),
      ),
      if (lines.where((l) => l.legend).length > 1 && showLegend)
        Wrap(spacing: 16, children: [
          for (var k = 0; k < lines.length; k++)
            if (lines[k].legend)
            InkWell(
              onTap: onLegendTap == null ? null : () => onLegendTap!(highlight == k ? null : k),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 14, height: highlight == k ? 5 : 3, color: lines[k].color),
                  const SizedBox(width: 6),
                  Text(lines[k].label,
                      style: highlight == k ? style?.copyWith(fontWeight: FontWeight.bold) : style),
                ]),
              ),
            ),
        ]),
      if (inRange.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: tradeLegend(context)),
    ]);
  }
}

/// Auswahl eines Datums mit Textfeld-Anzeige.
class DateField extends StatelessWidget {
  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  const DateField({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: DateTime(1950),
          lastDate: DateTime.now().add(const Duration(days: 1)),
        );
        if (d != null) onChanged(day(d));
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today)),
        child: Text(deDay(value)),
      ),
    );
  }
}

/// Zahl aus deutschem oder englischem Format.
double? parseUserNum(String s) {
  var t = s.trim().replaceAll(' ', '').replaceAll('€', '').replaceAll('%', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(t);
}

String numToField(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  var s = v.toString();
  if (s.contains('e')) s = v.toStringAsFixed(6);
  return s.replaceAll('.', ',');
}

Future<bool> confirm(BuildContext context, String title, String text) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
      ],
    ),
  );
  return r ?? false;
}

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));


Color hexColor(String? hex, Color fallback) {
  if (hex == null || hex.length != 7 || !hex.startsWith('#')) return fallback;
  final v = int.tryParse(hex.substring(1), radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

String _shortDate(String iso, bool yearOnly) {
  final d = parseDay(iso);
  if (yearOnly) return '${d.year}';
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${(d.year % 100).toString().padLeft(2, '0')}';
}

/// Chart aus Schnappschuss-Daten: Linien (z. B. Wert, Invest, Verkäufe) und darunter
/// Gewinn/Verlust-Balken (grün/rot) mit eigener Nulllinie. x-Achse = Messpunkt-Index.
class SnapshotChart extends StatelessWidget {
  final Map<String, dynamic> chart;
  final double height;
  final bool legend;
  final bool fitHeight;
  const SnapshotChart({super.key, required this.chart, this.height = 220, this.legend = true, this.fitHeight = false});

  @override
  Widget build(BuildContext context) {
    final dates = (chart['dates'] as List<dynamic>? ?? []).cast<String>();
    final lines = (chart['lines'] as List<dynamic>? ?? [])
        .map((l) => (l as List<dynamic>).map((e) => (e as num?)?.toDouble()).toList())
        .toList();
    final labels = (chart['labels'] as List<dynamic>? ?? []).cast<String>();
    final colors = (chart['colors'] as List<dynamic>? ?? []).cast<String>();
    final bars = (chart['bars'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList();
    // ab 0.9.0 (F4): Käufe/Verkäufe als Balken in der Liniengrafik – überbrücken den Sprung der Hauptlinie
    final trades = (chart['trades'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
    final style = Theme.of(context).textTheme.labelSmall;
    final n = dates.length;
    if (n < 2) {
      return SizedBox(
          height: height * 0.5,
          child: const Center(child: Text('Noch keine Daten – Kurse aktualisieren oder Buchungen erfassen.')));
    }
    final yearOnly = parseDay(dates.last).difference(parseDay(dates.first)).inDays > 400;
    final interval = ((n - 1) / 4).floorToDouble().clamp(1.0, double.infinity).toDouble();
    Widget bottom(double v, TitleMeta meta) {
      final i = v.round();
      if (i < 0 || i >= n || (v - i).abs() > 1e-6) return const SizedBox.shrink();
      return Padding(padding: const EdgeInsets.only(top: 6), child: Text(_shortDate(dates[i], yearOnly), style: style));
    }

    Widget left(double v, TitleMeta meta) => Text(compactNum(v), style: style);
    final green = Colors.green.shade600, red = Colors.red.shade600;
    // Im Dashboard teilen sich Legende, Kurslinie und Balken die verfügbare Höhe.
    final showBars = bars != null && bars.isNotEmpty && (!fitHeight || height >= 160);
    final lineHeight = fitHeight
        ? (height - (legend ? 24 : 0) - (showBars ? 26 : 0)) / (showBars ? 1.4 : 1)
        : height;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: lineHeight,
        child: LineChart(LineChartData(
          minX: 0,
          maxX: (n - 1).toDouble(),
          lineBarsData: [
            for (var k = 0; k < lines.length; k++)
              LineChartBarData(
                spots: [
                  for (var i = 0; i < lines[k].length && i < n; i++)
                    lines[k][i] == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), lines[k][i]!)
                ],
                color: hexColor(k < colors.length ? colors[k] : null, Theme.of(context).colorScheme.primary),
                barWidth: k == 0 ? 2.5 : 1.8,
                isCurved: false,
                dotData: FlDotData(show: n <= 24 && trades.isEmpty),
              ),
            if (lines.isNotEmpty)
              for (final tr in trades)
                if (_tradeSpan(tr, lines.first) case (final i, final from, final to, final color))
                  LineChartBarData(
                    spots: [FlSpot(i, from), FlSpot(i, to)],
                    color: color,
                    barWidth: (360 / n).clamp(3.0, 8.0).toDouble(),
                    isCurved: false,
                    dotData: const FlDotData(show: false),
                  ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              maxContentWidth: 280,
              getTooltipItems: (spots) {
                final ids = (chart['identifiers'] as List?)?.cast<String>() ?? const <String>[];
                int? previous;
                return spots.map((sp) {
                  final k = sp.barIndex, i = sp.x.round();
                  if (k >= lines.length || i < 0 || i >= n) return null;
                  final header = i == previous ? '' : '${deDay(parseDay(dates[i]))}\n';
                  previous = i;
                  final name = compactSeriesName(k < labels.length ? labels[k] : '', k < ids.length ? ids[k] : '');
                  final value = chart['unit'] == null ? fmtEur(sp.y) : '${fmtNum(sp.y)} ${chart['unit']}';
                  return LineTooltipItem('$header$name: $value${k == 0 ? _tradeInfo(trades, i) : ''}',
                      TextStyle(color: sp.bar.color ?? Colors.white, fontSize: 12));
                }).toList();
              },
            ),
          ),
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 56, getTitlesWidget: left)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                  showTitles: !showBars, reservedSize: 26, interval: interval, getTitlesWidget: bottom),
            ),
          ),
        )),
      ),
      if (showBars) ...[
        const SizedBox(height: 4),
        Text(chart['barsLabel'] as String? ?? 'Gewinn/Verlust', style: style),
        SizedBox(
          height: lineHeight * 0.4,
          child: BarChart(BarChartData(
            alignment: BarChartAlignment.spaceBetween,
            minY: _minY(bars),
            maxY: _maxY(bars),
            barGroups: [
              for (var i = 0; i < bars.length; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                    toY: bars[i],
                    color: bars[i] >= 0 ? green : red,
                    width: (240 / bars.length).clamp(2.0, 12.0).toDouble(),
                    borderRadius: BorderRadius.zero,
                  ),
                ]),
            ],
            gridData: const FlGridData(show: true, drawVerticalLine: false),
            borderData: FlBorderData(show: false),
            barTouchData: BarTouchData(enabled: true),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles:
                  AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 56, getTitlesWidget: left)),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(showTitles: true, reservedSize: 26, interval: interval, getTitlesWidget: bottom),
              ),
            ),
          )),
        ),
      ],
      if (legend)
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Wrap(spacing: 16, children: [
          for (var k = 0; k < labels.length; k++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 14,
                  height: 3,
                  color: hexColor(k < colors.length ? colors[k] : null, Theme.of(context).colorScheme.primary)),
              const SizedBox(width: 6),
              Text(labels[k], style: style),
            ]),
          if (bars != null)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 7, height: 10, color: green),
              Container(width: 7, height: 10, color: red),
              const SizedBox(width: 6),
              Text(chart['barsLabel'] as String? ?? 'Gewinn/Verlust', style: style),
            ]),
          if (trades.isNotEmpty) ...[
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 4, height: 12, color: buyBlue),
              const SizedBox(width: 6),
              Text('Kauf (Zufluss)', style: style),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 4, height: 12, color: sellGainGreen),
              Container(width: 4, height: 12, color: sellLossRed),
              const SizedBox(width: 6),
              Text('Verkauf mit Gewinn/Verlust', style: style),
            ]),
          ],
        ])),
    ]);
  }

  /// Balken eines Messabschnitts: von Wert − Nettozufluss bis Wert. Netto-Kauf blau, sonst nach realisiertem
  /// Ergebnis grün/rot.
  static (double, double, double, Color)? _tradeSpan(Map<String, dynamic> tr, List<double?> main) {
    final i = (tr['i'] as num?)?.toInt() ?? -1;
    if (i < 0 || i >= main.length || main[i] == null) return null;
    final buy = (tr['buy'] as num?)?.toDouble() ?? 0, sell = (tr['sell'] as num?)?.toDouble() ?? 0;
    final realized = (tr['realized'] as num?)?.toDouble() ?? 0;
    final net = buy - sell;
    if (net.abs() < 0.005) return null;
    final to = main[i]!;
    final color = net > 0 ? buyBlue : (realized >= 0 ? sellGainGreen : sellLossRed);
    return (i.toDouble(), to - net, to, color);
  }

  static String _tradeInfo(List<Map<String, dynamic>> trades, int i) {
    for (final tr in trades) {
      if ((tr['i'] as num?)?.toInt() != i) continue;
      final buy = (tr['buy'] as num?)?.toDouble() ?? 0, sell = (tr['sell'] as num?)?.toDouble() ?? 0;
      final rz = (tr['realized'] as num?)?.toDouble() ?? 0;
      return [
        if (buy > 0.005) '\nKäufe ${fmtEur(buy)}',
        if (sell > 0.005) '\nVerkäufe ${fmtEur(sell)} · realisiert ${fmtEur(rz)}',
      ].join();
    }
    return '';
  }

  static double _minY(List<double> v) {
    final lo = v.reduce((a, b) => a < b ? a : b);
    final hi = v.reduce((a, b) => a > b ? a : b);
    if (lo >= 0) return 0;
    final double span = (hi > 0 ? hi : 0.0) - lo;
    return lo - span * 0.1;
  }

  static double _maxY(List<double> v) {
    final lo = v.reduce((a, b) => a < b ? a : b);
    final hi = v.reduce((a, b) => a > b ? a : b);
    if (hi <= 0) return lo == 0 ? 1.0 : 0.0;
    final double span = hi - (lo < 0 ? lo : 0.0);
    return hi + span * 0.1;
  }
}

/// Tabelle aus Schnappschuss-Daten (z. B. Positionen mit Gewinn/Verlust).
class SnapshotTable extends StatelessWidget {
  final Map<String, dynamic> table;
  const SnapshotTable({super.key, required this.table});

  @override
  Widget build(BuildContext context) {
    final header = (this.table['header'] as List<dynamic>? ?? []).cast<String>();
    final rows = (this.table['rows'] as List<dynamic>? ?? []).map((r) => (r as List<dynamic>).cast<String>()).toList();
    if (rows.isEmpty) return const Text('Keine Positionen.');
    final style = Theme.of(context).textTheme.bodySmall;
    TextStyle? cellStyle(List<String> r, int i) => i >= header.length - 2 && i < r.length
        ? style?.copyWith(color: r[i].startsWith('−') ? Colors.red.shade700 : Colors.green.shade700)
        : style;
    final table = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 32,
        dataRowMinHeight: 28,
        dataRowMaxHeight: 36,
        columnSpacing: 14,
        columns: [
          for (var i = 0; i < header.length; i++)
            DataColumn(label: Text(header[i], style: style?.copyWith(fontWeight: FontWeight.w600)), numeric: i > 0),
        ],
        rows: [
          for (final r in rows)
            DataRow(cells: [
              for (var i = 0; i < header.length; i++) DataCell(Text(i < r.length ? r[i] : '', style: cellStyle(r, i))),
            ]),
        ],
      ),
    );
    return CardTable(
      header: header,
      rows: [
        for (final r in rows) [for (var i = 0; i < header.length; i++) Text(i < r.length ? r[i] : '', style: cellStyle(r, i))]
      ],
      table: table,
    );
  }
}

// ------------------------------------------------------------------ Handy/Tablet (ab 0.9.0, F5/F6)

/// Breakpoints: Handy < 600, Tablet 600–1024, Desktop ab 1024 logischen Pixeln.
enum FormFactor { phone, tablet, desktop }

FormFactor formFactorOf(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 600 ? FormFactor.phone : (w < 1024 ? FormFactor.tablet : FormFactor.desktop);
}

bool isPhone(BuildContext context) => formFactorOf(context) == FormFactor.phone;

/// Zeile „Bezeichnung – Wert“ (F5). Schmal (< 440 px Kartenbreite): Bezeichnung klein oben, Wert darunter,
/// Zusatz grau als dritte Zeile. Breiter: Bezeichnung links, Wert rechts mit höchstens 55 % der Breite.
class InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final String extra;
  final bool bold;
  final Color? color;
  const InfoRow(this.label, this.value, {super.key, this.extra = '', this.bold = false, this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final valueStyle = t.bodyMedium?.copyWith(fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color);
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 440) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: muted),
            Text(value, style: valueStyle),
            if (extra.isNotEmpty) Text(extra, style: muted),
          ]),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(label, style: t.bodyMedium)),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: c.maxWidth * 0.55),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(value, style: valueStyle, textAlign: TextAlign.end),
              if (extra.isNotEmpty) Text(extra, style: muted, textAlign: TextAlign.end),
            ]),
          ),
        ]),
      );
    });
  }
}

/// Kennzahl-Kachel (F1): Bezeichnung, Wert, optional Unterzeile (z. B. Gewinn/Verlust).
class KpiBox extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final Color? subColor;
  final bool big;
  const KpiBox(this.label, this.value, {super.key, this.sub = '', this.subColor, this.big = false});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest.withAlpha(110), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant), maxLines: 2),
        Text(value, style: (big ? t.titleLarge : t.titleMedium)?.copyWith(fontWeight: FontWeight.w700)),
        if (sub.isNotEmpty) Text(sub, style: t.bodySmall?.copyWith(color: subColor)),
      ]),
    );
  }
}

/// Raster aus Kennzahl-Kacheln: Handy 2 Spalten, sonst [columns].
class KpiGrid extends StatelessWidget {
  final List<Widget> children;
  final int columns;
  const KpiGrid(this.children, {super.key, this.columns = 4});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth < 440 ? 2 : (c.maxWidth < 760 ? math.min(3, columns) : columns);
      const gap = 8.0;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (final k in children) SizedBox(width: w, child: k),
      ]);
    });
  }
}

/// Z4 (ab 0.9.0): Tabelle, die am Handy (< 600 px) als Karten erscheint – je Zeile eine Karte mit der ersten
/// Spalte als Titel und den übrigen Spalten als „Bezeichnung – Wert“. Per Schalter zurück zur Tabelle.
class CardTable extends StatefulWidget {
  final List<String> header;
  final List<List<Widget>> rows;
  final List<Widget>? foot;
  final Widget table; // breite Ansicht (meist DataTable in waagerechtem Scroll)
  const CardTable({super.key, required this.header, required this.rows, required this.table, this.foot});

  @override
  State<CardTable> createState() => _CardTableState();
}

class _CardTableState extends State<CardTable> {
  bool asTable = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final narrow = c.maxWidth < 600;
      final toggle = Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          icon: Icon(asTable ? Icons.view_agenda_outlined : Icons.table_rows_outlined, size: 18),
          label: Text(asTable ? 'Als Karten' : 'Als Tabelle'),
          onPressed: () => setState(() => asTable = !asTable),
        ),
      );
      if (!narrow) return widget.table;
      if (asTable) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [toggle, widget.table]);
      final t = Theme.of(context).textTheme;
      final muted = t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
      Widget card(List<Widget> r, {bool foot = false}) => Card(
            margin: const EdgeInsets.symmetric(vertical: 4),
            color: foot ? Theme.of(context).colorScheme.surfaceContainerHighest : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (r.isNotEmpty)
                  DefaultTextStyle.merge(style: const TextStyle(fontWeight: FontWeight.w700), child: r.first),
                for (var i = 1; i < r.length && i < widget.header.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Text(widget.header[i], style: muted)),
                      const SizedBox(width: 8),
                      Flexible(child: Align(alignment: Alignment.centerRight, child: r[i])),
                    ]),
                  ),
              ]),
            ),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        toggle,
        for (final r in widget.rows) card(r),
        if (widget.foot != null) card(widget.foot!, foot: true),
      ]);
    });
  }
}
