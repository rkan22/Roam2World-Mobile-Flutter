/// Partner-only financial evidence. The legacy gross_profit field used to
/// contain platform supplier spread, so it is never trusted without its basis.
class PartnerProfitData {
  const PartnerProfitData({
    this.gross,
    this.grossMarginPercent,
    this.grossCurrency = '',
    this.netEur,
    this.pricedOrders,
    this.eligibleOrders,
    this.reviewedSubscriptions,
    this.basis = '',
  });

  final double? gross;
  final double? grossMarginPercent;
  final String grossCurrency;
  final double? netEur;
  final int? pricedOrders;
  final int? eligibleOrders;
  final int? reviewedSubscriptions;
  final String basis;

  bool get partial =>
      gross != null && pricedOrders != null && eligibleOrders != null &&
      pricedOrders! < eligibleOrders!;

  bool matchesRole(String role) =>
      (role == 'reseller' && basis == 'own_booked_dealer_sales') ||
      (role == 'dealer' && basis == 'retail_sale_evidence_unavailable');

  String get grossDetail {
    if (basis == 'retail_sale_evidence_unavailable') {
      return 'Retail sale evidence unavailable';
    }
    if (basis != 'own_booked_dealer_sales') return 'Profit evidence unavailable';
    if (gross == null) return 'No verified dealer sales';
    if (partial) return '$pricedOrders of $eligibleOrders verified · partial';
    return 'Booked dealer sales only';
  }

  String get netDetail => netEur == null
      ? 'No reviewed settlement'
      : 'Reviewed subscriptions only';

  factory PartnerProfitData.fromSales({
    required Map<String, dynamic> sales,
    required String role,
    required String currency,
  }) {
    final expected = switch (role) {
      'reseller' => 'own_booked_dealer_sales',
      'dealer' => 'retail_sale_evidence_unavailable',
      _ => '',
    };
    if (expected.isEmpty || sales['profit_basis'] != expected) {
      return const PartnerProfitData();
    }

    final priced = _count(sales['priced_orders']);
    final eligible = _count(sales['eligible_profit_orders']);
    final reviewed = _count(sales['reviewed_subscription_count']);
    final unit = currency.trim().toUpperCase();
    final gross = role == 'reseller' &&
            const {'EUR', 'USD'}.contains(unit) &&
            priced != null && priced > 0 &&
            eligible != null && eligible >= priced
        ? _amount(sales['gross_profit'])
        : null;

    return PartnerProfitData(
      basis: expected,
      gross: gross,
      grossCurrency: gross == null ? '' : unit,
      grossMarginPercent:
          gross == null ? null : _amount(sales['gross_margin_percent']),
      pricedOrders: priced,
      eligibleOrders: eligible,
      reviewedSubscriptions: reviewed,
      netEur: reviewed != null && reviewed > 0
          ? _amount(sales['reviewed_subscription_net_profit_eur'])
          : null,
    );
  }

  static int? _count(dynamic raw) {
    final value = int.tryParse(raw?.toString() ?? '');
    return value != null && value >= 0 ? value : null;
  }

  // A genuine booked loss or zero is valid; missing and non-finite are not.
  static double? _amount(dynamic raw) {
    if (raw is! num && raw is! String) return null;
    final value = double.tryParse(raw.toString());
    return value != null && value.isFinite ? value : null;
  }
}
