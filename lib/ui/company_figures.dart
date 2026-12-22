// Geschäftszahlen ab 0.13.0 (B137–B142; Mockup-Zeichenfläche 18): eigene Farben nach Bedeutung, Fluss vom Umsatz
// zum Gewinn (Sankey), Wasserfälle, Margen- und Quotenlinien, Rendite-Balken, Bilanzstruktur, Scores.

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/models.dart' show fmtNum;
import '../core/statements.dart';
import '../core/store.dart';
import 'common.dart';

// ---------------------------------------------------------------- Farben (B138)

/// HeimTicker-eigene Palette für Geschäftszahlen: Erlöse Eisblau (Logo), Ergebnisse Salbeigrün,
/// Kosten Ocker-Abstufungen, Rot nur für Verlust; je hell/dunkel abgestimmt.
class FigPalette {
  final Color revenue, result, result2, result3, loss, income;
  final List<Color> costs;
  final double band;
  const FigPalette(this.revenue, this.result, this.result2, this.result3, this.loss, this.income, this.costs, this.band);

  static const dark = FigPalette(Color(0xFF7CC4FF), Color(0xFFA3D9A5), Color(0xFF86C98F), Color(0xFF6FBF7E), Color(0xFFFF8A80),
      Color(0xFF9FD8E8), [Color(0xFFE0B36A), Color(0xFFCF9A55), Color(0xFFBD8448), Color(0xFFA9743F), Color(0xFF93653A)], 0.42);
  static const light = FigPalette(Color(0xFF2B7BC4), Color(0xFF4E9A57), Color(0xFF3F8A4A), Color(0xFF2F7A3C), Color(0xFFC50F1F),
      Color(0xFF2C8FA6), [Color(0xFFC8902F), Color(0xFFB57D2A), Color(0xFFA26C25), Color(0xFF8F5E22), Color(0xFF7A511F)], 0.32);

  static FigPalette of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;

  Color forNode(FlowNode n, int costIndex) => switch (n.kind) {
        FlowKind.revenue => revenue,
        FlowKind.result => n.col <= 1 ? result : (n.id == 'ni' ? result3 : result2),
        FlowKind.loss => loss,
        FlowKind.income => income,
        FlowKind.cost => costs[costIndex % costs.length],
      };

  Color forStep(WaterStep s, int costIndex) => switch (s.kind) {
        FlowKind.revenue => revenue,
        FlowKind.result => result2,
        FlowKind.loss => loss,
        FlowKind.income => income,
        FlowKind.cost => costs[costIndex % costs.length],
      };
}

/// Anteil ohne Vorzeichen, z. B. „58,0 %“.
String _pc(double v) => '${fmtNum(v * 100, digits: 1)} %';

TextPainter _tp(String t, TextStyle st, {double maxW = 400}) =>
    TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
      ..layout(maxWidth: maxW);

// ---------------------------------------------------------------- Fluss (Sankey, B139)

class _NodeBox {
  final FlowNode n;
  final Rect r;
  final Color c;
  _NodeBox(this.n, this.r, this.c);
}

class _Band {
  final FlowLink l;
  final Path p;
  _Band(this.l, this.p);
}

class _FlowLayout {
  final List<_NodeBox> boxes;
  final List<_Band> bands;
  _FlowLayout(this.boxes, this.bands);
}

/// Fluss vom Umsatz zum Nettoergebnis. Werte direkt an den Knoten (Betrag, Anteil am Umsatz), Stufen-Namen unten.
class FlowChart extends StatelessWidget {
  final IncomeFlow flow;
  final String Function(double) fmt;
  final double height;
  const FlowChart({super.key, required this.flow, required this.fmt, this.height = 360});

  static const stageNames = {
    'FUNKTION': ['Erlöse', 'nach Herstellkosten', 'nach Betriebskosten', 'nach Zinsen & Steuern'],
    'ART': ['Erlöse', 'nach Betriebskosten', 'nach Zinsen & Steuern'],
    'EINFACH': ['Erlöse', 'nach Betriebskosten', 'nach Zinsen & Steuern'],
  };

