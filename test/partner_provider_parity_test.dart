import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/pluscell/pluscell_catalog.dart';
import 'package:roam2world_mobile_flutter/features/esims/partner_usage_repository.dart';

Map<String, dynamic> offer() => {
  'id': 'test-pluscell-plan',
  'channel_dataplan_id': 'test-pluscell-plan',
  'provider': 'tsim',
  'operatorId': 'balcell',
  'operatorName': 'Pluscell',
  'type': 'esim',
  'package_type': 'esim',
  'currency': 'USD',
  'price': '12.50',
  'data_gb': 20,
  'validity_days': 30,
  'is_price_visible': true,
  'is_available': true,
  'stock': true,
  'purchase_enabled': true,
  'sales_status': 'available',
};

PluscellCatalog catalog(List rows) =>
    PluscellCatalog.fromResponse({'success': true, 'data': rows});

Map<String, dynamic> usage() => {
  'provider': 'tiekom',
  'source': 'tiekom_consumolinea',
  'used_gb': '1.4482',
  'remaining_gb': null,
  'usage_verified': true,
  'is_live_read': true,
};

void main() {
  test('valid Pluscell offer', () {
    final result = catalog([offer()]).offers.single;

    expect(result.amountUsd, '12.50');
    expect(result.dataGb, 20);
    expect(result.purchaseEnabled, isTrue);
  });

  test('duplicate SKU excluded', () {
    expect(catalog([offer(), offer()]).offers, isEmpty);
  });

  for (final field in [
    'purchase_enabled',
    'stock',
    'is_available',
    'governance_available',
  ]) {
    test('$field false prevents purchase', () {
      final result = catalog([offer()..[field] = false]).offers.single;

      expect(result.purchaseEnabled, isFalse);
    });
  }

  test('hidden price excluded', () {
    expect(catalog([offer()..['is_price_visible'] = false]).offers, isEmpty);
  });

  test('physical SIM excluded', () {
    expect(catalog([offer()..['type'] = 'sim']).offers, isEmpty);
  });

  test('different operator excluded', () {
    expect(catalog([offer()..['operatorName'] = 'Other']).offers, isEmpty);
  });

  test('wrong currency excluded', () {
    expect(catalog([offer()..['currency'] = 'EUR']).offers, isEmpty);
  });

  for (final price in ['NaN', 'Infinity', '-1', '0', '1.001']) {
    test('invalid price $price excluded', () {
      expect(catalog([offer()..['price'] = price]).offers, isEmpty);
    });
  }

  test('disabled catalog rejected', () {
    expect(
      () => PluscellCatalog.fromResponse({'success': false, 'data': []}),
      throwsStateError,
    );
  });

  test('MasOrange verified consumption', () {
    final result = PartnerUsageResult.masOrange(usage());

    expect(result.usedGb, 1.4482);
    expect(result.remainingGb, isNull);
    expect(result.scope, 'Month to date');
  });

  test('MasOrange unverified usage rejected', () {
    expect(
      () => PartnerUsageResult.masOrange(usage()..['usage_verified'] = false),
      throwsStateError,
    );
  });

  test('MasOrange stale response rejected', () {
    expect(
      () => PartnerUsageResult.masOrange(usage()..['is_live_read'] = false),
      throwsStateError,
    );
  });

  test('MasOrange negative usage rejected', () {
    expect(
      () => PartnerUsageResult.masOrange(usage()..['used_gb'] = '-1'),
      throwsStateError,
    );
  });

  test('MasOrange remaining data is not inferred', () {
    final result = PartnerUsageResult.masOrange(
      usage()..['remaining_gb'] = '999',
    );

    expect(result.remainingGb, isNull);
  });
}
