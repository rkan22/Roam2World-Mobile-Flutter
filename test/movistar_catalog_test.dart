import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/packages/movistar_catalog.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

Map<String, dynamic> row({
  String id = 'MOVISTAR-UNL-EUROPE-PLUS-7D',
  int days = 7,
  String price = '20.00',
}) => {
  'package_id': id,
  'product_name': 'Movistar Europe Plus',
  'operator_name': 'Movistar',
  'provider': 'activationsim',
  'product_type': 'esim',
  'data_unlimited': true,
  'validity_days': days,
  'currency': 'EUR',
  'price': price,
  'is_price_visible': true,
  'is_available': true,
  'purchase_enabled': true,
  'supplier_cost_verified': true,
  'sales_status': 'available',
  'coverage_verified': true,
  'coverage_countries': ['ES', 'FR', 'DE'],
};

PackageCatalog parse(
  List<Map<String, dynamic>> rows, {
  String role = 'reseller',
  bool enabled = true,
}) => MovistarCatalog.fromResponse({
  'data': rows,
  'purchase_enabled': enabled,
}, role: role);

void main() {
  test('approved Movistar package is accepted', () {
    final result = parse([row()]);

    expect(result.packages.length, 1);
    expect(result.packages.single.provider, 'movistar_api');
    expect(result.packages.single.displayProvider, 'Movistar');
  });

  test('EUR contract price is preserved', () {
    final result = parse([row()]).packages.single;

    expect(result.price, 20);
    expect(result.currency, 'EUR');
  });

  test('USD wallet charge is not invented', () {
    final result = parse([row()]).packages.single;

    expect(result.hasValidWalletCharge, isFalse);
  });

  test('7 14 and 28 day products are supported', () {
    final result = parse([
      row(days: 7),
      row(id: 'MOVISTAR-UNL-EUROPE-PLUS-14D', days: 14),
      row(id: 'MOVISTAR-UNL-AFRICA-28D', days: 28),
    ]);

    expect(result.packages.length, 3);
  });

  test('coming soon product is hidden', () {
    final data = row()..['sales_status'] = 'coming_soon';

    expect(parse([data]).packages, isEmpty);
  });

  test('disabled sales are hidden', () {
    expect(parse([row()], enabled: false).packages, isEmpty);
  });

  test('disabled individual product is hidden', () {
    final data = row()..['purchase_enabled'] = false;

    expect(parse([data]).packages, isEmpty);
  });

  test('hidden central price blocks package', () {
    final data = row()..['is_price_visible'] = false;

    expect(parse([data]).packages, isEmpty);
  });

  test('unverified supplier cost blocks package', () {
    final data = row()..['supplier_cost_verified'] = false;

    expect(parse([data]).packages, isEmpty);
  });

  test('unverified short-plan coverage blocks package', () {
    final data = row()..['coverage_verified'] = false;

    expect(parse([data]).packages, isEmpty);
  });

  test('invalid price is rejected', () {
    for (final price in ['0', '-1', 'NaN', 'Infinity']) {
      expect(parse([row(price: price)]).packages, isEmpty);
    }
  });

  test('Llamaya product cannot enter Movistar catalog', () {
    final data = row()..['operator_name'] = 'Llamaya';

    expect(parse([data]).packages, isEmpty);
  });

  test('duplicate products are removed', () {
    expect(parse([row(), row()]).packages.length, 1);
  });

  test('dealer catalog is supported', () {
    expect(parse([row()], role: 'dealer').packages.length, 1);
  });

  test('client role is excluded', () {
    expect(parse([row()], role: 'client').packages, isEmpty);
  });
}
