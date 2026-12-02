import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/masorange/masorange_catalog.dart';
import 'package:roam2world_mobile_flutter/features/masorange/masorange_drafts.dart';

Map<String, dynamic> expected() => {
  'client_id': 219,
  'supplier_code': 'ALV1eSIM',
  'client_order_id': 'masorange-test-reference',
  'expected_price_eur': '35.00',
};

Map<String, dynamic> response() => {
  'success': true,
  'draft_id': 10,
  'client_order_id': 'masorange-test-reference',
  'client_id': 219,
  'supplier_code': 'ALV1eSIM',
  'currency': 'EUR',
  'selling_price_eur': '35.00',
  'status': 'blocked',
  'financial_order_created': false,
  'funds_reserved': false,
  'supplier_activation_sent': false,
  'checkout_enabled': false,
};

void main() {
  test('valid non-billable eSIM draft', () {
    final result = MasOrangeDrafts.validateDraft(response(), expected());

    expect(result['draft_id'], 10);
  });

  final invalid = <String, dynamic>{
    'success': false,
    'draft_id': 0,
    'client_order_id': 'different-reference',
    'client_id': 220,
    'supplier_code': 'ALV2eSIM',
    'currency': 'USD',
    'selling_price_eur': '36.00',
    'status': 'completed',
    'financial_order_created': true,
    'funds_reserved': true,
    'supplier_activation_sent': true,
    'checkout_enabled': true,
  };

  for (final item in invalid.entries) {
    test('${item.key} mismatch blocked', () {
      expect(
        () => MasOrangeDrafts.validateDraft(
          response()..[item.key] = item.value,
          expected(),
        ),
        throwsStateError,
      );
    });
  }

  test('valid physical draft', () {
    final input = expected()
      ..['supplier_code'] = 'ALV1'
      ..['inventory_id'] = 833;

    final output = response()
      ..['supplier_code'] = 'ALV1'
      ..['inventory_id'] = 833
      ..['order_created'] = false;

    expect(MasOrangeDrafts.validateDraft(output, input)['inventory_id'], 833);
  });

  test('incorrect physical inventory blocked', () {
    final input = expected()..['inventory_id'] = 833;

    final output = response()
      ..['inventory_id'] = 834
      ..['order_created'] = false;

    expect(
      () => MasOrangeDrafts.validateDraft(output, input),
      throwsStateError,
    );
  });

  test('physical financial order creation blocked', () {
    final input = expected()..['inventory_id'] = 833;

    final output = response()
      ..['inventory_id'] = 833
      ..['order_created'] = true;

    expect(
      () => MasOrangeDrafts.validateDraft(output, input),
      throwsStateError,
    );
  });

  test('EUR cents precision', () {
    expect(MasOrangeCatalog.cents('35.00'), 3500);
    expect(MasOrangeCatalog.cents('35'), 3500);
  });

  test('invalid EUR amount blocked', () {
    for (final amount in ['0', '-1', 'NaN', 'Infinity', '1.001']) {
      expect(() => MasOrangeCatalog.cents(amount), throwsStateError);
    }
  });

  test('draft creation disabled by default', () {
    expect(MasOrangeDrafts.draftEnabled, isFalse);
  });
}
