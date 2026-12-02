import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_status.dart';

Map<String, dynamic> response({
  String state = 'completed',
  bool unlock = true,
}) => {
  'success': true,
  'order_id': 1016,
  'order_status': state,
  'unlock_allowed': unlock,
};

void main() {
  test('completed reconciled order can close', () {
    final result = KpnDailyStatus.fromResponse(response());

    expect(result.canClose, isTrue);
    expect(result.requiresReview, isFalse);
  });

  test('completed but unreconciled order stays locked', () {
    final result = KpnDailyStatus.fromResponse(response(unlock: false));

    expect(result.canClose, isFalse);
  });

  test('verified cancelled order can close', () {
    final result = KpnDailyStatus.fromResponse(response(state: 'cancelled'));

    expect(result.canClose, isTrue);
  });

  test('unverified cancellation stays locked', () {
    final result = KpnDailyStatus.fromResponse(
      response(state: 'cancelled', unlock: false),
    );

    expect(result.canClose, isFalse);
  });

  for (final state in [
    'pending',
    'processing',
    'failed',
    'refunded',
    'uncertain',
  ]) {
    test('$state order remains locked', () {
      final result = KpnDailyStatus.fromResponse(
        response(state: state, unlock: false),
      );

      expect(result.canClose, isFalse);
      expect(result.requiresReview, isTrue);
    });

    test('$state unsafe unlock rejected', () {
      expect(
        () => KpnDailyStatus.fromResponse(response(state: state)),
        throwsStateError,
      );
    });
  }

  test('missing order cannot unlock SIM', () {
    expect(
      () => KpnDailyStatus.fromResponse({
        'success': false,
        'unlock_allowed': false,
      }),
      throwsStateError,
    );
  });

  test('invalid order ID rejected', () {
    expect(
      () => KpnDailyStatus.fromResponse(response()..['order_id'] = 0),
      throwsStateError,
    );
  });

  test('missing unlock permission rejected', () {
    expect(
      () => KpnDailyStatus.fromResponse(response()..remove('unlock_allowed')),
      throwsStateError,
    );
  });

  test('string unlock permission rejected', () {
    expect(
      () =>
          KpnDailyStatus.fromResponse(response()..['unlock_allowed'] = 'true'),
      throwsStateError,
    );
  });
}
