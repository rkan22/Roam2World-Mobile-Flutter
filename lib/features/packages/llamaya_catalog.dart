import 'package_catalog.dart';

class LlamayaCatalog {
  const LlamayaCatalog._();

  static PackageCatalog fromResponse(dynamic response, {required String role}) {
    const empty = PackageCatalog(packages: [], hasMore: false);

    if (role != 'reseller' && role != 'dealer') {
      return empty;
    }

    if (response is! Map ||
        response['success'] != true ||
        response['data'] is! List) {
      return empty;
    }

    final packages = <MobilePackage>[];
    final seen = <String>{};

    for (final row in response['data'] as List) {
      if (row is! Map) continue;

      final id = row['id']?.toString().trim() ?? '';
      final brand = row['display_brand']?.toString().trim().toLowerCase() ?? '';
      final type = row['package_type']?.toString() ?? '';
      final price = double.tryParse('${row['price']}');
      final capacity = double.tryParse('${row['data_gb']}');

      if (id.isEmpty ||
          row['provider'] != 'activationsim' ||
          brand != 'llamaya' ||
          row['is_available'] != true ||
          row['is_price_visible'] != true ||
          row['catalog_status'] != 'active' ||
          row['currency'] != 'USD' ||
          row['data_unlimited'] != false ||
          row['requires_identity_collection'] != true ||
          price == null ||
          !price.isFinite ||
          price <= 0 ||
          capacity == null ||
          !capacity.isFinite ||
          row['validity_days'] != 28) {
        continue;
      }

      final allowed = switch (type) {
        'esim' => const [25, 50, 80, 160, 240, 320],
        'simcard' => const [25, 50, 80],
        _ => const <int>[],
      };

      if (!allowed.contains(capacity)) continue;
      if (!seen.add(id)) continue;

      packages.add(
        MobilePackage.fromJson({
          ...Map<String, dynamic>.from(row),
          'provider': 'activationsim',
          'display_provider': 'Llamaya',
          'name': 'Llamaya ${capacity.toInt()}GB 28 Days',
          'currency': 'USD',
          'wallet_charge_amount': row['price'].toString(),
          'wallet_charge_currency': 'USD',
          'activation_date_required': false,
        }),
      );
    }

    return PackageCatalog(packages: packages, hasMore: false);
  }
}
