import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/movistar/movistar_pending_order.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_recovery.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_qr_repository.dart';

const pending = MovistarPendingOrder(
  reference: 'movistar-mobile-test001',
  packageId: 'MOVISTAR-UNL-SPAIN-28D',
  clientId: 219,
  amountUsd: '19.80',
);

const order = MovistarRecovery(
  state: 'delivered',
  intentId: 7,
  executionExists: true,
  qrReady: true,
  executionId: 8,
  orderId: 9,
);

Map<String, dynamic> response() => {
  'provider': 'movistar_api',
  'execution_id': 8,
  'order_id': 9,
  'client_id': 219,
  'package_id': pending.packageId,
  'client_reference': pending.reference,
  'state': 'delivered',
  'qr_ready': true,
  'source': 'stored_original_activation',
  'new_qr_issued': false,
  'wallet_charged': false,
  'read_only': true,
  'activation_code': r'LPA:1$test.example$TEST-CODE',
};

String parse(dynamic data) =>
    MovistarQrRepository.parseQr(data, pending: pending, order: order);

void main() {
  test('original delivered QR accepted', () {
    expect(parse(response()), r'LPA:1$test.example$TEST-CODE');
  });

  final invalidFields = <String, dynamic>{
    'provider': 'other',
    'execution_id': 99,
    'order_id': 100,
    'client_id': 220,
    'package_id': 'OTHER',
    'client_reference': 'other-reference',
    'state': 'uncertain',
    'qr_ready': false,
    'source': 'new_activation',
    'new_qr_issued': true,
    'wallet_charged': true,
    'read_only': false,
    'activation_code': 'invalid',
  };

  for (final entry in invalidFields.entries) {
    test('rejects invalid ${entry.key}', () {
      expect(
        () => parse(response()..[entry.key] = entry.value),
        throwsStateError,
      );
    });
  }

  test('rejects incomplete LPA', () {
    expect(
      () => parse(response()..['activation_code'] = r'LPA:1$test.example$'),
      throwsStateError,
    );
  });

  test('undelivered order cannot expose QR', () {
    const unpaid = MovistarRecovery(
      state: 'uncertain',
      intentId: 7,
      executionExists: true,
      qrReady: false,
      executionId: 8,
      orderId: 9,
    );

    expect(
      () => MovistarQrRepository.parseQr(
        response(),
        pending: pending,
        order: unpaid,
      ),
      throwsStateError,
    );
  });
}
