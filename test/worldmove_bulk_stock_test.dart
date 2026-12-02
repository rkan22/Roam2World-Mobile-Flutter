import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/worldmove/worldmove_bulk_repository.dart';
import 'package:roam2world_mobile_flutter/features/sim_stock/sim_stock_repository.dart';

const sim = '89310000000000000001';
const sku = 'WM-EU-C-20GB';

Map<String, dynamic> quote() => {
  'success': true,
  'provider': 'worldmove',
  'read_only': true,
  'validate_only': true,
  'funds_reserved': false,
  'supplier_purchase_sent': false,
  'checkout_enabled': false,
  'currency': 'USD',
  'count': 1,
  'valid_count': 1,
  'quoted_total_usd': '18.50',
  'results': [
    {
      'index': 0,
      'simNum': sim,
      'wmproductId': sku,
      'success': true,
      'status': 'valid',
      'currency': 'USD',
      'client_id': 219,
      'quoted_charge_usd': '18.50',
    },
  ],
};

Map<String, dynamic> stock() => {
  'success': true,
  'read_only': true,
  'count': 1,
  'truncated': false,
  'data': [
    {
      'id': 833,
      'iccid': sim,
      'provider': 'worldmove',
      'status': 'available',
      'client_id': null,
      'package_type': 'physical',
    },
  ],
};

void main() {
  test('single ICCID accepted', () {
    expect(WorldmoveBulkRepository.parseIccids(sim), [sim]);
  });

  test('duplicate ICCID rejected', () {
    expect(
      () => WorldmoveBulkRepository.parseIccids('$sim\n$sim'),
      throwsStateError,
    );
  });

  test('invalid ICCID rejected', () {
    expect(() => WorldmoveBulkRepository.parseIccids('123'), throwsStateError);
  });

  test('exact batch total accepted', () {
    expect(
      WorldmoveBulkRepository.parsePreview(quote(), [
        sim,
      ], sku)['quoted_total_usd'],
      '18.50',
    );
  });

  final invalid = <String, dynamic>{
    'quoted_total_usd': '18.51',
    'checkout_enabled': true,
    'funds_reserved': true,
    'supplier_purchase_sent': true,
    'count': 2,
    'valid_count': 0,
    'currency': 'EUR',
    'read_only': false,
    'validate_only': false,
  };

  for (final item in invalid.entries) {
    test('bulk ${item.key} rejected', () {
      expect(
        () => WorldmoveBulkRepository.parsePreview(
          quote()..[item.key] = item.value,
          [sim],
          sku,
        ),
        throwsStateError,
      );
    });
  }

  test('stock identity accepted', () {
    final result = SimStockRepository.parse(stock());

    expect(result.items.single.id, 833);
    expect(result.items.single.iccid, sim);
  });

  test('duplicate inventory rejected', () {
    final data = stock();
    final row = (data['data'] as List).single;

    data['data'] = [row, row];
    data['count'] = 2;

    expect(() => SimStockRepository.parse(data), throwsStateError);
  });

  test('incorrect stock count rejected', () {
    expect(
      () => SimStockRepository.parse(stock()..['count'] = 2),
      throwsStateError,
    );
  });

  test('nonphysical inventory rejected', () {
    final data = stock();

    (data['data'] as List).single['package_type'] = 'esim';

    expect(() => SimStockRepository.parse(data), throwsStateError);
  });
}
