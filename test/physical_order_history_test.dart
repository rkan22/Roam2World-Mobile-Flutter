import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/orders/order_history.dart';

void main() {
  test('physical order retains type and payment through customer enrichment', () {
    final order = MobileOrderSummary.fromJson({
      'id': 12, 'order_type': 'sim', 'customer_name': 'Customer',
      'customer_payment_method': 'cash', 'price': '5.00',
    });
    expect(order.isPhysical, isTrue);
    expect(order.esimId, isNull);
    expect(order.withCustomerName('Updated').orderType, 'sim');
    expect(order.withCustomerName('Updated').paymentMethod, 'cash');
  });
  test('legacy missing order type is not inferred from missing eSIM', () {
    final order = MobileOrderSummary.fromJson({'id': 13});
    expect(order.isPhysical, isFalse);
    expect(order.orderType, isEmpty);
  });
}