  _FlowLayout _layout(Size size, FigPalette pal) {
    final cols = max(2, flow.columns);
    const labelW = 150.0, top = 6.0, bottom = 22.0, gap = 34.0, nodeW = 10.0;
    final leftPad = min(120.0, size.width * 0.16);
    final usable = size.width - leftPad - labelW;
    double xOf(int c) => leftPad + usable * c / (cols - 1);
    final byCol = <int, List<FlowNode>>{};
    for (final n in flow.nodes) {
      byCol.putIfAbsent(n.col, () => []).add(n);
    }
    var maxTotal = 0.0;
    var maxCount = 1;
    for (final l in byCol.values) {
      maxTotal = max(maxTotal, l.fold(0.0, (a, n) => a + n.value));
      maxCount = max(maxCount, l.length);
    }
    final h = size.height - top - bottom;
    final scale = maxTotal <= 0 ? 0.0 : max(0.0, h - gap * (maxCount - 1)) / maxTotal;
    final boxes = <String, _NodeBox>{};
    var costIdx = 0;
    for (final e in byCol.entries) {
      var y = top;
      for (final n in e.value) {
        final hh = max(2.0, n.value * scale);
        final c = pal.forNode(n, n.kind == FlowKind.cost ? costIdx++ : 0);
        boxes[n.id] = _NodeBox(n, Rect.fromLTWH(xOf(e.key), y, nodeW, hh), c);
        y += hh + gap;
      }
    }
    final outOff = <String, double>{}, inOff = <String, double>{};
    final bands = <_Band>[];
    for (final l in flow.links) {
      final a = boxes[l.from], b = boxes[l.to];
      if (a == null || b == null) continue;
      final hh = l.value * scale;
      final y0 = a.r.top + (outOff[l.from] ?? 0);
      final y1 = b.r.top + (inOff[l.to] ?? 0);
      outOff[l.from] = (outOff[l.from] ?? 0) + hh;
      inOff[l.to] = (inOff[l.to] ?? 0) + hh;
      final x0 = a.r.right, x1 = b.r.left;
      final mx = (x0 + x1) / 2;
      final p = Path()
        ..moveTo(x0, y0)
        ..cubicTo(mx, y0, mx, y1, x1, y1)
        ..lineTo(x1, y1 + hh)
        ..cubicTo(mx, y1 + hh, mx, y0 + hh, x0, y0 + hh)
        ..close();
      bands.add(_Band(l, p));
    }
    return _FlowLayout(boxes.values.toList(), bands);
  }

  @override
  Widget build(BuildContext context) {
    final pal = FigPalette.of(context);
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, height);
      final lay = _layout(size, pal);
      return GestureDetector(
        onTapUp: (d) {
          final o = d.localPosition;
          for (final b in lay.boxes) {
            if (b.r.inflate(8).contains(o)) {
              toast(context, '${b.n.label}: ${fmt(b.n.value)} · ${_pc(b.n.value / flow.revenue)} vom Umsatz'
                  '${b.n.residual ? ' · als Rest berechnet' : ''}');
              return;
            }
          }
          for (final b in lay.bands.reversed) {
            if (b.p.contains(o)) {
              String name(String id) => flow.node(id)?.label ?? id;
              toast(context, '${name(b.l.from)} → ${name(b.l.to)}: ${fmt(b.l.value)} · ${_pc(b.l.value / flow.revenue)} vom Umsatz');
              return;
            }
          }
        },
        child: CustomPaint(
          size: size,
          painter: _FlowPainter(lay, flow, pal, fmt, stageNames[flow.mode] ?? const [],
              theme.colorScheme.onSurface, theme.colorScheme.onSurfaceVariant),
        ),
      );
    });
  }
}

class _FlowPainter extends CustomPainter {
  final _FlowLayout lay;
  final IncomeFlow flow;
  final FigPalette pal;
  final String Function(double) fmt;
  final List<String> stages;
  final Color text, muted;
  _FlowPainter(this.lay, this.flow, this.pal, this.fmt, this.stages, this.text, this.muted);

