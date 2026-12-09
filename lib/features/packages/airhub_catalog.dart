import 'package_catalog.dart';

PackageCatalog parseAirhubCatalog(dynamic response) {
  if (response is! Map || response['success'] != true || response['packages'] is! List) {
    throw const FormatException('Invalid Vodafone catalog');
  }
  final packages = <MobilePackage>[];
  final seen = <String>{};
  for (final raw in (response['packages'] as List).whereType<Map>()) {
    final row = Map<String, dynamic>.from(raw);
    final id = (row['package_id'] ?? '').toString();
    if (row['provider'] != 'airhub' || row['category'] != 'vodafone_europe' ||
        !RegExp(r'^[0-9]+$').hasMatch(id) || row['is_hidden'] == true ||
        row['sales_status'] == 'hidden' || !seen.add(id)) {
      continue;
    }
    final amount = double.tryParse('${row['price']}');
    final visible = row['is_price_visible'] == true && amount != null &&
        amount.isFinite && amount > 0 && row['currency'] == 'USD';
    final text = '${row['data_text'] ?? ''} ${row['name'] ?? ''}';
    final unlimited = text.toLowerCase().contains('unlimited') ||
        (row['name'] ?? '').toString().toLowerCase().contains('unlimited');
    final data = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*GB', caseSensitive: false).firstMatch(text);
    final duration = RegExp(r'\d+').firstMatch((row['validity_text'] ?? '').toString())?.group(0) ??
        RegExp(r'(\d+)\s*days?', caseSensitive: false).firstMatch((row['name'] ?? '').toString())?.group(1);
    final released = visible && row['is_available'] == true && row['stock'] == true &&
        row['supplier_stock_status'] == 'available' && row['sales_status'] == 'available';
    packages.add(MobilePackage.fromJson({
      'id': id, 'provider': 'airhub', 'operator_id': 'vodafone',
      'display_brand': 'Vodafone', 'display_provider': 'Vodafone',
      'name': row['name'], 'destination_key': 'europe', 'destination': 'Europe',
      'package_type': 'esim', 'data_unlimited': unlimited,
      if (data != null) 'data_gb': data.group(1),
      'validity_days': ?duration,
      'supported_countries': row['supported_countries'],
      'countries': row['countries'],
      'coverage_countries': row['coverage_countries'],
      'coverage': row['coverage'],
      'countryList': row['countryList'],
      'countryCodes': row['countryCodes'],
      'network_details': row['network_details'],
      'raw': row['raw'],
      'currency': 'USD', 'price': visible ? amount : 0,
      'is_price_visible': visible, 'purchase_enabled': released,
      'is_available': released, 'stock': released,
    }));
  }
  return PackageCatalog(packages: packages, hasMore: false);
}
