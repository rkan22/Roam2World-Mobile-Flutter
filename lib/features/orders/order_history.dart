import '../../shared/formatters/order_package_name_formatter.dart';

class OrderHistory {
  const OrderHistory({
    required this.orders,
    required this.count,
    this.hasMore = false,
    this.totalCount,
  });

  final List<MobileOrderSummary> orders;
  final int count;
  final bool hasMore;
  final int? totalCount;

  factory OrderHistory.fromResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final data = root['data'] is Map
        ? Map<String, dynamic>.from(root['data'] as Map)
        : root;
    final rawOrders =
        data['orders'] ?? data['results'] ?? data['items'] ?? const [];
    final orders = rawOrders is List
        ? rawOrders
              .whereType<Map>()
              .map(
                (item) => MobileOrderSummary.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList()
        : const <MobileOrderSummary>[];
    return OrderHistory(
      orders: orders,
      hasMore: data['has_more'] == true,
      totalCount: int.tryParse('${data['total_count'] ?? ''}'),
      count:
          int.tryParse(
            (data['count'] ?? data['total'] ?? orders.length).toString(),
          ) ??
          orders.length,
    );
  }
}

class MobileOrderSummary {
  const MobileOrderSummary({
    required this.id,
    required this.orderNumber,
    required this.packageName,
    required this.customerName,
    required this.status,
    required this.amount,
    required this.currency,
    required this.createdAt,
    required this.esimId,
    this.provider = '',
    this.paymentMethod = '',
    this.orderType = '',
    this.currencyStatus = 'verified',
    this.physicalIccid = '',
  });

  final int id;
  final String orderNumber;
  final String packageName;
  final String customerName;
  final String status;
  final double amount;
  final String currency;
  final DateTime? createdAt;
  final int? esimId;
  final String provider;
  final String paymentMethod;
  final String orderType;
  final String currencyStatus;
  final String physicalIccid;
  bool get hasVerifiedAmount =>
      currencyStatus == 'verified' &&
      const ['USD', 'EUR', 'TRY', 'GBP'].contains(currency) &&
      amount.isFinite &&
      amount >= 0;
  bool get isPhysical => orderType == 'sim';

  factory MobileOrderSummary.fromJson(Map<String, dynamic> json) {
    final rawAmount = json['total_amount'] ?? json['price'] ?? json['amount'];
    final parsedAmount = double.tryParse(rawAmount?.toString() ?? '');
    final validAmount =
        parsedAmount != null && parsedAmount.isFinite && parsedAmount >= 0;
    final verification = validAmount
        ? (json['currency_status']?.toString() ?? 'unverified')
        : 'unverified';
    final rawDate = json['created_at'] ?? json['created'] ?? json['order_date'];
    final rawPackageName =
        json['package_name']?.toString() ??
        json['product_name']?.toString() ??
        'eSIM package';
    return MobileOrderSummary(
      id: int.tryParse((json['id'] ?? 0).toString()) ?? 0,
      orderNumber: json['order_number']?.toString() ?? '',
      packageName: simplifyOrderPackageName(rawPackageName),
      customerName:
          json['customer_name']?.toString() ??
          json['delivery_recipient_name']?.toString() ??
          '',
      status: json['status']?.toString() ?? 'pending',
      amount: validAmount ? parsedAmount : 0,
      currency: verification == 'verified'
          ? (json['currency']?.toString().trim().toUpperCase() ?? '')
          : '',
      currencyStatus: verification,
      physicalIccid: json['physical_iccid']?.toString() ?? '',
      createdAt: rawDate == null ? null : DateTime.tryParse(rawDate.toString()),
      esimId: int.tryParse((json['esim_id'] ?? '').toString()),
      provider: json['provider']?.toString() ?? '',
      paymentMethod: json['customer_payment_method']?.toString() ?? '',
      orderType: json['order_type']?.toString().toLowerCase() ?? '',
    );
  }

  MobileOrderSummary withCustomerName(String value) => MobileOrderSummary(
    id: id,
    orderNumber: orderNumber,
    packageName: packageName,
    customerName: value,
    status: status,
    amount: amount,
    currency: currency,
    createdAt: createdAt,
    esimId: esimId,
    provider: provider,
    paymentMethod: paymentMethod,
    orderType: orderType,
    currencyStatus: currencyStatus,
    physicalIccid: physicalIccid,
  );

  String get formattedAmount => hasVerifiedAmount
      ? '$currency ${amount.toStringAsFixed(2)}'
      : 'Unverified amount';
}