  @override
  void paint(Canvas canvas, Size size) {
    final colorOf = {for (final b in lay.boxes) b.n.id: b.c};
    final boxOf = {for (final b in lay.boxes) b.n.id: b};
    for (final b in lay.bands) {
      final a = boxOf[b.l.from]!, z = boxOf[b.l.to]!;
      final costPath = z.n.kind == FlowKind.cost;
      final alpha = (pal.band * (costPath ? 0.8 : 1) * 255).round();
      final paint = Paint()
        ..shader = LinearGradient(colors: [colorOf[b.l.from]!.withAlpha(alpha), colorOf[b.l.to]!.withAlpha(alpha)])
            .createShader(Rect.fromLTRB(a.r.right, 0, z.r.left, size.height));
      canvas.drawPath(b.p, paint);
    }
    final small = TextStyle(fontSize: 11, color: muted);
    final big = TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: text);
    for (final b in lay.boxes) {
      canvas.drawRRect(RRect.fromRectAndRadius(b.r, const Radius.circular(3)), Paint()..color = b.c);
      if (b.n.kind == FlowKind.loss) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(b.r.inflate(1.5), const Radius.circular(4)),
            Paint()
              ..color = pal.loss
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2);
      }
      final left = b.n.col == 0;
      final share = b.n.value / flow.revenue;
      final sub = b.n.id == 'rev'
          ? '100 %'
          : '${_pc(share)}${b.n.kind == FlowKind.result ? ' Marge' : (b.n.kind == FlowKind.cost ? ' vom Umsatz' : '')}'
              '${b.n.residual ? ' · Rest' : ''}';
      final lines = [
        _tp(b.n.label, small, maxW: 146),
        _tp('${b.n.kind == FlowKind.loss ? '−' : ''}${fmt(b.n.value)}', big.copyWith(color: b.n.kind == FlowKind.loss ? pal.loss : text), maxW: 146),
        _tp(sub, small, maxW: 146),
      ];
      var y = b.r.top + 1;
      for (final t in lines) {
        final x = left ? b.r.left - 6 - t.width : b.r.right + 6;
        t.paint(canvas, Offset(x, y));
        y += t.height;
      }
    }
    if (stages.isNotEmpty) {
      final xs = <int, double>{};
      for (final b in lay.boxes) {
        xs[b.n.col] = b.r.left;
      }
      for (final e in xs.entries) {
        if (e.key >= stages.length) continue;
        final t = _tp(stages[e.key], small);
        t.paint(canvas, Offset(e.value + 5 - t.width / 2, size.height - 16));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FlowPainter old) => true;
}

// ---------------------------------------------------------------- Wasserfall

class WaterfallChart extends StatelessWidget {
  final List<WaterStep> steps;
  final String Function(double) fmt;
  final double height;
  const WaterfallChart({super.key, required this.steps, required this.fmt, this.height = 220});

  @override
  Widget build(BuildContext context) {
    final pal = FigPalette.of(context);
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, c) {
      return GestureDetector(
        onTapUp: (d) {
          if (steps.isEmpty) return;
          final i = (d.localPosition.dx / c.maxWidth * steps.length).floor().clamp(0, steps.length - 1);
          toast(context, '${steps[i].label}: ${steps[i].value < 0 ? '−' : ''}${fmt(steps[i].value.abs())}');
        },
        child: CustomPaint(
          size: Size(c.maxWidth, height),
          painter: _WaterPainter(steps, pal, fmt, theme.colorScheme.onSurface, theme.colorScheme.onSurfaceVariant,
              theme.colorScheme.outlineVariant),
        ),
      );
    });
  }
}

class _WaterPainter extends CustomPainter {
  final List<WaterStep> steps;
  final FigPalette pal;
  final String Function(double) fmt;
  final Color text, muted, grid;
  _WaterPainter(this.steps, this.pal, this.fmt, this.text, this.muted, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    if (steps.isEmpty) return;
    // Laufende Summe
    final spans = <(double, double)>[];
    var run = 0.0;
    for (final s in steps) {
      if (s.total) {
        spans.add((0, s.value));
        run = s.value;
      } else {
        spans.add((run, run + s.value));
        run += s.value;
      }
    }
    final all = [for (final s in spans) ...[s.$1, s.$2], 0.0];
    final hi = all.reduce(max), lo = all.reduce(min);
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    const bottom = 30.0, topPad = 16.0;
    final h = size.height - bottom - topPad;
    double y(double v) => topPad + h - (v - lo) / span * h;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()..color = grid);
    final slot = size.width / steps.length;
    final bw = slot * 0.62;
    final small = TextStyle(fontSize: 10, color: muted);
    var costIdx = 0;
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      final (a, b) = spans[i];
      final x = slot * i + (slot - bw) / 2;
      final c = pal.forStep(s, s.kind == FlowKind.cost ? costIdx++ : 0);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(x, y(max(a, b)), x + bw, max(y(min(a, b)), y(max(a, b)) + 1.5)),
              const Radius.circular(2)),
          Paint()..color = c);
      if (i < steps.length - 1) {
        final next = steps[i + 1].total ? spans[i + 1].$2 : spans[i + 1].$1;
        if ((next - b).abs() < span * 1e-6 || !steps[i + 1].total) {
          canvas.drawLine(Offset(x + bw, y(b)), Offset(x + slot, y(b)), Paint()..color = grid);
        }
      }
      final v = _tp('${s.value < 0 ? '−' : ''}${fmt(s.value.abs())}', TextStyle(fontSize: 10, color: text), maxW: slot);
      v.paint(canvas, Offset(x + bw / 2 - v.width / 2, y(max(a, b)) - 13));
      final l = _tp(s.label, small, maxW: slot - 2);
      l.paint(canvas, Offset(slot * i + slot / 2 - l.width / 2, size.height - bottom + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _WaterPainter old) => true;
}

