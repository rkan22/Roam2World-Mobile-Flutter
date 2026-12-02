import 'package_catalog.dart';

class MovistarCatalog {
  const MovistarCatalog._();

  static PackageCatalog fromResponse(dynamic response, {required String role}) {
    const empty = PackageCatalog(packages: [], hasMore: false);

    if (!const {'reseller', 'dealer'}.contains(role) ||
        response is! Map ||
        response['purchase_enabled'] != true ||
        response['data'] is! List) {
      return empty;
    }

    final packages = <MobilePackage>[];
    final seen = <String>{};

    for (final row in response['data'] as List) {
      if (row is! Map) continue;

      final id = row['package_id']?.toString().trim() ?? '';

      final name = row['product_name']?.toString().trim() ?? '';

      final price = double.tryParse('${row['price']}');

      final days = row['validity_days'];

      if (!RegExp(r'^MOVISTAR-UNL-[A-Z0-9-]+$').hasMatch(id) ||
          name.isEmpty ||
          row['provider'] != 'activationsim' ||
          row['operator_name'] != 'Movistar' ||
          row['product_type'] != 'esim' ||
          row['data_unlimited'] != true ||
          row['currency'] != 'EUR' ||
          row['purchase_enabled'] != true ||
          row['is_available'] != true ||
          row['is_price_visible'] != true ||
          row['supplier_cost_verified'] != true ||
          row['sales_status'] != 'available' ||
          !const {7, 14, 28}.contains(days) ||
          price == null ||
          !price.isFinite ||
          price <= 0) {
        continue;
      }

      if (days != 28 && row['coverage_verified'] != true) {
        continue;
      }

      if (!seen.add(id)) continue;

      packages.add(
        MobilePackage.fromJson({
          'id': id,
          'name': name,
          'provider': 'movistar_api',
          'display_provider': 'Movistar',
          'operator_id': 'movistar',
          'data_unlimited': true,
          'data_gb': null,
          'validity_days': days,
          'package_type': 'esim',
          'price': price,
          'currency': 'EUR',
          'is_price_visible': true,
          'is_available': true,
          'countries': row['coverage_verified'] == true
              ? row['coverage_countries']
              : const [],
          'activation_date_required': false,
        }),
      );
    }

    return PackageCatalog(packages: packages, hasMore: false);
  }
}
