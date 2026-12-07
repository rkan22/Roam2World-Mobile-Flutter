import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/reports/report_exports.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('CSV preserves UTF-8, quotes and numeric negative amounts', () {
    final result = utf8.decode(ReportExports.csv([
      ['Name', 'Amount'],
      ['Türkiye, "test"', -12.5],
      [' =SUM(A1:A2)', 0],
    ]));
    expect(result, contains('"Türkiye, ""test""",-12.5'));
    expect(result, contains('"\' =SUM(A1:A2)",0'));
  });

  test('PDF preserves Turkish Unicode and emits a PDF document', () async {
    expect(ReportExports.pdfText('Türkiye – Şişli'), 'Türkiye – Şişli');
    final bytes = await ReportExports.summaryPdf(
      period: 'Aralık – Türkiye',
      summary: ['İ ı Ş ş Ğ ğ Ç ç Ö ö Ü ü', '₺ 12.50', '€ 9.00'],
      sections: {'İşlemler': ['Ödeme – Şişli']},
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(100));
  });
}