// ---------------------------------------------------------------- Linien (Margen, Quoten, Aktien)

class FigLine {
  final String name;
  final Color color;
  final List<double?> values;
  const FigLine(this.name, this.color, this.values);
}

class LinesChart extends StatelessWidget {
  final List<FigLine> lines;
  final List<String> labels;
  final String Function(double) fmt;
  final double height;
  const LinesChart({super.key, required this.lines, required this.labels, required this.fmt, this.height = 160});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(
        builder: (context, c) => GestureDetector(
          onTapUp: (d) {
            if (labels.isEmpty) return;
            final i = (d.localPosition.dx / c.maxWidth * labels.length).floor().clamp(0, labels.length - 1);
            toast(context,
                '${labels[i]}: ${[for (final l in lines) '${l.name} ${l.values.length > i && l.values[i] != null ? fmt(l.values[i]!) : '–'}'].join(' · ')}');
          },
          child: CustomPaint(
            size: Size(c.maxWidth, height),
            painter: _LinesPainter(lines, labels, fmt, theme.colorScheme.onSurfaceVariant, theme.colorScheme.outlineVariant),
          ),
        ),
      ),
      Wrap(spacing: 12, children: [
        for (final l in lines)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 3, color: l.color),
            const SizedBox(width: 4),
            Text(l.name, style: theme.textTheme.bodySmall),
          ]),
      ]),
    ]);
  }
}

class _LinesPainter extends CustomPainter {
  final List<FigLine> lines;
  final List<String> labels;
  final String Function(double) fmt;
  final Color muted, grid;
  _LinesPainter(this.lines, this.labels, this.fmt, this.muted, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final vals = [for (final l in lines) ...l.values.whereType<double>()].where((v) => v.isFinite).toList();
    if (vals.isEmpty || labels.isEmpty) return;
    var hi = vals.reduce(max), lo = min(0.0, vals.reduce(min));
    if (hi == lo) hi = lo + 1;
    hi += (hi - lo) * 0.08;
    const left = 40.0, bottom = 16.0;
    final w = size.width - left - 4, h = size.height - bottom - 4;
    double x(int i) => left + (labels.length == 1 ? w / 2 : w * i / (labels.length - 1));
    double y(double v) => 4 + h - (v - lo) / (hi - lo) * h;
    final small = TextStyle(fontSize: 10, color: muted);
    for (var k = 0; k <= 3; k++) {
      final v = lo + (hi - lo) * k / 3;
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), Paint()..color = grid.withAlpha(120));
      final t = _tp(fmt(v), small, maxW: left - 4);
      t.paint(canvas, Offset(left - 4 - t.width, y(v) - 6));
    }
    final step = max(1, (labels.length / 8).ceil());
    for (var i = 0; i < labels.length; i++) {
      if (i % step != 0 && i != labels.length - 1) continue;
      final t = _tp(labels[i], small);
      t.paint(canvas, Offset(x(i) - t.width / 2, size.height - bottom + 2));
    }
    for (final l in lines) {
      final p = Path();
      var started = false;
      for (var i = 0; i < l.values.length && i < labels.length; i++) {
        final v = l.values[i];
        if (v == null || !v.isFinite) {
          started = false;
          continue;
        }
        if (started) {
          p.lineTo(x(i), y(v));
        } else {
          p.moveTo(x(i), y(v));
          started = true;
        }
        canvas.drawCircle(Offset(x(i), y(v)), 2.2, Paint()..color = l.color);
      }
      canvas.drawPath(
          p,
          Paint()
            ..color = l.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(covariant _LinesPainter old) => true;
}

// ---------------------------------------------------------------- Gruppierte Balken (ROE/ROA)

class GroupedBars extends StatelessWidget {
  final List<FigLine> series;
  final List<String> labels;
  final String Function(double) fmt;
  final double height;
  const GroupedBars({super.key, required this.series, required this.labels, required this.fmt, this.height = 150});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(
        builder: (context, c) => GestureDetector(
          onTapUp: (d) {
            if (labels.isEmpty) return;
            final i = (d.localPosition.dx / c.maxWidth * labels.length).floor().clamp(0, labels.length - 1);
            toast(context,
                '${labels[i]}: ${[for (final l in series) '${l.name} ${l.values.length > i && l.values[i] != null ? fmt(l.values[i]!) : '–'}'].join(' · ')}');
          },
          child: CustomPaint(
            size: Size(c.maxWidth, height),
            painter: _GroupPainter(series, labels, theme.colorScheme.onSurfaceVariant, theme.colorScheme.outlineVariant,
                FigPalette.of(context).loss),
          ),
        ),
      ),
      Wrap(spacing: 12, children: [
        for (final l in series)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, color: l.color),
            const SizedBox(width: 4),
            Text(l.name, style: theme.textTheme.bodySmall),
          ]),
      ]),
    ]);
  }
}

