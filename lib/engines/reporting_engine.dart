// AME Reporting Engine — CSV, XLSX (minimal SpreadsheetML) and PDF bytes.
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class ReportTable {
  final String title;
  final List<String> headers;
  final List<List<Object?>> rows;
  const ReportTable(this.title, this.headers, this.rows);
}

class ReportingEngine {
  static String _csvCell(Object? v) {
    final s = v?.toString() ?? '';
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  /// RFC 4180 CSV with UTF-8 BOM so Excel opens Arabic correctly.
  static Uint8List csv(ReportTable t) {
    final b = StringBuffer();
    b.writeln(t.headers.map(_csvCell).join(','));
    for (final r in t.rows) {
      b.writeln(r.map(_csvCell).join(','));
    }
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(b.toString())]);
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _col(int i) {
    var n = i + 1;
    var s = '';
    while (n > 0) {
      final m = (n - 1) % 26;
      s = String.fromCharCode(65 + m) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  /// Minimal valid .xlsx (one sheet per table, inline strings, numbers as numbers).
  static Uint8List xlsx(List<ReportTable> tables) {
    final arc = Archive();
    void add(String name, String content) {
      final data = utf8.encode(content);
      arc.addFile(ArchiveFile(name, data.length, data));
    }

    final sheets = StringBuffer();
    final rels = StringBuffer();
    final ct = StringBuffer();
    for (var i = 0; i < tables.length; i++) {
      final t = tables[i];
      final rows = StringBuffer();
      final all = [t.headers.cast<Object?>(), ...t.rows];
      for (var r = 0; r < all.length; r++) {
        rows.write('<row r="${r + 1}">');
        for (var c = 0; c < all[r].length; c++) {
          final v = all[r][c];
          final ref = '${_col(c)}${r + 1}';
          if (v is num) {
            rows.write('<c r="$ref"><v>$v</v></c>');
          } else if (v != null) {
            rows.write('<c r="$ref" t="inlineStr"><is><t>${_esc(v.toString())}</t></is></c>');
          }
        }
        rows.write('</row>');
      }
      add('xl/worksheets/sheet${i + 1}.xml',
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetData>$rows</sheetData></worksheet>');
      final name = _esc(t.title.length > 31 ? t.title.substring(0, 31) : t.title);
      sheets.write('<sheet name="$name" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
      rels.write('<Relationship Id="rId${i + 1}" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
          'Target="worksheets/sheet${i + 1}.xml"/>');
      ct.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    }
    add('[Content_Types].xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '$ct</Types>');
    add('_rels/.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>');
    add('xl/workbook.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>$sheets</sheets></workbook>');
    add('xl/_rels/workbook.xml.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$rels</Relationships>');
    // Typed as nullable so this compiles with archive 3.x (List<int>?) and 4.x.
    final List<int>? out = ZipEncoder().encode(arc);
    return Uint8List.fromList(out ?? const <int>[]);
  }

  /// PDF report. [fontData] must contain Arabic glyphs (bundled DejaVuSans).
  static Future<Uint8List> pdf({
    required String title,
    required List<String> paragraphs,
    required List<ReportTable> tables,
    required ByteData fontData,
    required bool rtl,
    String disclaimer = '',
  }) async {
    final font = pw.Font.ttf(fontData);
    final doc = pw.Document();
    final dir = rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final style = pw.TextStyle(font: font, fontSize: 10);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: dir,
      theme: pw.ThemeData.withFont(base: font, bold: font),
      build: (ctx) => [
        pw.Header(level: 0, child: pw.Text(title, style: pw.TextStyle(font: font, fontSize: 18))),
        for (final p in paragraphs) pw.Paragraph(text: p, style: style),
        for (final t in tables) ...[
          pw.SizedBox(height: 8),
          pw.Text(t.title, style: pw.TextStyle(font: font, fontSize: 13)),
          pw.TableHelper.fromTextArray(
            headers: t.headers,
            data: t.rows.map((r) => r.map((c) => c?.toString() ?? '').toList()).toList(),
            cellStyle: style,
            headerStyle: pw.TextStyle(font: font, fontSize: 10),
            cellAlignment: rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
          ),
        ],
        if (disclaimer.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text(disclaimer, style: pw.TextStyle(font: font, fontSize: 8)),
        ],
      ],
    ));
    return doc.save();
  }
}
