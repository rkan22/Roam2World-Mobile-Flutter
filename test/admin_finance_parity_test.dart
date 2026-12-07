import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/dashboard/dashboard_data.dart';
import 'package:roam2world_mobile_flutter/features/orders/order_history.dart';

void main() {
  test('admin revenue preserves source currencies without summing', () {
    final data = DashboardData.fromAdminResponse({
      'data': {'kpis': {'revenue': {
        'total_sales': null, 'currency': '',
        'sales_by_currency': {'USD': '12.30', 'EUR': '20.00'},
        'complete': true, 'unverified_orders': 0,
      }}},
    });
    expect(data.adminRevenue!.totals, {'USD': 12.3, 'EUR': 20.0});
    expect(data.adminRevenue!.scalar, isNull);
    expect(data.adminRevenue!.complete, isTrue);
    expect(data.copyWith(balance: 4).adminRevenue, data.adminRevenue);
  });
  test('incomplete or legacy revenue is not treated as verified zero', () {
    expect(AdminRevenue.fromJson(120).complete, isFalse);
    final revenue = AdminRevenue.fromJson({
      'total_sales': null, 'sales_by_currency': {'EUR': '5'},
      'unverified_orders': 2, 'complete': false,
    });
    expect(revenue.complete, isFalse);
    expect(revenue.scalar, isNull);
    expect(revenue.unverifiedOrders, 2);
  });
  test('invalid monetary rows cannot be considered complete', () {
    final revenue = AdminRevenue.fromJson({
      'sales_by_currency': {'USD': 'NaN'},
      'complete': true, 'unverified_orders': 0,
    });
    expect(revenue.complete, isFalse);
    expect(revenue.totals, isEmpty);
  });
  test('missing and malformed order amounts are not verified', () {
    for (final amount in [null, 'bad', 'NaN', '-1', 'Infinity']) {
      final json = {'currency_status': 'verified', 'currency': 'EUR', 'total_amount': amount};
      expect(MobileOrderSummary.fromJson(json).hasVerifiedAmount, isFalse);
      expect(DashboardOrderSummary.fromJson(json).currencyVerified, isFalse);
    }
    final json = {'currency_status': 'verified', 'currency': 'EUR', 'total_amount': '12.50'};
    expect(MobileOrderSummary.fromJson(json).hasVerifiedAmount, isTrue);
    expect(DashboardOrderSummary.fromJson(json).currencyVerified, isTrue);
  });
}
