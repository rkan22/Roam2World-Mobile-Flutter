import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/pluscell/pluscell_operations.dart';

Map<String, dynamic> order() => {
  'success': true,
  'provider': 'tsim',
  'read_only': true,
  'operation': 'esim',
  'financial_order_id': 1100,
  'order_status': 'completed',
  'supplier_status': 'success',
  'financial_status': 'fully_posted',
  'unlock_allowed': true,
  'delivery_verified': true,
  'esim_id': 900,
  'activation_code': r'LPA:1$test.invalid$test',
};

void main() {
  bool close(Map<String, dynamic> data) =>
      PluscellOperations.canClose(PluscellOperation.esim, data);

  test('verified eSIM can close', () {
    expect(close(order()), isTrue);
  });

  final invalid = <String, dynamic>{
    'success': false,
    'provider': 'other',
    'read_only': false,
    'operation': 'ota',
    'financial_order_id': 0,
    'order_status': 'processing',
    'supplier_status': 'pending',
    'financial_status': 'needs_reconciliation',
    'unlock_allowed': false,
    'delivery_verified': false,
    'esim_id': null,
    'activation_code': 'unverified',
  };

  for (final entry in invalid.entries) {
    test('${entry.key} mismatch blocks delivery', () {
      expect(close(order()..[entry.key] = entry.value), isFalse);
    });
  }

  test('verified renewal does not require new QR', () {
    final data = order()
      ..['operation'] = 'renewal'
      ..remove('activation_code')
      ..remove('delivery_verified');

    expect(
      PluscellOperations.canClose(PluscellOperation.renewal, data),
      isTrue,
    );
  });

  test('verified OTA does not require eSIM QR', () {
    final data = order()
      ..['operation'] = 'ota'
      ..remove('activation_code')
      ..remove('delivery_verified');

    expect(PluscellOperations.canClose(PluscellOperation.ota, data), isTrue);
  });

  test('USD cent precision', () {
    expect(PluscellOperations.cents('12.50'), 1250);
    expect(PluscellOperations.cents('12.5'), 1250);
    expect(PluscellOperations.cents('12'), 1200);
  });

  test('invalid USD amounts rejected', () {
    for (final value in ['0', '-1', 'NaN', '1.001', 'Infinity']) {
      expect(() => PluscellOperations.cents(value), throwsStateError);
    }
  });

  test('live payment disabled by default', () {
    expect(PluscellOperations.paymentEnabled, isFalse);
  });
}
