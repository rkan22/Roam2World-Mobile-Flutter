import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/cxtravel_catalog.dart';

Map<String, dynamic> product() => {
  'sku': 'Pe_TEST_25',
  'name': 'Llamaya 25GB 27 Days',
  'kind': 'esim',
  'operator': 'Llamaya',
  'duration_days': 27,
  'sales_status': 'available',
  'catalog_visible': false,
  'checkout_enabled': false,
  'reseller_buy_price_eur': '15.00',
  'dealer_price_eur': '17.00',
  'commercial_offer': {
    'sku': 'Pe_TEST_25',
    'purchase_enabled': true,
    'charge_amount': '16.41',
    'charge_currency': 'USD',
    'activation_type': 2,
  },
  'network_details': {
    'activation_type': 2,
    'activation_date_required': true,
    'qr_delivery': 'later',
  },
};

void main() {
  test('approved reseller product uses reseller EUR price', () {
    final result = CxTravelCatalog.fromResponse({
      'products': [product()],
    }, role: 'reseller');

    final item = result.packages.single;

    expect(item.provider, 'cxtravel');
    expect(item.displayProvider, 'Llamaya');
    expect(item.id, 'Pe_TEST_25');
    expect(item.price, 15);
    expect(item.currency, 'EUR');
    expect(item.activationDateRequired, isTrue);
  });

  test('approved dealer product uses dealer EUR price', () {
    final result = CxTravelCatalog.fromResponse({
      'products': [product()],
    }, role: 'dealer');

    expect(result.packages.single.price, 17);
  });

  test('draft without commercial offer is hidden', () {
    final row = product()..remove('commercial_offer');

    final result = CxTravelCatalog.fromResponse({
      'products': [row],
    }, role: 'reseller');

    expect(result.packages, isEmpty);
  });

  test('disabled commercial offer is hidden', () {
    final row = product();
    row['commercial_offer']['purchase_enabled'] = false;

    expect(
      CxTravelCatalog.fromResponse({
        'products': [row],
      }, role: 'reseller').packages,
      isEmpty,
    );
  });

  test('out of stock product is hidden', () {
    final row = product()..['sales_status'] = 'out_of_stock';

    expect(
      CxTravelCatalog.fromResponse({
        'products': [row],
      }, role: 'reseller').packages,
      isEmpty,
    );
  });

  test('supplier test product is hidden', () {
    final row = product()..['test_order'] = true;

    expect(
      CxTravelCatalog.fromResponse({
        'products': [row],
      }, role: 'reseller').packages,
      isEmpty,
    );
  });

  test('invalid price is rejected', () {
    for (final price in ['0', '-1', 'NaN', 'Infinity']) {
      final row = product()..['reseller_buy_price_eur'] = price;

      expect(
        CxTravelCatalog.fromResponse({
          'products': [row],
        }, role: 'reseller').packages,
        isEmpty,
      );
    }
  });

  test('commercial offer SKU mismatch is rejected', () {
    final row = product();
    row['commercial_offer']['sku'] = 'WRONG-SKU';

    expect(
      CxTravelCatalog.fromResponse({
        'products': [row],
      }, role: 'reseller').packages,
      isEmpty,
    );
  });

  test('unsupported account role is rejected', () {
    expect(
      CxTravelCatalog.fromResponse({
        'products': [product()],
      }, role: 'client').packages,
      isEmpty,
    );
  });

  test('duplicate SKU appears only once', () {
    expect(
      CxTravelCatalog.fromResponse({
        'products': [product(), product()],
      }, role: 'reseller').packages,
      hasLength(1),
    );
  });

  test('activation metadata mismatch is rejected', () {
    final row = product();
    row['network_details']['activation_date_required'] = false;

    expect(
      CxTravelCatalog.fromResponse({
        'products': [row],
      }, role: 'reseller').packages,
      isEmpty,
    );
  });
}
