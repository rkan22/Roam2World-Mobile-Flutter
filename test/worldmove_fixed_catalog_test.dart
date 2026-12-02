import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/worldmove/worldmove_fixed_catalog.dart';

Map<String, dynamic> offer() => {
  'id': 'WM-EU-C-20GB',
  'provider': 'worldmove',
  'name': 'Europe 20GB',
  'brand': 'Pluscell Lite',
  'region': 'Europe',
  'package_type': 'physical',
  'currency': 'USD',
  'selling_price': '18.50',
  'is_price_visible': true,
  'preview_only': true,
  'purchase_enabled': false,
};

Map<String, dynamic> catalog() => {
  'success': true,
  'provider': 'worldmove',
  'currency': 'USD',
  'checkout_enabled': false,
  'supplier_purchase_sent': false,
  'data': [offer()],
  'count': 1,
};

void main() {
  test('valid fixed physical offer', () {
    final rows = WorldmoveFixedCatalog.parse(catalog());

    expect(rows.single.brand, 'Pluscell Lite');
    expect(rows.single.priceUsd, '18.50');
    expect(rows.single.physical, isTrue);
  });

  test('daily supplier SKU blocked', () {
    expect(WorldmoveFixedCatalog.isDailySku('WM-EU-B-10GB'), isTrue);
  });

  test('daily duration SKU blocked', () {
    expect(WorldmoveFixedCatalog.isDailySku('WM-EU-B-10GB-7D'), isTrue);
  });

  final invalid = <String, dynamic>{
    'id': 'WM-EU-B-10GB',
    'provider': 'other',
    'currency': 'EUR',
    'selling_price': '0',
    'is_price_visible': false,
    'preview_only': false,
    'purchase_enabled': true,
    'package_type': 'unknown',
    'brand': 'Unknown',
  };

  for (final item in invalid.entries) {
    test('${item.key} rejected', () {
      final input = catalog()..['data'] = [offer()..[item.key] = item.value];

      expect(() => WorldmoveFixedCatalog.parse(input), throwsStateError);
    });
  }

  test('duplicate product blocked', () {
    final input = catalog()
      ..['data'] = [offer(), offer()]
      ..['count'] = 2;

    expect(() => WorldmoveFixedCatalog.parse(input), throwsStateError);
  });

  test('live checkout flag rejected', () {
    expect(
      () => WorldmoveFixedCatalog.parse(catalog()..['checkout_enabled'] = true),
      throwsStateError,
    );
  });

  test('invalid precision rejected', () {
    expect(() => WorldmoveFixedCatalog.cents('18.501'), throwsStateError);
  });

  test('valid exact cents', () {
    expect(WorldmoveFixedCatalog.cents('18.50'), 1850);
  });
}
