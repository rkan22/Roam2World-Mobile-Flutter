import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/orders/order_history.dart';

MobileOrderSummary makeOrder({
  String provider = 'cxtravel',
  String reference = 'TEST-REFERENCE',
  String status = 'processing',
}) {
  return MobileOrderSummary.fromJson({
    'id': 1020,
    'order_number': 'TEST-1020',
    'actual_provider': provider,
    'client_order_id': reference,
    'status': status,
    'total_amount': '16.41',
    'currency': 'USD',
  });
}

void main() {
  test('pending CXTravel order allows QR refresh', () {
    expect(makeOrder(status: 'pending').canRefreshQr, isTrue);
  });

  test('processing CXTravel order allows QR refresh', () {
    expect(makeOrder().canRefreshQr, isTrue);
  });

  test('other providers cannot use CXTravel QR refresh', () {
    expect(makeOrder(provider: 'worldmove').canRefreshQr, isFalse);
  });

  test('missing reference disables QR refresh', () {
    expect(makeOrder(reference: '').canRefreshQr, isFalse);
  });

  test('closed orders cannot use QR refresh', () {
    for (final status in ['completed', 'failed', 'cancelled', 'refunded']) {
      expect(makeOrder(status: status).canRefreshQr, isFalse);
    }
  });

  test('customer enrichment preserves recovery metadata', () {
    final order = makeOrder().withCustomerName('Test Customer');

    expect(order.provider, 'cxtravel');
    expect(order.clientOrderId, 'TEST-REFERENCE');
    expect(order.canRefreshQr, isTrue);
  });
}
