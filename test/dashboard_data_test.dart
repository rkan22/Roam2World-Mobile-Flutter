import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/dealer_performance/dealer_performance_repository.dart';
import 'package:roam2world_mobile_flutter/features/orders/order_history.dart';
import 'package:roam2world_mobile_flutter/features/dashboard/dashboard_data.dart';

void main() {
  test('dealer report never adds USD, pending or conflicting amounts to EUR', () {
    MobileOrderSummary row(String currency, String status, String evidence) =>
        MobileOrderSummary.fromJson({
          'total_amount': '12.50',
          'currency': currency,
          'status': status,
          'currency_status': evidence,
        });
    final performance = DealerPerformanceData(orders: [
      row('EUR', 'completed', 'verified'),
      row('USD', 'completed', 'verified'),
      row('EUR', 'pending', 'verified'),
      row('EUR', 'completed', 'conflict'),
    ]);
    expect(performance.revenueFor('EUR'), 12.5);
    expect(performance.revenueFor('USD'), 12.5);
    expect(performance.averageFor('EUR'), 12.5);
  });

  test('recent order uses its recorded currency, not the EUR wallet', () {
    final usd = DashboardOrderSummary.fromJson({
      'total_amount': '12.50',
      'currency': 'USD',
      'currency_status': 'verified',
    });
    final conflict = DashboardOrderSummary.fromJson({
      'total_amount': '12.50',
      'currency': 'EUR',
      'currency_status': 'conflict',
    });
    expect(usd.recordedAmount, 'USD 12.50');
    expect(conflict.recordedAmount, '—');
  });

  test('parses reseller dashboard response', () {
    final data = DashboardData.fromResponse({
      'success': true,
      'data': {
        'role': 'reseller',
        'current_credit': '125.50',
        'currency': 'USD',
        'today_sales': '20.00',
        'monthly_sales': '740.25',
        'total_esim_count': 15,
        'active_esim_count': 12,
        'expired_esim_count': 3,
        'recent_orders': [
          {
            'id': 9,
            'order_number': 'R2W-009',
            'product_name': 'Turkey 5GB',
            'status': 'completed',
            'total_amount': '15.00',
            'created_at': '2026-08-06T00:00:00Z',
          },
        ],
      },
    });

    expect(data.role, 'reseller');
    expect(data.balance, 125.5);
    expect(data.monthlySales, 740.25);
    expect(data.salesTrend, isEmpty);
    expect(data.totalEsimCount, 15);
    expect(data.activeEsimCount, 12);
    expect(data.recentOrders.single.orderNumber, 'R2W-009');
    expect(data.recentOrders.single.productName, 'Turkey · 5GB');
  });

  test('accepts web dashboard KPI aliases and nested statistics', () {
    final data = DashboardData.fromResponse({
      'data': {
        'role': 'reseller',
        'totalSales': '1820.75',
        'statistics': {
          'total_esims': 28,
          'active_esims': 21,
          'expired_esims': 7,
        },
      },
    });

    expect(data.monthlySales, 1820.75);
    expect(data.totalEsimCount, 28);
    expect(data.activeEsimCount, 21);
    expect(data.expiredEsimCount, 7);
  });

  test('parses backend-provided sales trend without inventing points', () {
    final data = DashboardData.fromResponse({
      'data': {
        'role': 'reseller',
        'sales': {
          'revenue': '300.00',
          'series': [
            {'label': '20 Aug', 'revenue': '80.00'},
            {'label': '21 Aug', 'revenue': '100.00'},
            {'label': '22 Aug', 'revenue': '120.00'},
          ],
        },
      },
    });

    expect(data.salesTrend, hasLength(3));
    expect(data.salesTrend.first.label, '20 Aug');
    expect(data.salesTrend.first.value, 80);
    expect(data.salesTrend.last.value, 120);
  });

  test('uses dealer current balance field', () {
    final data = DashboardData.fromResponse({
      'data': {
        'role': 'dealer',
        'current_balance': '44.10',
        'recent_orders': const [],
      },
    });

    expect(data.role, 'dealer');
    expect(data.balance, 44.1);
    expect(data.currency, isEmpty);
  });

  test('dealer wallet currency follows explicit accounting evidence', () {
    for (final currency in ['EUR', 'USD']) {
      final data = DashboardData.fromResponse({
        'data': {
          'role': 'dealer',
          'wallet': {'balance': '44.10', 'currency': currency},
        },
      });
      expect(data.currency, currency);
      expect(data.balance, 44.1);
    }
  });

  test('simplifies provider package names in recent orders like web', () {
    final data = DashboardData.fromResponse({
      'data': {
        'recent_orders': [
          {
            'product_name': 'E-185-SC-AU-eO1-T-60D-20GB',
            'total_amount': '15.00',
          },
          {'product_name': '[eSIM] Europe (41 countries) / 10 GB / 30 Days'},
        ],
      },
    });

    expect(data.recentOrders.map((order) => order.productName), [
      '20GB · 60 Days',
      'Europe · 10GB · 30 Days',
    ]);
  });

  test('simplifies Worldmove package codes in recent orders', () {
    final data = DashboardData.fromResponse({
      'data': {
        'recent_orders': [
          {'product_name': 'WM-TR-10GB-30D'},
          {'product_name': 'WM-E-J1-WLD-O-MINI-30D'},
          {'product_name': 'WM-E-J1-VDFES-XL'},
        ],
      },
    });

    expect(data.recentOrders.map((order) => order.productName), [
      '10GB · 30 Days',
      '30 Days',
      'WM E J1 VDFES XL',
    ]);
  });

  test('parses the current admin dashboard API contract', () {
    final data = DashboardData.fromAdminResponse({
      'success': true,
      'data': {
        'period': '30d',
        'currency': 'USD',
        'kpis': {
          'revenue': {
            'total_sales': '432.67',
            'currency': 'USD',
            'sales_by_currency': {'USD': '432.67'},
            'complete': true,
            'unverified_orders': 0,
          },
          'gross_profit': '94.29',
          'gross_margin_percent': '21.79',
          'completed_orders': 21,
          'total_orders': 40,
          'active_esims': 4,
          'active_resellers': 1,
          'active_dealers': 1,
        },
        'orders_by_status': {
          'cancelled': 14,
          'completed': 21,
          'confirmed': 1,
          'failed': 3,
          'processing': 1,
        },
        'daily_operations': {
          'wallet_requests_pending': 1,
          'manual_fulfillment_pending': 1,
          'provider_retries_requiring_review': 0,
          'support_tickets_open': 0,
          'available_blank_sims': 147,
        },
        'partner_performance': {
          'resellers': [
            {'id': 43},
          ],
          'dealers': [
            {'id': 20},
          ],
        },
        'latest_orders': [
          {
            'id': 917,
            'order_number': 'ORD-917',
            'status': 'processing',
            'product_name': 'Movistar eSIM 300GB 28 Days',
            'total_amount': '25.90',
          },
        ],
      },
    });

    expect(data.currency, 'USD');
    expect(data.monthlySales, 432.67);
    expect(data.adminRevenue!.complete, isTrue);
    expect(data.adminRevenue!.totals, {'USD': 432.67});
    expect(data.grossProfit, 94.29);
    expect(data.totalOrders, 40);
    expect(data.pendingOrders, 2);
    expect(data.completedOrders, 21);
    expect(data.failedOrders, 3);
    expect(data.resellerCount, 1);
    expect(data.dealerCount, 1);
    expect(data.activeEsimCount, 4);
    expect(data.pendingWalletRequests, 1);
    expect(data.manualFulfillmentPending, 1);
    expect(data.providerRetriesRequiringReview, 0);
    expect(data.supportTicketsOpen, 0);
    expect(data.availableBlankSims, 147);
    expect(data.recentOrders.single.id, 917);
  });
  DashboardData partner(String role, Map<String, dynamic> sales, {
    String currency = 'EUR',
    String? walletCurrency,
  }) => DashboardData.fromResponse({
    'success': true,
    'data': {
      'role': role,
      'currency': currency,
      'wallet': {'currency': walletCurrency ?? currency, 'balance': '100'},
      'sales': sales,
    },
  });

  test('legacy supplier spread cannot be shown as partner profit', () {
    for (final role in ['reseller', 'dealer']) {
      final data = partner(role, {
        'gross_profit': '50.00',
        'gross_margin_percent': '40.00',
        'priced_orders': 1,
        'reviewed_subscription_net_profit_eur': '10.00',
        'reviewed_subscription_count': 1,
      });
      expect(data.partnerProfit.gross, isNull);
      expect(data.partnerProfit.netEur, isNull);
      expect(data.grossProfit, 0);
      expect(data.partnerProfit.matchesRole(role), isFalse);
    }
  });

  test('reseller own booked margin and reviewed EUR subscription net stay separate', () {
    final data = partner('reseller', {
      'profit_basis': 'own_booked_dealer_sales',
      'gross_profit': '2.00',
      'gross_margin_percent': '7.14',
      'priced_orders': 1,
      'eligible_profit_orders': 1,
      'reviewed_subscription_net_profit_eur': '6.00',
      'reviewed_subscription_count': 1,
    }, currency: 'USD');
    expect(data.partnerProfit.gross, 2);
    expect(data.partnerProfit.grossCurrency, 'USD');
    expect(data.partnerProfit.netEur, 6);
    expect(data.partnerProfit.partial, isFalse);
    expect(data.partnerProfit.matchesRole('dealer'), isFalse);
    expect(data.copyWith(balance: 20).partnerProfit.netEur, 6);
    expect(data.copyWith(balance: 20).partnerProfit.gross, 2);
  });

  test('dealer retail margin is unavailable, not another partner margin', () {
    final data = partner('dealer', {
      'profit_basis': 'retail_sale_evidence_unavailable',
      'gross_profit': '25.00',
      'priced_orders': 1,
      'eligible_profit_orders': 1,
      'reviewed_subscription_count': 1,
      'reviewed_subscription_net_profit_eur': '3.00',
    });
    expect(data.partnerProfit.gross, isNull);
    expect(data.partnerProfit.grossMarginPercent, isNull);
    expect(data.partnerProfit.netEur, 3);
    expect(data.partnerProfit.grossDetail, 'Retail sale evidence unavailable');
    final mismatch = partner('dealer', {
      'profit_basis': 'own_booked_dealer_sales',
      'gross_profit': '25.00',
      'priced_orders': 1,
      'eligible_profit_orders': 1,
    });
    expect(mismatch.partnerProfit.gross, isNull);
    expect(mismatch.partnerProfit.matchesRole('dealer'), isFalse);
  });

  test('partial negative booked margin is preserved, absent settlement stays null', () {
    final data = partner('reseller', {
      'profit_basis': 'own_booked_dealer_sales',
      'gross_profit': '-2.00',
      'priced_orders': 1,
      'eligible_profit_orders': 2,
      'reviewed_subscription_count': 0,
      'reviewed_subscription_net_profit_eur': '0.00',
    });
    expect(data.partnerProfit.gross, -2);
    expect(data.partnerProfit.partial, isTrue);
    expect(data.partnerProfit.netEur, isNull);
  });

  test('verified zero is different from missing and currency conflict', () {
    final sales = {
      'profit_basis': 'own_booked_dealer_sales',
      'gross_profit': '0.00',
      'priced_orders': 1,
      'eligible_profit_orders': 1,
      'reviewed_subscription_count': 1,
      'reviewed_subscription_net_profit_eur': '0.00',
    };
    expect(partner('reseller', sales).partnerProfit.gross, 0);
    expect(partner('reseller', sales).partnerProfit.netEur, 0);
    final conflict = partner('reseller', sales, walletCurrency: 'USD');
    expect(conflict.partnerProfit.gross, isNull);
    expect(conflict.partnerProfit.netEur, 0);
    expect(partner('reseller', {...sales, 'gross_profit': 'NaN'}).partnerProfit.gross, isNull);
    expect(partner('reseller', {...sales, 'reviewed_subscription_count': null}).partnerProfit.netEur, isNull);
  });

}
