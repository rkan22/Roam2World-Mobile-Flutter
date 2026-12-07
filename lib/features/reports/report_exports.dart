import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class ReportExports {
  static String csvCell(Object? value) {
    if (value is num) return value.toString();
    var text = value?.toString() ?? '';
    if (RegExp(r'^[\s]*[=+@-]|^[\t\r\n]').hasMatch(text)) {
      text = "'$text";
    }
    return '"${text.replaceAll('"', '""')}"';
  }

  static Uint8List csv(List<List<Object?>> rows) => Uint8List.fromList(
    utf8.encode('\uFEFF${rows.map((row) => row.map(csvCell).join(',')).join('\r\n')}'),
  );

  // Standard PDF fonts are available offline. Preserve full Unicode in CSV.
  static String pdfText(Object? value) {
    const replacements = {
      'İ': 'I', 'ı': 'i', 'Ş': 'S', 'ş': 's', 'Ğ': 'G', 'ğ': 'g',
      'Ç': 'C', 'ç': 'c', 'Ö': 'O', 'ö': 'o', 'Ü': 'U', 'ü': 'u',
      '–': '-', '—': '-', '’': "'", '‘': "'", '“': '"', '”': '"',
      '€': 'EUR', '£': 'GBP', '₺': 'TRY',
    };
    var text = value?.toString() ?? '';
    replacements.forEach((key, replacement) {
      text = text.replaceAll(key, replacement);
    });
    return text.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
  }

  static Future<Uint8List> summaryPdf({
    required String period,
    required List<String> summary,
    required Map<String, List<String>> sections,
  }) async {
    final document = pw.Document();
    final rows = <pw.Widget>[];
    for (final entry in sections.entries) {
      rows.add(pw.Header(level: 1, text: pdfText(entry.key)));
      for (final line in entry.value) {
        rows.add(pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Text(pdfText(line), style: const pw.TextStyle(fontSize: 10)),
        ));
      }
    }
    document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      maxPages: 100,
      header: (_) => pw.Text('ROAM2WORLD | PARTNER REPORT',
        style: pw.TextStyle(fontSize: 10, color: PdfColors.blue800)),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('${context.pageNumber} / ${context.pagesCount}'),
      ),
      build: (_) => [
        pw.SizedBox(height: 16),
        pw.Text('Business report', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
        pw.Text(pdfText(period)),
        pw.SizedBox(height: 12),
        for (final line in summary) pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Text(pdfText(line)),
        ),
        ...rows,
      ],
    ));
    return document.save();
  }
}
