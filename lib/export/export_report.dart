/// Turns a [Report] into something a roommate can keep: a laid-out PDF
/// statement or an Excel workbook. Both read from the same [Report], so the
/// two files and the screen can never disagree about a number.
library;


import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/reports.dart';
import 'xlsx.dart' as x;

enum ExportFormat { pdf, xlsx }

class ReportMeta {
  const ReportMeta({required this.householdName, required this.generatedAt});
  final String householdName;

  /// When the export was taken, for the "Generated on" line.
  final DateTime generatedAt;
}

double _rupees(int paise) => paise / 100;

/* ------------------------------------------------------------------ PDF -- */

const PdfColor _ink = PdfColor(0.06, 0.09, 0.16); // slate-900
const PdfColor _muted = PdfColor(0.39, 0.45, 0.55); // slate-500
const PdfColor _rule = PdfColor(0.89, 0.91, 0.94); // slate-200
const PdfColor _accent = PdfColor(0.31, 0.27, 0.9); // indigo-600
const PdfColor _accentTint = PdfColor(0.93, 0.93, 1); // indigo-50

/// The built-in PDF fonts have no rupee sign, so — exactly like the web
/// version — `₹` is written as "Rs." rather than silently dropped.
/// The fonts are also single-byte (Latin-1), so anything outside it becomes
/// its nearest readable stand-in.
String _w(String value) {
  final replaced = value
      .replaceAll(RegExp(r'₹\s?'), 'Rs. ')
      .replaceAll(RegExp('[\u2013\u2014]'), '-')
      .replaceAll(RegExp('[\u2018\u2019]'), "'")
      .replaceAll(RegExp('[\u201C\u201D]'), '"')
      .replaceAll('\u2026', '...');
  return String.fromCharCodes(replaced.runes.map((r) => r > 255 ? 0x3F : r));
}

String _money(int paise) => _w(formatPaise(paise));

pw.TextStyle _style(double size, {bool bold = false, PdfColor color = _ink}) =>
    pw.TextStyle(
      fontSize: size,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
    );

pw.Widget _label(String t, {pw.TextAlign align = pw.TextAlign.left}) =>
    pw.Text(t, style: _style(7.5, color: _muted), textAlign: align);

pw.Widget _hairline({PdfColor color = _rule, double width = 0.5}) =>
    pw.Container(height: width, color: color);

