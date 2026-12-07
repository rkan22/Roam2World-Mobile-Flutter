import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/reports/report_exports.dart';

void main() {
  test('CSV preserves UTF-8, quotes and numeric negative amounts', () {
    final result = utf8.decode(ReportExports.csv([
      ['Name', 'Amount'],
      ['Türkiye, "test"', -12.5],
      [' =SUM(A1:A2)', 0],
    ]));
    expect(result, contains('"Türkiye, ""test""",-12.5'));
    expect(result, contains('"\' =SUM(A1:A2)",0'));
  });

  test('PDF supports Turkish transliteration and emits a PDF document', () async {
    expect(ReportExports.pdfText('Türkiye – Şişli'), 'Turkiye - Sisli');
    final bytes = await ReportExports.summaryPdf(
      period: 'Last 30 days',
      summary: ['USD 12.50', 'EUR 9.00'],
      sections: {'Wallet': ['No movements']},
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(100));
  });
}
