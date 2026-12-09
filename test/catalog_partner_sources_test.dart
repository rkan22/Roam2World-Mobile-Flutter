import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/packages_repository.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

void main() {
  test('partner price is preserved but dedicated checkout stays blocked', () {
    final catalog = PackageCatalog.fromPartnerResponse(
      {
        'data': [
          {
            'id': 'LYCA-ESIM-25',
            'display_brand': 'Lyca',
            'data_gb': 25,
            'validity_days': 28,
            'price': '15.00',
            'currency': 'EUR',
            'is_price_visible': true,
            'is_available': true,
          },
          {'id': 'hidden', 'sales_status': 'hidden', 'price': 99},
        ],
      },
      provider: 'activationsim',
      displayProvider: 'Llamaya',
    );
    final item = catalog.packages.single;
    expect(item.operatorKey, 'llamaya');
    expect(item.price, 15);
    expect(item.currency, 'EUR');
    expect(item.isPriceAvailable, isTrue);
    expect(item.canPurchase, isFalse);
    expect(item.withPrice(20).canPurchase, isFalse);
  });

  test('physical OTA requires a verified physical catalog row', () {
    final catalog = PackageCatalog.fromPartnerResponse(
      {
        'products': [
          {
            'id': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            'physical_ota_catalog': true,
            'operatorId': 'pluscell',
            'price': '6.90',
            'is_price_visible': true,
          },
          {'id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'},
        ],
      },
      provider: 'tsim',
      displayProvider: 'Pluscell',
      physicalOta: true,
    );
    final item = catalog.packages.single;
    expect(item.packageType, 'simcard');
    expect(item.operatorKey, 'balcell');
    expect(item.canPurchase, isFalse);
  });

  test('supplier cost is not a visible partner price', () {
    final catalog = PackageCatalog.fromPartnerResponse(
      {
        'data': [
          {'id': 'sku', 'price': 8, 'is_price_visible': false},
        ],
      },
      provider: 'tsim',
      displayProvider: 'Pluscell',
    );
    expect(catalog.packages.single.price, 0);
    expect(catalog.packages.single.canPurchase, isFalse);
  });
  test('TGT is excluded from mobile sales catalog but other providers remain', () {
    for (final provider in ['tgt', 'TGT', ' T.G.T ']) {
      final item = MobilePackage.fromJson({'id': 'E-185-ES-test', 'provider': provider});
      expect(mobileCatalogProviderAllowed(item), isFalse);
    }
    for (final provider in ['worldmove', 'tsim', 'cxtravel', 'airhub', 'activationsim', 'tiekom', 'flexnet', 'manual']) {
      final item = MobilePackage.fromJson({'id': 'test', 'provider': provider});
      expect(mobileCatalogProviderAllowed(item), isTrue);
    }
  });

}
