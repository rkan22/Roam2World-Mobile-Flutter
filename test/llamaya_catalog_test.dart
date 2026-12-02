import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/llamaya_catalog.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

Map<String, dynamic> product({
  int gb = 25,
  String type = 'esim',
  String brand = 'Llamaya',
}) => {
  'id': 'LLAMAYA-$type-$gb',
  'provider': 'activationsim',
  'display_brand': brand,
  'name': 'Llamaya $gb GB',
  'data_gb': '$gb',
  'data_unlimited': false,
  'validity_days': 28,
  'package_type': type,
  'price': '16.41',
  'currency': 'USD',
  'is_price_visible': true,
  'is_available': true,
  'catalog_status': 'active',
  'requires_identity_collection': true,
};

void main() {
  List<MobilePackage> parse(List<Map<String, dynamic>> rows, {String role = 'reseller'}) =>
      LlamayaCatalog.fromResponse({
        'success': true,
        'data': rows,
      }, role: role).packages;

  test('accepts six approved eSIM capacities', () {
    final rows = [
      25,
      50,
      80,
      160,
      240,
      320,
    ].map((gb) => product(gb: gb)).toList();

    expect(parse(rows).length, 6);
  });

  test('accepts three approved physical SIM capacities', () {
    final rows = [
      25,
      50,
      80,
    ].map((gb) => product(gb: gb, type: 'simcard')).toList();

    expect(parse(rows).length, 3);
  });

  test('rejects unsupported physical capacity', () {
    expect(parse([product(gb: 160, type: 'simcard')]), isEmpty);
  });

  test('320GB remains a finite allowance', () {
    final item = parse([product(gb: 320)]).single;
    expect(item.dataGb, 320);
  });

  test('preserves authoritative USD amount', () {
    final item = parse([product()]).single;

    expect(item.walletChargeAmount, '16.41');
    expect(item.walletChargeCurrency, 'USD');
    expect(item.price, 16.41);
    expect(item.currency, 'USD');
  });

  test('unavailable products are excluded', () {
    final row = product()..['is_available'] = false;
    expect(parse([row]), isEmpty);
  });

  test('hidden prices are excluded', () {
    final row = product()..['is_price_visible'] = false;
    expect(parse([row]), isEmpty);
  });

  test('invalid prices are excluded', () {
    for (final price in ['0', '-5', 'NaN', 'Infinity']) {
      final row = product()..['price'] = price;
      expect(parse([row]), isEmpty);
    }
  });

  test('pending review products are excluded', () {
    final row = product()..['catalog_status'] = 'pending_review';
    expect(parse([row]), isEmpty);
  });

  test('Movistar is not included in Llamaya catalog', () {
    expect(parse([product(brand: 'Movistar')]), isEmpty);
  });

  test('dealer catalog is supported', () {
    expect(parse([product()], role: 'dealer').length, 1);
  });

  test('unsupported account role is rejected', () {
    expect(parse([product()], role: 'client'), isEmpty);
  });

  test('duplicate products are removed', () {
    expect(parse([product(), product()]).length, 1);
  });

  test('identity collection cannot be bypassed', () {
    final row = product()..['requires_identity_collection'] = false;
    expect(parse([row]), isEmpty);
  });
}
