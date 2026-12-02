import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/movistar/movistar_pending_order.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_recovery.dart';

const pending = MovistarPendingOrder(
  reference: 'movistar-mobile-test001',
  packageId: 'MOVISTAR-UNL-SPAIN-28D',
  clientId: 219,
  amountUsd: '19.80',
);

Map<String, dynamic> response() => {
  'provider': 'movistar_api',
  'client_reference': pending.reference,
  'package_id': pending.packageId,
  'intent_id': 7,
  'read_only': true,
  'purchase_enabled': false,
  'execution_exists': true,
  'execution_id': 8,
  'order_id': 9,
  'order_number': 'R2W-9',
  'client_id': 219,
  'state': 'uncertain',
  'total_amount_usd': '19.80',
  'currency': 'USD',
  'qr_ready': false,
};

MovistarRecovery parse(dynamic data) =>
    MovistarRecovery.fromResponse(data, pending: pending);

void main() {
  test('persistent order round trip', () {
    final restored = MovistarPendingOrder.decode(pending.encode());

    expect(restored.reference, pending.reference);
    expect(restored.packageId, pending.packageId);
    expect(restored.clientId, 219);
    expect(restored.amountUsd, '19.80');
  });

  test('corrupted pending record is rejected', () {
    expect(() => MovistarPendingOrder.decode('{}'), throwsStateError);
  });

  test('uncertain execution requires review', () {
    final result = parse(response());

    expect(result.executionId, 8);
    expect(result.orderId, 9);
    expect(result.requiresReview, isTrue);
    expect(result.isDelivered, isFalse);
  });

  test('different reference is rejected', () {
    expect(
      () => parse(response()..['client_reference'] = 'wrong'),
      throwsStateError,
    );
  });

  test('different package is rejected', () {
    expect(() => parse(response()..['package_id'] = 'OTHER'), throwsStateError);
  });

  test('different customer is rejected', () {
    expect(() => parse(response()..['client_id'] = 220), throwsStateError);
  });

  test('changed USD amount is rejected', () {
    expect(
      () => parse(response()..['total_amount_usd'] = '19.81'),
      throwsStateError,
    );
  });

  test('equivalent USD precision is accepted', () {
    expect(parse(response()..['total_amount_usd'] = '19.8').executionId, 8);
  });

  test('incorrect currency is rejected', () {
    expect(() => parse(response()..['currency'] = 'EUR'), throwsStateError);
  });

  test('intent only does not authorize purchase', () {
    final result = parse(
      response()
        ..['execution_exists'] = false
        ..['execution_id'] = null
        ..['state'] = 'intent_only',
    );

    expect(result.requiresReview, isTrue);
    expect(result.isDelivered, isFalse);
  });

  test('delivered execution may report QR ready', () {
    final result = parse(
      response()
        ..['state'] = 'delivered'
        ..['qr_ready'] = true,
    );

    expect(result.isDelivered, isTrue);
  });

  test('uncertain execution cannot report QR ready', () {
    expect(() => parse(response()..['qr_ready'] = true), throwsStateError);
  });

  test('recovery cannot authorize payment', () {
    expect(
      () => parse(response()..['purchase_enabled'] = true),
      throwsStateError,
    );
  });

  test('non read only response is rejected', () {
    expect(() => parse(response()..['read_only'] = false), throwsStateError);
  });
}