class _GroupPainter extends CustomPainter {
  final List<FigLine> series;
  final List<String> labels;
  final Color muted, grid, neg;
  _GroupPainter(this.series, this.labels, this.muted, this.grid, this.neg);

  @override
  void paint(Canvas canvas, Size size) {
    final vals = [for (final l in series) ...l.values.whereType<double>()].where((v) => v.isFinite).toList();
    if (vals.isEmpty || labels.isEmpty) return;
    final hi = max(0.0, vals.reduce(max)), lo = min(0.0, vals.reduce(min));
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    const bottom = 16.0;
    final h = size.height - bottom - 4;
    double y(double v) => 4 + h - (v - lo) / span * h;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()..color = grid);
    final slot = size.width / labels.length;
    final bw = slot * 0.7 / series.length;
    final step = max(1, (labels.length / 10).ceil());
    for (var i = 0; i < labels.length; i++) {
      for (var k = 0; k < series.length; k++) {
        final v = i < series[k].values.length ? series[k].values[i] : null;
        if (v == null || !v.isFinite) continue;
        final x = slot * i + slot * 0.15 + k * bw;
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTRB(x, min(y(v), y(0)), x + bw - 1.5, max(y(v), y(0)) + 0.5), const Radius.circular(2)),
            Paint()..color = v >= 0 ? series[k].color : neg);
      }
      if (i % step == 0 || i == labels.length - 1) {
        final t = _tp(labels[i], TextStyle(fontSize: 10, color: muted));
        t.paint(canvas, Offset(slot * i + slot / 2 - t.width / 2, size.height - bottom + 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GroupPainter old) => true;
}

// ---------------------------------------------------------------- Bilanzstruktur (B142)

class BalanceStack extends StatelessWidget {
  final BalanceSplit b;
  final String Function(double) fmt;
  const BalanceStack({super.key, required this.b, required this.fmt});

  @override
  Widget build(BuildContext context) {
    final pal = FigPalette.of(context);
    final theme = Theme.of(context);
    final aCols = [pal.revenue, Color.lerp(pal.revenue, Colors.black, 0.2)!, Color.lerp(pal.revenue, Colors.black, 0.38)!, theme.colorScheme.outline];
    final pCols = [pal.result2, pal.costs[1], pal.costs[0], pal.costs[3]];
    Widget column(String title, List<(String, double)> parts, List<Color> cols) {
      final total = parts.fold(0.0, (a, x) => a + x.$2);
      return Expanded(
        child: Column(children: [
          SizedBox(
            height: 190,
            child: Column(children: [
              for (var i = 0; i < parts.length; i++)
                Expanded(
                  flex: max(1, (parts[i].$2 / (total == 0 ? 1 : total) * 1000).round()),
                  child: GestureDetector(
                    onTap: () => toast(context, '${parts[i].$1}: ${fmt(parts[i].$2)} · ${_pc(parts[i].$2 / b.assets)}'),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      decoration: BoxDecoration(color: cols[i % cols.length], borderRadius: BorderRadius.circular(3)),
                      alignment: Alignment.center,
                      child: FittedBox(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text('${parts[i].$1} ${_pc(parts[i].$2 / b.assets)}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF0B1A2E))),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          Text(title, style: theme.textTheme.bodySmall),
        ]),
      );
    }

    return Row(children: [
      column('Aktiva', b.aktiva, aCols),
      const SizedBox(width: 16),
      column('Passiva', b.passiva, pCols),
    ]);
  }
}

// ---------------------------------------------------------------- Scores

class ScoreTile extends StatelessWidget {
  final String title;
  final String value;
  final String scale;
  final String verdict;
  final Color color;
  final List<ScoreCheck> checks;
  final String note;
  const ScoreTile(
      {super.key,
      required this.title,
      required this.value,
      this.scale = '',
      required this.verdict,
      required this.color,
      this.checks = const [],
      this.note = ''});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: checks.isEmpty && note.isEmpty
          ? null
          : () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text(title),
                  content: SizedBox(
                    width: 460,
                    child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final k in checks)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                                k.pass == null
                                    ? Icons.help_outline
                                    : k.pass!
                                        ? Icons.check_circle_outline
                                        : Icons.cancel_outlined,
                                color: k.pass == null ? null : (k.pass! ? Colors.green.shade500 : Colors.red.shade400)),
                            title: Text(k.label),
                            subtitle: Text(k.detail),
                          ),
                        if (note.isNotEmpty) Text(note, style: theme.textTheme.bodySmall),
                      ]),
                    ),
                  ),
                  actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen'))],
                ),
              ),
      child: Container(
        constraints: const BoxConstraints(minWidth: 180),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: theme.textTheme.labelMedium),
          Text.rich(TextSpan(children: [
            TextSpan(text: value, style: theme.textTheme.headlineSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
            if (scale.isNotEmpty) TextSpan(text: ' $scale', style: theme.textTheme.bodySmall),
          ])),
          Text(verdict, style: theme.textTheme.bodySmall),
          if (checks.isNotEmpty || note.isNotEmpty) Text('antippen: Einzelwerte', style: theme.textTheme.labelSmall),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Abschnitt (B137)

class FigureSection extends StatelessWidget {
  final String id;
  final int number;
  final List<Widget> children;
  const FigureSection({super.key, required this.id, required this.number, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, question) = figureSections[id]!;
    final collapsed = appStore.settings.figuresCollapsed.contains(id);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(height: 18),
      InkWell(
        onTap: () async {
          final s = appStore.settings.figuresCollapsed;
          collapsed ? s.remove(id) : s.add(id);
          await appStore.commit();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 20),
            Text('$number $title', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            Flexible(child: Text(question, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
          ]),
        ),
      ),
      if (!collapsed) ...[
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth < 600 ? 1 : (c.maxWidth < 1000 ? 2 : 3);
          final w = (c.maxWidth - 8 * (cols - 1)) / cols;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in children)
              SizedBox(width: k is FigWide ? c.maxWidth : w, child: k is FigWide ? k.child : k),
          ]);
        }),
      ],
    ]);
  }
}

/// Karte über die volle Breite (Fluss/Wasserfall).
class FigWide extends StatelessWidget {
  final Widget child;
  const FigWide(this.child, {super.key});
  @override
  Widget build(BuildContext context) => child;
}

/// Abschnitte ordnen (Einstellungen und Reiter Geschäftszahlen).
Future<void> editFigureOrder(BuildContext context) async {
  final order = normalizeSectionOrder(appStore.settings.figuresOrder);
  final r = await showDialog<List<String>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Abschnitte ordnen'),
        content: SizedBox(
          width: 380,
          height: 360,
          child: ReorderableListView(
            buildDefaultDragHandles: true,
            onReorder: (a, b) => set(() {
              if (b > a) b--;
              order.insert(b, order.removeAt(a));
            }),
            children: [
              for (final k in order)
                ListTile(
                  key: ValueKey(k),
                  leading: const Icon(Icons.drag_indicator),
                  title: Text(figureSections[k]!.$1),
                  subtitle: Text(figureSections[k]!.$2),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, figureSections.keys.toList()), child: const Text('Standard')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, order), child: const Text('Übernehmen')),
        ],
      ),
    ),
  );
  if (r == null) return;
  appStore.settings.figuresOrder = r;
  await appStore.commit();
}
