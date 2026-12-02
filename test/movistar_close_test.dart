import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/movistar/movistar_recovery.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_close_repository.dart';

MovistarRecovery order({
  String state = 'delivered',
  bool qrReady = true,
  bool executionExists = true,
  int? executionId = 8,
  int? orderId = 9,
}) => MovistarRecovery(
  state: state,
  intentId: 7,
  executionExists: executionExists,
  qrReady: qrReady,
  executionId: executionId,
  orderId: orderId,
);

void main() {
  test('delivered order can close', () {
    expect(MovistarCloseRepository.canClose(order()), isTrue);
  });

  test('refunded order can close', () {
    expect(
      MovistarCloseRepository.canClose(
        order(state: 'refunded', qrReady: false),
      ),
      isTrue,
    );
  });

  for (final state in [
    'intent_only',
    'paid_pending_submit',
    'submitting',
    'uncertain',
    'failed',
    'unknown',
  ]) {
    test('$state cannot close', () {
      expect(
        MovistarCloseRepository.canClose(order(state: state, qrReady: false)),
        isFalse,
      );
    });
  }

  test('delivered without QR cannot close', () {
    expect(MovistarCloseRepository.canClose(order(qrReady: false)), isFalse);
  });

  test('missing execution cannot close', () {
    expect(
      MovistarCloseRepository.canClose(order(executionExists: false)),
      isFalse,
    );
  });

  test('missing execution ID cannot close', () {
    expect(MovistarCloseRepository.canClose(order(executionId: null)), isFalse);
  });

  test('missing order ID cannot close', () {
    expect(MovistarCloseRepository.canClose(order(orderId: null)), isFalse);
  });

  test('refunded order with QR ready cannot close', () {
    expect(MovistarCloseRepository.canClose(order(state: 'refunded')), isFalse);
  });
}
