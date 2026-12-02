import 'kpn_daily_package.dart';

class KpnDailyOffer {
  const KpnDailyOffer({
    required this.package,
    required this.amountUsd,
    required this.purchaseEnabled,
  });

  final KpnDailyPackage package;
  final String amountUsd;
  final bool purchaseEnabled;
}

class KpnDailyCatalog {
  const KpnDailyCatalog({required this.offers});

  final List<KpnDailyOffer> offers;

  factory KpnDailyCatalog.fromResponse(
    dynamic response, {
    required String role,
  }) {
    if (!const {'reseller', 'dealer'}.contains(role) ||
        response is! Map ||
        response['success'] != true ||
        response['provider'] != 'worldmove' ||
        response['data'] is! List) {
      return const KpnDailyCatalog(offers: []);
    }

    final offers = <KpnDailyOffer>[];
    final seen = <String>{};
    final duplicates = <String>{};

    for (final row in response['data'] as List) {
      if (row is! Map) continue;

      final id = row['id']?.toString() ?? '';
      final package = KpnDailyPackage.fromId(id);

      if (package == null) continue;

      if (!seen.add(id)) {
        duplicates.add(id);
        continue;
      }

      if (row['provider'] != 'worldmove' ||
          row['supplier_product_code'] != KpnDailyPackage.supplierSku ||
          row['leSIM'] != false ||
          row['is_esim'] != false ||
          row['requires_sim_number'] != true ||
          row['quota_type'] != 'daily' ||
          row['daily_high_speed_gb'] != 10 ||
          row['validity_days'] != package.days ||
          row['day'] != package.days ||
          row['throttle_speed'] != '128Kbps') {
        continue;
      }

      final pricing = row['preview_pricing'];

      if (pricing is! Map ||
          pricing['is_price_visible'] != true ||
          pricing['currency'] != 'USD') {
        continue;
      }

      final amount = pricing['charge_amount']?.toString() ?? '';

      final number = double.tryParse(amount);

      if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(amount) ||
          number == null ||
          !number.isFinite ||
          number <= 0) {
        continue;
      }

      final enabled =
          row['purchase_enabled'] == true &&
          row['checkout_enabled'] == true &&
          row['is_available'] == true &&
          row['stock'] == true &&
          row['is_out_of_stock'] == false &&
          row['catalog_preview'] == false &&
          row['sales_status'] == 'available' &&
          pricing['sales_status'] == 'available' &&
          pricing['is_available'] != false &&
          pricing['stock'] != false;

      offers.add(
        KpnDailyOffer(
          package: package,
          amountUsd: amount,
          purchaseEnabled: enabled,
        ),
      );
    }

    offers.removeWhere((offer) => duplicates.contains(offer.package.id));

    offers.sort((a, b) => a.package.days.compareTo(b.package.days));

    return KpnDailyCatalog(offers: List.unmodifiable(offers));
  }
}
