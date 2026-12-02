import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/checkout/llamaya_order_result.dart';
import 'package:roam2world_mobile_flutter/features/checkout/llamaya_result_adapter.dart';

LlamayaOrderResult receipt({
  String status = 'completed',
  String type = 'esim',
  String amount = '16.41',
  String? qr = 'LPA:1\$test.example.com\$TEST',
  String? esimId = '200',
}) {
  return LlamayaOrderResult(
    reference: 'TEST-001',
    orderId: '100',
    orderNumber: 'TEST-100',
    status: status,
    amountUsd: amount,
    simType: type,
    esimId: esimId,
    activationCode: qr,
  );
}

void main() {
  convert(LlamayaOrderResult result) =>
      LlamayaResultAdapter.convert(result, packageName: 'Llamaya 25GB 28 Days');

  test('completed eSIM enables QR delivery', () {
    final result = convert(receipt());

    expect(result.isCompleted, isTrue);
    expect(result.hasReadyQr, isTrue);
    expect(result.currency, 'USD');
    expect(result.totalAmount, 16.41);
  });

  test('completed eSIM without QR remains processing', () {
    final result = convert(receipt(qr: null));

    expect(result.isPending, isTrue);
    expect(result.hasReadyQr, isFalse);
  });

  test('review required does not expose QR', () {
    final result = convert(receipt(status: 'review_required'));

    expect(result.isPending, isTrue);
    expect(result.activationCode, isNull);
    expect(result.hasReadyQr, isFalse);
  });

  test('paid order remains processing', () {
    final result = convert(receipt(status: 'paid'));

    expect(result.isPending, isTrue);
    expect(result.hasReadyQr, isFalse);
  });

  test('refunded order is not delivered', () {
    final result = convert(receipt(status: 'refunded'));

    expect(result.isFailed, isTrue);
    expect(result.hasReadyQr, isFalse);
  });

  test('physical SIM completion does not expose QR', () {
    final result = convert(receipt(type: 'sim'));

    expect(result.isCompleted, isTrue);
    expect(result.hasReadyQr, isFalse);
    expect(result.activationCode, isNull);
  });

  test('unlinked physical SIM remains processing', () {
    final result = convert(receipt(type: 'sim', esimId: null));

    expect(result.isPending, isTrue);
  });

  test('invalid financial receipt is rejected', () {
    for (final amount in ['0', '-1', 'NaN', 'Infinity']) {
      expect(() => convert(receipt(amount: amount)), throwsStateError);
    }
  });
}