Future<Uint8List> buildReportPdf(Report report, ReportMeta meta) async {
  final doc = pw.Document(
    title: _w('RoomieHisab expenses · ${describeRange(report.range)}'),
    author: 'RoomieHisab',
  );

  final roommates = report.breakdown.where((p) => p.active).length;
  final tiles = [
    ('Total spent', _money(report.totalPaise)),
    ('Entries', '${report.count}'),
    ('Roommates', '$roommates'),
  ];

  pw.Widget banner() => pw.Container(
        color: _accent,
        padding: const pw.EdgeInsets.fromLTRB(42, 22, 42, 18),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('RoomieHisab',
                      style: _style(19, bold: true, color: PdfColors.white)),
                  pw.SizedBox(height: 4),
                  pw.Text(_w(meta.householdName),
                      style: _style(10, color: PdfColors.white)),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('Expense report',
                    style: _style(12, bold: true, color: PdfColors.white)),
                pw.SizedBox(height: 4),
                pw.Text(_w(describeRange(report.range)),
                    style: _style(10, color: PdfColors.white)),
                pw.SizedBox(height: 2),
                pw.Text(_w(report.scope),
                    style: _style(10, color: PdfColors.white)),
              ],
            ),
          ],
        ),
      );

  pw.Widget summary() => pw.Row(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Container(
                color: _accentTint,
                padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _label(tiles[i].$1.toUpperCase()),
                    pw.SizedBox(height: 6),
                    pw.Text(tiles[i].$2, style: _style(14, bold: true)),
                  ],
                ),
              ),
            ),
          ],
        ],
      );

  pw.Widget heading(String t) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.SizedBox(height: 22),
          pw.Text(_w(t), style: _style(12, bold: true)),
          pw.SizedBox(height: 6),
          _hairline(),
          pw.SizedBox(height: 10),
        ],
      );

  pw.Widget breakdownTable() => pw.Table(
        columnWidths: const {
          0: pw.FlexColumnWidth(5),
          1: pw.FlexColumnWidth(1.4),
          2: pw.FlexColumnWidth(1.6),
          3: pw.FlexColumnWidth(2.2),
        },
        border: pw.TableBorder(
          horizontalInside: const pw.BorderSide(color: _rule, width: 0.5),
          bottom: const pw.BorderSide(color: _rule, width: 0.5),
        ),
        children: [
          pw.TableRow(
            repeat: true,
            children: [
              _label('ROOMMATE'),
              _label('ENTRIES', align: pw.TextAlign.right),
              _label('SHARE', align: pw.TextAlign.right),
              _label('PAID', align: pw.TextAlign.right),
            ]
                .map((w) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 6), child: w))
                .toList(),
          ),
          for (final person in report.breakdown)
            pw.TableRow(
              children: [
                pw.Text(
                    _w(person.active
                        ? person.name
                        : '${person.name} (left the flat)'),
                    style: _style(9.5)),
                pw.Text('${person.count}',
                    style: _style(9.5, color: _muted),
                    textAlign: pw.TextAlign.right),
                pw.Text('${person.percent.toStringAsFixed(1)}%',
                    style: _style(9.5, color: _muted),
                    textAlign: pw.TextAlign.right),
                pw.Text(_money(person.paidPaise),
                    style: _style(9.5, bold: true),
                    textAlign: pw.TextAlign.right),
              ]
                  .map((w) => pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 5),
                      child: w))
                  .toList(),
            ),
        ],
      );

  pw.Widget expenseTable() => pw.Table(
        columnWidths: const {
          0: pw.FixedColumnWidth(78),
          1: pw.FlexColumnWidth(4),
          2: pw.FlexColumnWidth(2.2),
          3: pw.FlexColumnWidth(1.8),
        },
        border: pw.TableBorder(
          horizontalInside: const pw.BorderSide(color: _rule, width: 0.5),
          bottom: const pw.BorderSide(color: _rule, width: 0.5),
        ),
        children: [
          pw.TableRow(
            repeat: true,
            children: [
              _label('DATE'),
              _label('DESCRIPTION'),
              _label('PAID BY'),
              _label('AMOUNT', align: pw.TextAlign.right),
            ]
                .map((w) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 6), child: w))
                .toList(),
          ),
          for (final row in report.rows)
            pw.TableRow(
              verticalAlignment: pw.TableCellVerticalAlignment.top,
              children: [
                pw.Text(_w(formatDateISO(row.dateISO)),
                    style: _style(9, color: _muted)),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(_w(row.description), style: _style(9.5)),
                    if (row.notes.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 2),
                        child: pw.Text(_w(row.notes),
                            style: _style(8, color: _muted)),
                      ),
                  ],
                ),
                pw.Text(_w(row.payerName), style: _style(9.5)),
                pw.Text(_money(row.amountPaise),
                    style: _style(9.5, bold: true),
                    textAlign: pw.TextAlign.right),
              ]
                  .map((w) => pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          vertical: 5, horizontal: 2),
                      child: w))
                  .toList(),
            ),
        ],
      );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(42, 0, 42, 28),
      header: (context) =>
          context.pageNumber == 1 ? pw.SizedBox() : pw.SizedBox(height: 28),
      footer: (context) => pw.Column(
        children: [
          _hairline(),
          pw.SizedBox(height: 8),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                _w('Generated on ${formatDateISO(todayISO(meta.generatedAt))} · RoomieHisab'),
                style: _style(8, color: _muted),
              ),
              pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
                  style: _style(8, color: _muted)),
            ],
          ),
        ],
      ),
      build: (context) => [
        banner(),
        pw.SizedBox(height: 22),
        summary(),
        if (report.breakdown.isNotEmpty) ...[
          heading('Who spent what'),
          breakdownTable(),
        ],
        heading('Expenses (${report.count})'),
        if (report.rows.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: pw.Text('No expenses were logged in this period.',
                style: _style(10, color: _muted)),
          )
        else ...[
          expenseTable(),
          pw.SizedBox(height: 14),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.end,
            children: [
              pw.Text('Total', style: _style(11, bold: true)),
              pw.SizedBox(width: 40),
              pw.Text(_money(report.totalPaise), style: _style(12, bold: true)),
            ],
          ),
        ],
      ],
    ),
  );

  return doc.save();
}

