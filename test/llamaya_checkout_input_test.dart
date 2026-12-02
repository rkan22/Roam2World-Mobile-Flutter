import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/checkout/llamaya_checkout_input.dart';
import 'package:roam2world_mobile_flutter/features/checkout/llamaya_order_result.dart';

LlamayaCheckoutInput makeInput({
  String amount = '16.41',
  bool physical = false,
  String? iccid,
  String nationality = 'TR',
  String reference = 'TEST-001',
  String documentType = 'passport',
}) {
  return LlamayaCheckoutInput(
    productId: 'LLAMAYA-25',
    clientReference: reference,
    expectedAmountUsd: amount,
    name: 'Test',
    surname: 'Customer',
    documentNumber: 'TEST-DOCUMENT',
    identificationType: documentType,
    dateOfBirth: DateTime(1990, 1, 1),
    nationalityId: nationality,
    email: 'test@example.com',
    physicalSim: physical,
    iccid: iccid,
  );
}

Map<String, dynamic> receipt({
  String status = 'completed',
  String reference = 'TEST-001',
  String type = 'esim',
}) => {
  'client_reference': reference,
  'order_id': 100,
  'order_number': 'TEST-100',
  'status': status,
  'sim_type': type,
  'currency': 'USD',
  'amount': '16.41',
  'esim_id': 200,
  'activation_code': 'TEST-QR',
};

void main() {
  test('checkout uses exact backend USD amount', () {
    final data = makeInput().toJson();

    expect(data['expected_amount_usd'], '16.41');
    expect(data['total_periods'], 1);
  });

  test('identity follows backend field names', () {
    final data = makeInput().toJson();
    final customer = data['customer'] as Map;

    expect(customer['name'], 'Test');
    expect(customer['surname'], 'Customer');
    expect(customer['dateOfBirth'], '1990-01-01');
    expect(customer['identificationType'], 'passport');
    expect(customer['nationalityId'], 'TR');
    expect(customer['language'], 'eng');
  });

  test('invalid USD charges are rejected', () {
    for (final amount in ['0', '-1', 'NaN', 'Infinity', '16.411']) {
      expect(() => makeInput(amount: amount).toJson(), throwsArgumentError);
    }
  });

  test('eSIM does not submit physical ICCID', () {
    final data = makeInput().toJson();

    expect((data['customer'] as Map).containsKey('iccId'), isFalse);
  });

  test('physical SIM requires ICCID', () {
    expect(() => makeInput(physical: true).toJson(), throwsArgumentError);
  });

  test('selected physical SIM ICCID is preserved', () {
    const iccid = '8934048123456789012';

    final data = makeInput(physical: true, iccid: iccid).toJson();

    expect((data['customer'] as Map)['iccId'], iccid);
  });

  test('invalid nationality is rejected', () {
    expect(() => makeInput(nationality: 'TUR').toJson(), throwsArgumentError);
  });

  test('invalid document type is rejected', () {
    expect(
      () => makeInput(documentType: 'unknown').toJson(),
      throwsArgumentError,
    );
  });

  test('invalid reference is rejected', () {
    expect(
      () => makeInput(reference: 'invalid/ref').toJson(),
      throwsArgumentError,
    );
  });

  test('completed eSIM exposes QR', () {
    final result = LlamayaOrderResult.fromResponse(
      receipt(),
      expectedReference: 'TEST-001',
    );

    expect(result.hasReadyQr, isTrue);
    expect(result.isDelivered, isTrue);
  });

  test('review required does not expose QR', () {
    final result = LlamayaOrderResult.fromResponse(
      receipt(status: 'review_required'),
      expectedReference: 'TEST-001',
    );

    expect(result.requiresReview, isTrue);
    expect(result.hasReadyQr, isFalse);
    expect(result.activationCode, isNull);
  });

  test('paid is not completed', () {
    final result = LlamayaOrderResult.fromResponse(
      receipt(status: 'paid'),
      expectedReference: 'TEST-001',
    );

    expect(result.isCompleted, isFalse);
    expect(result.isDelivered, isFalse);
  });

  test('refunded order cannot expose QR', () {
    final result = LlamayaOrderResult.fromResponse(
      receipt(status: 'refunded'),
      expectedReference: 'TEST-001',
    );

    expect(result.isRefunded, isTrue);
    expect(result.hasReadyQr, isFalse);
  });

  test('mismatched order reference is rejected', () {
    expect(
      () => LlamayaOrderResult.fromResponse(
        receipt(reference: 'OTHER-ORDER'),
        expectedReference: 'TEST-001',
      ),
      throwsStateError,
    );
  });

  test('physical SIM completion requires linked SIM', () {
    final data = receipt(type: 'sim')..remove('esim_id');

    final result = LlamayaOrderResult.fromResponse(
      data,
      expectedReference: 'TEST-001',
    );

    expect(result.isCompleted, isTrue);
    expect(result.isDelivered, isFalse);
    expect(result.hasReadyQr, isFalse);
  });
}
