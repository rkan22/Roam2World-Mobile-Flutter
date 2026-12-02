import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/llamaya/llamaya_line.dart';
import 'package:roam2world_mobile_flutter/features/llamaya/llamaya_lines_repository.dart';

Map<String, dynamic> row({
  String brand = 'Llamaya',
  String type = 'esim',
  bool pending = false,
  String reference = 'TEST-001',
}) => {
  'reference': reference,
  'financial_order_id': 100,
  'display_brand': brand,
  'package_name': 'Llamaya 25GB',
  'sim_type': type,
  'bundle_pending': pending,
  'bundle_status': pending ? 'not_verified' : 'completed',
};

Map<String, dynamic> qr() => {
  'available': true,
  'status': 'completed',
  'source': 'stored_original_activation',
  'new_qr_issued': false,
  'activation_code': r'LPA:1$test.example.com$TEST',
};

void main() {
  test('completed eSIM allows usage and QR', () {
    final line = LlamayaLine.fromJson(row())!;

    expect(line.canCheckUsage, isTrue);
    expect(line.canReadQr, isTrue);
  });

  test('physical SIM never exposes installation QR', () {
    final line = LlamayaLine.fromJson(row(type: 'sim'))!;

    expect(line.isPhysicalSim, isTrue);
    expect(line.canCheckUsage, isTrue);
    expect(line.canReadQr, isFalse);
  });

  test('held bundle blocks QR and usage', () {
    final line = LlamayaLine.fromJson(row(pending: true))!;

    expect(line.canCheckUsage, isFalse);
    expect(line.canReadQr, isFalse);
  });

  test('unknown bundle state remains blocked', () {
    final data = row()..remove('bundle_status');

    expect(LlamayaLine.fromJson(data)!.bundlePending, isTrue);
  });

  test('Movistar is excluded', () {
    expect(LlamayaLine.fromJson(row(brand: 'Movistar')), isNull);
  });

  test('invalid reference is excluded', () {
    expect(LlamayaLine.fromJson(row(reference: '../invalid')), isNull);
  });

  test('duplicate lines are removed', () {
    final page = LlamayaLinePage.fromResponse({
      'data': [row(), row()],
      'total': 2,
      'page': 1,
      'limit': 50,
    });

    expect(page.lines.length, 1);
  });

  test('pagination uses server total', () {
    final page = LlamayaLinePage.fromResponse({
      'data': [row()],
      'total': 150,
      'page': 1,
      'limit': 50,
    });

    expect(page.hasMore, isTrue);
  });

  test('original installation QR is accepted', () {
    expect(
      LlamayaLinesRepository.parseInstallationQr(qr()),
      r'LPA:1$test.example.com$TEST',
    );
  });

  test('unavailable QR is rejected', () {
    final data = qr()..['available'] = false;

    expect(
      () => LlamayaLinesRepository.parseInstallationQr(data),
      throwsStateError,
    );
  });

  test('newly issued QR is rejected', () {
    final data = qr()..['new_qr_issued'] = true;

    expect(
      () => LlamayaLinesRepository.parseInstallationQr(data),
      throwsStateError,
    );
  });

  test('invalid activation code is rejected', () {
    final data = qr()..['activation_code'] = 'INVALID';

    expect(
      () => LlamayaLinesRepository.parseInstallationQr(data),
      throwsStateError,
    );
  });
}
