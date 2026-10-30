/// A tiny OOXML spreadsheet writer: enough of the format to emit a genuine
/// `.xlsx` that Excel, LibreOffice, Numbers and Google Sheets all open.
/// Ported 1:1 from the web app's `xlsx.ts`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'zip.dart';

enum CellKind { text, number, money, date, blank }

class Cell {
  const Cell._(this.kind, {this.text = '', this.number = 0, this.bold = false});

  final CellKind kind;
  final String text;
  final num number;
  final bool bold;
}

Cell text(String value, [bool bold = false]) => Cell._(CellKind.text, text: value, bold: bold);

/// Rupees, not paise: Excel should hold the amount it displays.
Cell money(num rupees, [bool bold = false]) =>
    Cell._(CellKind.money, number: rupees, bold: bold);
Cell count(num value, [bool bold = false]) =>
    Cell._(CellKind.number, number: value, bold: bold);

/// A "YYYY-MM-DD" calendar day.
Cell day(String value) => Cell._(CellKind.date, text: value);
Cell blank() => const Cell._(CellKind.blank);

class Sheet {
  const Sheet({required this.name, this.columns = const [], required this.rows});
  final String name;

  /// Column widths in characters.
  final List<num> columns;
  final List<List<Cell>> rows;
}

const _plain = 0, _header = 1, _money = 2, _date = 3, _bold = 4, _boldMoney = 5;

String _escapeXml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    // Control characters are illegal in XML 1.0.
    .replaceAll(RegExp(r'[\u0000-\u0008\u000b\u000c\u000e-\u001f]'), '');

/// Sheet names may not carry : \ / ? * [ ] and cap at 31 characters.
String _safeSheetName(String name, int index) {
  var cleaned = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  if (cleaned.length > 31) cleaned = cleaned.substring(0, 31);
  return cleaned.isEmpty ? 'Sheet${index + 1}' : cleaned;
}

/// 0 -> "A", 25 -> "Z", 26 -> "AA"
String columnName(int index) {
  var name = '';
  var n = index;
  while (n >= 0) {
    name = String.fromCharCode(65 + (n % 26)) + name;
    n = (n ~/ 26) - 1;
  }
  return name;
}

/// Excel counts days from 1899-12-30.
int excelSerial(String dateISO) {
  final parts = dateISO.split('-').map(int.tryParse).toList();
  if (parts.length != 3 || parts.any((p) => p == null || p == 0)) return 0;
  final d = DateTime.utc(parts[0]!, parts[1]!, parts[2]!);
  return d.difference(DateTime.utc(1899, 12, 30)).inDays;
}

String _num(num v) {
  if (v is int || v == v.roundToDouble()) return v.round().toString();
  return v.toString();
}

String _cellXml(Cell cell, String ref) {
  switch (cell.kind) {
    case CellKind.blank:
      return '';
    case CellKind.text:
      return '<c r="$ref" s="${cell.bold ? _bold : _plain}" t="inlineStr"><is><t xml:space="preserve">${_escapeXml(cell.text)}</t></is></c>';
    case CellKind.number:
      return '<c r="$ref" s="${cell.bold ? _bold : _plain}"><v>${_num(cell.number)}</v></c>';
    case CellKind.money:
      return '<c r="$ref" s="${cell.bold ? _boldMoney : _money}"><v>${_num(cell.number)}</v></c>';
    case CellKind.date:
      return '<c r="$ref" s="$_date"><v>${excelSerial(cell.text)}</v></c>';
  }
}

/// Row one is the header: it always takes the filled indigo treatment.
String _rowXml(List<Cell> cells, int rowNumber, bool isHeader) {
  final body = StringBuffer();
  for (var column = 0; column < cells.length; column++) {
    final cell = cells[column];
    final ref = '${columnName(column)}$rowNumber';
    if (!isHeader) {
      body.write(_cellXml(cell, ref));
    } else {
      final label = cell.kind == CellKind.text ? cell.text : '';
      body.write(
          '<c r="$ref" s="$_header" t="inlineStr"><is><t xml:space="preserve">${_escapeXml(label)}</t></is></c>');
    }
  }
  return '<row r="$rowNumber">$body</row>';
}

String _sheetXml(Sheet sheet) {
  final cols = sheet.columns.isNotEmpty
      ? '<cols>${[
          for (var i = 0; i < sheet.columns.length; i++)
            '<col min="${i + 1}" max="${i + 1}" width="${sheet.columns[i]}" customWidth="1"/>'
        ].join()}</cols>'
      : '';
  final rows = [
    for (var i = 0; i < sheet.rows.length; i++) _rowXml(sheet.rows[i], i + 1, i == 0)
  ].join();
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="15"/>$cols<sheetData>$rows</sheetData></worksheet>';
}

const String _stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="2"><numFmt numFmtId="164" formatCode="&quot;₹&quot;#,##0.00"/><numFmt numFmtId="165" formatCode="dd\\ mmm\\ yyyy"/></numFmts><fonts count="3"><font><sz val="11"/><color theme="1"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font><font><b/><sz val="11"/><color theme="1"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF4F46E5"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="6"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center"/></xf><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="164" fontId="2" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';

const String _rootRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';

Uint8List buildWorkbook(List<Sheet> sheets) {
  final named = [
    for (var i = 0; i < sheets.length; i++)
      Sheet(name: _safeSheetName(sheets[i].name, i), columns: sheets[i].columns, rows: sheets[i].rows)
  ];
  ZipEntry part(String name, String xml) =>
      ZipEntry(name, Uint8List.fromList(utf8.encode(xml)));

  final contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${[
    for (var i = 0; i < named.length; i++)
      '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
  ].join()}</Types>';

  final workbook = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>${[
    for (var i = 0; i < named.length; i++)
      '<sheet name="${_escapeXml(named[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'
  ].join()}</sheets></workbook>';

  // The styles part takes the relationship id after the last sheet.
  final workbookRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${[
    for (var i = 0; i < named.length; i++)
      '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>'
  ].join()}<Relationship Id="rId${named.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>';

  return zipSync([
    part('[Content_Types].xml', contentTypes),
    part('_rels/.rels', _rootRelsXml),
    part('xl/workbook.xml', workbook),
    part('xl/_rels/workbook.xml.rels', workbookRels),
    part('xl/styles.xml', _stylesXml),
    for (var i = 0; i < named.length; i++)
      part('xl/worksheets/sheet${i + 1}.xml', _sheetXml(named[i])),
  ]);
}

const String xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
