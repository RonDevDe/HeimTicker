// PDF-Ausgabe der Berichte (A4 hoch, Kopf mit Logo, Seitenzahlen, Erstellungsdatum). Ab 0.5.1.

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/models.dart';
import '../core/report_doc.dart';

const _green = PdfColor.fromInt(0xFF0B6B2F);
const _red = PdfColor.fromInt(0xFFA3161B);
const _ink = PdfColor.fromInt(0xFF1A1D21);
const _muted = PdfColor.fromInt(0xFF7A8088);
const _line = PdfColor.fromInt(0xFFDADDE1);
const _head = PdfColor.fromInt(0xFF0F2B4C);
const _band = PdfColor.fromInt(0xFFF2F4F7);

PdfColor _tone(bool? up, {bool muted = false}) => muted ? _muted : (up == null ? _ink : (up ? _green : _red));

Future<Uint8List> reportPdf(ReportDoc d) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/LiberationSans-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/LiberationSans-Bold.ttf'));
  final logo = pw.MemoryImage((await rootBundle.load('assets/branding/hometicker_icon.png')).buffer.asUint8List());
  final now = DateTime.now();
  final created = '${deDay(now)} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  final doc = pw.Document(
    title: d.title,
    author: 'HeimTicker',
    creator: 'HeimTicker',
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  const small = pw.TextStyle(fontSize: 7.5, color: _muted);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 30),
    header: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 6),
      margin: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.7))),
      child: pw.Row(children: [
        pw.Image(logo, width: 16, height: 16),
        pw.SizedBox(width: 6),
        pw.Text('HeimTicker · Berichte', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _head)),
        pw.Spacer(),
        pw.Text('erstellt $created', style: small),
      ]),
    ),
    footer: (ctx) => pw.Row(children: [
      pw.Text(d.title, style: small),
      pw.Spacer(),
      pw.Text('Seite ${ctx.pageNumber} von ${ctx.pagesCount}', style: small),
    ]),
    build: (ctx) => [
      pw.Text(d.title, style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: _head)),
      pw.SizedBox(height: 2),
      pw.Text(d.subtitle, style: const pw.TextStyle(fontSize: 9, color: _muted)),
      pw.SizedBox(height: 10),
      for (final s in d.sections) ..._section(s),
      pw.SizedBox(height: 8),
      pw.Text('Mechanische Auswertung deiner Buchungen und Kurse – keine Steuer- oder Anlageberatung.', style: small),
    ],
  ));
  return doc.save();
}

List<pw.Widget> _section(ReportSection s) {
  final out = <pw.Widget>[
    pw.Container(
      margin: const pw.EdgeInsets.only(top: 10, bottom: 6),
      child: pw.Text(s.heading, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _head)),
    ),
  ];
  if (s.kpis.isNotEmpty) {
    out.add(pw.Wrap(spacing: 8, runSpacing: 8, children: [
      for (final k in s.kpis)
        pw.Container(
          width: 120,
          padding: const pw.EdgeInsets.all(7),
          decoration: pw.BoxDecoration(color: _band, borderRadius: pw.BorderRadius.circular(4)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(k.label, style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
            pw.SizedBox(height: 2),
            pw.Text(k.value, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _tone(k.up))),
            if (k.hint.isNotEmpty) pw.Text(k.hint, style: const pw.TextStyle(fontSize: 7, color: _muted)),
          ]),
        ),
    ]));
  }
  final t = s.table;
  if (t != null) {
    if (t.rows.isEmpty) {
      out.add(pw.Text('keine Einträge', style: const pw.TextStyle(fontSize: 8.5, color: _muted)));
    } else {
      pw.Widget cell(Cell c, int col, {bool head = false, bool foot = false}) {
        final right = t.numeric.contains(col);
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
          child: pw.Column(crossAxisAlignment: right ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start, children: [
            pw.Text(c.text,
                textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
                style: pw.TextStyle(
                    fontSize: head ? 7.5 : 8.2,
                    fontWeight: head || foot ? pw.FontWeight.bold : pw.FontWeight.normal,
                    color: head ? _muted : _tone(c.up, muted: c.muted))),
            if (c.sub.isNotEmpty)
              pw.Text(c.sub,
                  textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
                  style: pw.TextStyle(fontSize: 6.8, color: c.up != null && right ? _tone(c.up, muted: c.muted) : _muted)),
          ]),
        );
      }

      out.add(pw.Table(
        columnWidths: {for (var i = 0; i < t.headers.length; i++) i: pw.FlexColumnWidth(t.flex[i] ?? 1.3)},
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.4)),
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _ink, width: 0.6))),
            children: [for (var i = 0; i < t.headers.length; i++) cell(Cell(t.headers[i]), i, head: true)],
          ),
          for (final r in t.rows) pw.TableRow(children: [for (var i = 0; i < r.length; i++) cell(r[i], i)]),
          if (t.footer != null)
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _band),
              children: [for (var i = 0; i < t.footer!.length; i++) cell(t.footer![i], i, foot: true)],
            ),
        ],
      ));
    }
  }
  if (s.bars.length >= 2) {
    final maxAbs = s.bars.map((b) => b.value.abs()).fold<double>(1, (a, b) => b > a ? b : a);
    final anyNeg = s.bars.any((b) => b.value < 0);
    const half = 150.0;
    out.add(pw.SizedBox(height: 8));
    for (final b in s.bars) {
      final w = (b.value.abs() / maxAbs * half).clamp(1.0, half).toDouble();
      final bar = pw.Container(width: w, height: 8, color: b.value >= 0 ? _green : _red);
      out.add(pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(children: [
          pw.SizedBox(width: 120, child: pw.Text(b.label, style: const pw.TextStyle(fontSize: 7.5), maxLines: 1)),
          if (anyNeg)
            pw.SizedBox(width: half, child: pw.Align(alignment: pw.Alignment.centerRight, child: b.value < 0 ? bar : pw.SizedBox())),
          pw.Container(width: 0.6, height: 10, color: _muted),
          pw.SizedBox(width: half, child: pw.Align(alignment: pw.Alignment.centerLeft, child: b.value >= 0 ? bar : pw.SizedBox())),
          pw.SizedBox(width: 6),
          pw.Text('${b.value < 0 ? '−' : '+'}${fmtNum(b.value.abs(), digits: 0)} €',
              style: pw.TextStyle(fontSize: 7.5, color: _tone(b.value >= 0))),
        ]),
      ));
    }
  }
  for (final n in s.notes) {
    out.add(pw.Padding(
      padding: const pw.EdgeInsets.only(top: 4),
      child: pw.Text(n, style: const pw.TextStyle(fontSize: 7.8, color: _muted)),
    ));
  }
  return out;
}
