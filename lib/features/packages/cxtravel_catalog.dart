import 'package_catalog.dart';

class CxTravelCatalog {
  const CxTravelCatalog._();

  static PackageCatalog fromResponse(dynamic response, {required String role}) {
    final packages = <MobilePackage>[];

    if (role != 'reseller' && role != 'dealer') {
      return PackageCatalog(packages: packages, hasMore: false);
    }

    if (response is! Map || response['success'] == false) {
      return PackageCatalog(packages: packages, hasMore: false);
    }

    final rows = response['products'];

    if (rows is! List) {
      return PackageCatalog(packages: packages, hasMore: false);
    }

    final seen = <String>{};

    for (final row in rows) {
      if (row is! Map) continue;

      final sku = row['sku']?.toString().trim() ?? '';
      final offer = row['commercial_offer'];
      final network = row['network_details'];

      if (sku.isEmpty ||
          row['kind'] != 'esim' ||
          row['test_order'] == true ||
          row['sales_status'] != 'available' ||
          offer is! Map ||
          offer['purchase_enabled'] != true ||
          offer['sku'] != sku ||
          network is! Map) {
        continue;
      }

      final chargeAmount = offer['charge_amount']?.toString() ?? '';
      final chargeCurrency = offer['charge_currency'];
      final charge = double.tryParse(chargeAmount);

      if (chargeCurrency != 'USD' ||
          charge == null ||
          !charge.isFinite ||
          charge <= 0) {
        continue;
      }

      final activationType = offer['activation_type'];

      if (activationType != 2 ||
          network['activation_type'] != activationType ||
          network['activation_date_required'] != true) {
        continue;
      }

      final rawPrice = role == 'reseller'
          ? row['reseller_buy_price_eur']
          : row['dealer_price_eur'];

      final price = double.tryParse('$rawPrice');

      if (price == null || !price.isFinite || price <= 0) {
        continue;
      }

      final name = row['name']?.toString().trim() ?? '';
      final operator = row['operator']?.toString().trim() ?? '';

      if (name.isEmpty || operator.isEmpty) continue;
      if (!seen.add(sku)) continue;

      packages.add(
        MobilePackage.fromJson({
          'id': sku,
          'provider': 'cxtravel',
          'display_provider': operator,
          'name': name,
          'validity_days': row['duration_days'],
          'package_type': 'esim',
          'price': price,
          'currency': 'EUR',
          'wallet_charge_amount': chargeAmount,
          'wallet_charge_currency': chargeCurrency,
          'is_price_visible': true,
          'description': network['data_description'],
          'activation_date_required': true,
        }),
      );
    }

    return PackageCatalog(packages: packages, hasMore: false);
  }
}
