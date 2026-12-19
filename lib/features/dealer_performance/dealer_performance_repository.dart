import '../orders/order_history.dart';
import '../orders/orders_repository.dart';

class DealerPerformanceData {
  const DealerPerformanceData({required this.orders});
  final List<MobileOrderSummary> orders;

  int get totalOrders => orders.length;
  int get completedOrders => orders.where((order) {
    final status = order.status.toLowerCase();
    return const ['completed', 'activated', 'delivered'].contains(status);
  }).length;
  List<MobileOrderSummary> verifiedSales(String currency) => orders.where(
    (order) => order.hasVerifiedAmount &&
        order.currency == currency &&
        const ['completed', 'activated', 'delivered'].contains(
          order.status.toLowerCase(),
        ),
  ).toList(growable: false);

  double revenueFor(String currency) => verifiedSales(currency).fold<int>(
    0,
    (sum, order) => sum + (order.amount * 100).round(),
  ) / 100;

  double averageFor(String currency) {
    final sales = verifiedSales(currency);
    return sales.isEmpty ? 0 : revenueFor(currency) / sales.length;
  }

  double get completedRevenue {
    final currencies = orders.where((order) => order.hasVerifiedAmount)
        .map((order) => order.currency).toSet();
    return currencies.length == 1 ? revenueFor(currencies.single) : double.nan;
  }

  double get successRate =>
      totalOrders == 0 ? 0 : completedOrders / totalOrders * 100;
  double get averageCompletedOrder =>
      completedOrders == 0 ? 0 : completedRevenue / completedOrders;
}

class DealerPerformanceRepository {
  DealerPerformanceRepository({OrdersRepository? ordersRepository})
    : _ordersRepository = ordersRepository ?? OrdersRepository();

  final OrdersRepository _ordersRepository;

  Future<DealerPerformanceData> fetch() async {
    final history = await _ordersRepository.fetchOrders();
    return DealerPerformanceData(orders: history.orders);
  }
}
