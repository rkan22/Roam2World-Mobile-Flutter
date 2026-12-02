import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_catalog.dart';

Map<String, dynamic> row({int days = 7}) => {
  'id': 'WM-EU-B-10GB-${days}D',
  'provider': 'worldmove',
  'supplier_product_code': 'WM-EU-B-10GB',
  'leSIM': false,
  'is_esim': false,
  'requires_sim_number': true,
  'quota_type': 'daily',
  'daily_high_speed_gb': 10,
  'validity_days': days,
  'day': days,
  'throttle_speed': '128Kbps',
  'purchase_enabled': true,
  'checkout_enabled': true,
  'is_available': true,
  'stock': true,
  'is_out_of_stock': false,
  'catalog_preview': false,
  'sales_status': 'available',
  'price': '6.94',
  'preview_pricing': {
    'charge_amount': '9.87',
    'currency': 'USD',
    'is_price_visible': true,
    'sales_status': 'available',
  },
};

KpnDailyCatalog parse(List<dynamic> rows, {String role = 'reseller'}) =>
    KpnDailyCatalog.fromResponse({
      'success': true,
      'provider': 'worldmove',
      'data': rows,
    }, role: role);

void main() {
  test('five durations accepted', () {
    final catalog = parse([
      for (final days in [7, 10, 15, 20, 30]) row(days: days),
    ]);

    expect(catalog.offers.length, 5);
  });

  test('central price used instead of supplier cost', () {
    expect(parse([row()]).offers.single.amountUsd, '9.87');
  });

  test('released offer can be selected', () {
    expect(parse([row()]).offers.single.purchaseEnabled, isTrue);
  });

  test('dealer catalog accepted', () {
    expect(parse([row()], role: 'dealer').offers.length, 1);
  });

  test('client catalog blocked', () {
    expect(parse([row()], role: 'client').offers, isEmpty);
  });

  test('admin partner catalog blocked', () {
    expect(parse([row()], role: 'admin').offers, isEmpty);
  });

  test('hidden central price never exposes cost', () {
    final data = row();

    (data['preview_pricing'] as Map)['is_price_visible'] = false;

    expect(parse([data]).offers, isEmpty);
  });

  test('missing central price rejected', () {
    final data = row()..remove('preview_pricing');

    expect(parse([data]).offers, isEmpty);
  });

  test('invalid USD amounts rejected', () {
    for (final amount in ['0', '-1', 'NaN', 'Infinity', '9.871']) {
      final data = row();

      (data['preview_pricing'] as Map)['charge_amount'] = amount;

      expect(parse([data]).offers, isEmpty);
    }
  });

  test('incorrect wallet currency rejected', () {
    final data = row();

    (data['preview_pricing'] as Map)['currency'] = 'EUR';

    expect(parse([data]).offers, isEmpty);
  });

  test('fixed quota package rejected', () {
    expect(parse([row()..['id'] = 'WM-EU-B-30GB']).offers, isEmpty);
  });

  test('raw supplier SKU rejected', () {
    expect(parse([row()..['id'] = 'WM-EU-B-10GB']).offers, isEmpty);
  });

  test('eSIM row rejected', () {
    expect(parse([row()..['is_esim'] = true]).offers, isEmpty);
  });

  test('incorrect quota rejected', () {
    expect(parse([row()..['daily_high_speed_gb'] = 20]).offers, isEmpty);
  });

  test('incorrect duration rejected', () {
    expect(parse([row()..['validity_days'] = 30]).offers, isEmpty);
  });

  test('duplicate SKU rejected', () {
    expect(parse([row(), row()]).offers, isEmpty);
  });

  for (final field in [
    'purchase_enabled',
    'checkout_enabled',
    'is_available',
    'stock',
  ]) {
    test('$field false prevents purchase', () {
      expect(
        parse([row()..[field] = false]).offers.single.purchaseEnabled,
        isFalse,
      );
    });
  }

  test('preview is not purchasable', () {
    expect(
      parse([row()..['catalog_preview'] = true]).offers.single.purchaseEnabled,
      isFalse,
    );
  });

  test('out of stock offer cannot purchase', () {
    expect(
      parse([row()..['is_out_of_stock'] = true]).offers.single.purchaseEnabled,
      isFalse,
    );
  });

  test('blocked central sales status prevents purchase', () {
    final data = row();

    (data['preview_pricing'] as Map)['sales_status'] = 'out_of_stock';

    expect(parse([data]).offers.single.purchaseEnabled, isFalse);
  });
}