/* ---------------------------------------------------------------- Excel -- */

Uint8List buildReportWorkbook(Report report, ReportMeta meta) {
  final expenses = x.Sheet(
    name: 'Expenses',
    columns: const [14, 38, 20, 34, 14],
    rows: [
      [
        x.text('Date'),
        x.text('Description'),
        x.text('Paid by'),
        x.text('Notes'),
        x.text('Amount (INR)')
      ],
      for (final row in report.rows)
        [
          x.day(row.dateISO),
          x.text(row.description),
          x.text(row.payerName),
          x.text(row.notes),
          x.money(_rupees(row.amountPaise)),
        ],
      [],
      [
        x.text('', true),
        x.text('', true),
        x.text('', true),
        x.text('Total', true),
        x.money(_rupees(report.totalPaise), true),
      ],
    ],
  );

  final breakdown = x.Sheet(
    name: 'By roommate',
    columns: const [28, 12, 16, 14],
    rows: [
      [
        x.text('Roommate'),
        x.text('Entries'),
        x.text('Paid (INR)'),
        x.text('Share of total')
      ],
      for (final person in report.breakdown)
        [
          x.text(
              person.active ? person.name : '${person.name} (left the flat)'),
          x.count(person.count),
          x.money(_rupees(person.paidPaise)),
          x.text('${person.percent.toStringAsFixed(1)}%'),
        ],
    ],
  );

  final about = x.Sheet(
    name: 'Report',
    columns: const [22, 42],
    rows: [
      [x.text('Field'), x.text('Value')],
      [x.text('Flat'), x.text(meta.householdName)],
      [x.text('Period'), x.text(describeRange(report.range))],
      [x.text('Scope'), x.text(report.scope)],
      [x.text('Entries'), x.count(report.count)],
      [x.text('Total (INR)'), x.money(_rupees(report.totalPaise))],
      [x.text('Generated on'), x.day(todayISO(meta.generatedAt))],
    ],
  );

  return x.buildWorkbook([expenses, breakdown, about]);
}

/* ------------------------------------------------------------- Download -- */

const String pdfMime = 'application/pdf';

class BuiltFile {
  const BuiltFile(this.bytes, this.mime);
  final Uint8List bytes;
  final String mime;
}

Future<BuiltFile> buildReportFile(
    ExportFormat format, Report report, ReportMeta meta) async {
  return format == ExportFormat.pdf
      ? BuiltFile(await buildReportPdf(report, meta), pdfMime)
      : BuiltFile(buildReportWorkbook(report, meta), x.xlsxMime);
}

const _downloads = MethodChannel('roomiehisab/downloads');

/// Saves the file straight into the phone's public Downloads folder (no share
/// sheet) and returns its content uri, which [openSavedFile] can open.
Future<String> saveFile(Uint8List bytes, String filename, String mime) async {
  final uri = await _downloads.invokeMethod<String>(
    'save',
    {'bytes': bytes, 'name': filename, 'mime': mime},
  );
  if (uri == null) throw StateError('The file could not be saved.');
  return uri;
}

/// Opens a saved export in whatever app handles it. False when none does.
Future<bool> openSavedFile(String uri, String mime) async {
  return await _downloads
          .invokeMethod<bool>('open', {'uri': uri, 'mime': mime}) ??
      false;
}
