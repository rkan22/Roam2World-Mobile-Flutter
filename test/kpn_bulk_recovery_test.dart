import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_bulk_repository.dart';

const batch = 'kpn-mobile-0123456789abcdef0123456789abcdef';
const sim = '89310000000000000001';

Map<String, dynamic> status() => {
  'success': true,
  'order_id': 1016,
  'order_status': 'completed',
  'unlock_allowed': true,
};

KpnBulkRecoveryRow parse(dynamic raw) => KpnBulkRepository.parseRecoveryRow(
  raw,
  iccid: sim,
  reference: KpnBulkRepository.rowReference(batch, 0),
);

void main() {
  test('stable reference', () {
    expect(
      KpnBulkRepository.rowReference(batch, 0),
      KpnBulkRepository.rowReference(batch, 0),
    );
  });

  test('unique row references', () {
    expect(
      KpnBulkRepository.rowReference(batch, 0),
      isNot(KpnBulkRepository.rowReference(batch, 1)),
    );
  });

  test('invalid batch rejected', () {
    expect(
      () => KpnBulkRepository.rowReference('invalid', 0),
      throwsStateError,
    );
  });

  test('negative index rejected', () {
    expect(() => KpnBulkRepository.rowReference(batch, -1), throwsStateError);
  });

  test('index limit enforced', () {
    expect(() => KpnBulkRepository.rowReference(batch, 100), throwsStateError);
  });

  test('verified completed order', () {
    expect(parse(status()).canClose, isTrue);
  });

  test('unverified completed order blocked', () {
    expect(parse(status()..['unlock_allowed'] = false).canClose, isFalse);
  });

  test('verified cancellation', () {
    expect(parse(status()..['order_status'] = 'cancelled').canClose, isTrue);
  });

  test('unverified cancellation blocked', () {
    final raw = status()
      ..['order_status'] = 'cancelled'
      ..['unlock_allowed'] = false;

    expect(parse(raw).canClose, isFalse);
  });

  test('processing unlock rejected', () {
    expect(
      () => parse(status()..['order_status'] = 'processing'),
      throwsStateError,
    );
  });

  test('invalid order ID rejected', () {
    expect(() => parse(status()..['order_id'] = 0), throwsStateError);
  });

  test('missing order cannot unlock', () {
    expect(() => parse({'success': false}), throwsStateError);
  });

  test('empty batch cannot close', () {
    expect(const KpnBulkRecovery(batchId: batch, rows: []).canClose, isFalse);
  });

  test('verified batch closes', () {
    final result = KpnBulkRecovery(batchId: batch, rows: [parse(status())]);

    expect(result.canClose, isTrue);
    expect(result.completed, 1);
    expect(result.unresolved, 0);
  });

  test('unresolved row blocks entire batch', () {
    final result = KpnBulkRecovery(
      batchId: batch,
      rows: [
        parse(status()),
        const KpnBulkRecoveryRow(
          iccid: '89310000000000000002',
          reference: 'unknown',
          state: 'review_required',
          orderId: null,
          unlockAllowed: false,
        ),
      ],
    );

    expect(result.canClose, isFalse);
    expect(result.unresolved, 1);
  });

  test('duplicate financial order blocks closure', () {
    final result = KpnBulkRecovery(
      batchId: batch,
      rows: [parse(status()), parse(status())],
    );

    expect(result.canClose, isFalse);
  });
}
