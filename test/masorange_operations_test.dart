import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/masorange/masorange_operations.dart';

Map<String, dynamic> state({bool funded = false}) => {
  'success': true,
  'provider': 'tiekom',
  'order_id': 1200,
  'order_status': 'pending',
  'ledger_state': funded ? 'reserved' : 'unfunded',
  'exact_debit_pair': funded,
  'activation_attempt_exists': false,
  'payment_record_exists': false,
  'manual_review_required': false,
  'mobile_payment_enabled': true,
  'mobile_activation_enabled': true,
};

void main() {
  test('payment disabled by default', () {
    expect(MasOrangeOperations.paymentEnabled, isFalse);
  });

  test('activation disabled by default', () {
    expect(MasOrangeOperations.activationEnabled, isFalse);
  });

  test('eligible unfunded order', () {
    expect(MasOrangeOperations.canFund(state()), isTrue);
  });

  test('funded order cannot be charged again', () {
    expect(MasOrangeOperations.canFund(state(funded: true)), isFalse);
  });

  test('unfunded activation blocked', () {
    expect(MasOrangeOperations.canActivate(state()), isFalse);
  });

  test('exact funded order eligible for activation', () {
    expect(MasOrangeOperations.canActivate(state(funded: true)), isTrue);
  });

  final blockers = <String, dynamic>{
    'success': false,
    'provider': 'other',
    'order_status': 'completed',
    'activation_attempt_exists': true,
    'payment_record_exists': true,
    'manual_review_required': true,
    'ledger_state': 'review_required',
  };

  for (final item in blockers.entries) {
    test('funding ${item.key} blocked', () {
      expect(
        MasOrangeOperations.canFund(state()..[item.key] = item.value),
        isFalse,
      );
    });

    test('activation ${item.key} blocked', () {
      expect(
        MasOrangeOperations.canActivate(
          state(funded: true)..[item.key] = item.value,
        ),
        isFalse,
      );
    });
  }

  test('server payment permission required', () {
    expect(
      MasOrangeOperations.canFund(state()..['mobile_payment_enabled'] = false),
      isFalse,
    );
  });

  test('server activation permission required', () {
    expect(
      MasOrangeOperations.canActivate(
        state(funded: true)..['mobile_activation_enabled'] = false,
      ),
      isFalse,
    );
  });

  test('partial ledger blocks activation', () {
    expect(
      MasOrangeOperations.canActivate(
        state(funded: true)..['exact_debit_pair'] = false,
      ),
      isFalse,
    );
  });

  test('missing order ID rejected', () {
    expect(() => MasOrangeOperations.orderId({}), throwsStateError);
  });

  test('invalid order ID rejected', () {
    expect(
      () => MasOrangeOperations.orderId({'order_id': 0}),
      throwsStateError,
    );
  });
}
