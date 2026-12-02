import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/masorange/masorange_delivery_repository.dart';
import 'package:roam2world_mobile_flutter/features/masorange/masorange_finance_repository.dart';

Map<String, dynamic> draft() => {
  'draft_id': 10,
  'client_id': 219,
  'supplier_code': 'ALV1eSIM',
  'client_order_id': 'masorange-test-reference',
  'selling_price_eur': '35.00',
};

Map<String, dynamic> finance() => {
  'success': true,
  'provider': 'tiekom',
  'read_only': true,
  'sim_type': 'esim',
  'draft_id': 10,
  'order_id': 1200,
  'client_id': 219,
  'supplier_code': 'ALV1eSIM',
  'client_order_id': 'masorange-test-reference',
  'selling_price_eur': '35.00',
  'wallet_charge_usd': '38.30',
  'bookkeeping_currency': 'USD',
  'mobile_payment_enabled': false,
  'mobile_activation_enabled': false,
};

Map<String, dynamic> qr() => {
  'success': true,
  'provider': 'tiekom',
  'order_id': 1200,
  'qr_verified': true,
  'mime_type': 'image/png',
  'qr_base64': base64Encode([137, 80, 78, 71, 13, 10, 26, 10, 1]),
};

void main() {
  test('verified finance response', () {
    expect(
      MasOrangeFinanceRepository.validate(
        finance(),
        draft(),
        false,
      )['wallet_charge_usd'],
      '38.30',
    );
  });

  final invalid = <String, dynamic>{
    'provider': 'other',
    'read_only': false,
    'draft_id': 11,
    'order_id': 0,
    'client_id': 220,
    'supplier_code': 'ALV2eSIM',
    'client_order_id': 'different',
    'selling_price_eur': '36.00',
    'wallet_charge_usd': '0',
    'bookkeeping_currency': 'EUR',
    'mobile_payment_enabled': true,
    'mobile_activation_enabled': true,
    'sim_type': 'physical',
  };

  for (final item in invalid.entries) {
    test('finance ${item.key} mismatch blocked', () {
      expect(
        () => MasOrangeFinanceRepository.validate(
          finance()..[item.key] = item.value,
          draft(),
          false,
        ),
        throwsStateError,
      );
    });
  }

  test('QR PNG signature accepted', () {
    expect(MasOrangeDeliveryRepository.parseQr(qr(), 1200).length, 9);
  });

  final invalidQr = <String, dynamic>{
    'success': false,
    'provider': 'other',
    'order_id': 1201,
    'qr_verified': false,
    'mime_type': 'image/jpeg',
    'qr_base64': base64Encode([1, 2, 3]),
  };

  for (final item in invalidQr.entries) {
    test('QR ${item.key} mismatch blocked', () {
      expect(
        () => MasOrangeDeliveryRepository.parseQr(
          qr()..[item.key] = item.value,
          1200,
        ),
        throwsStateError,
      );
    });
  }

  test('verified PIN and PUK preserve leading zeros', () {
    final result = MasOrangeDeliveryRepository.parsePinPuk({
      'order_id': 1200,
      'pin1': '0123',
      'puk1': '01234567',
    }, 1200);

    expect(result['pin1'], '0123');
    expect(result['puk1'], '01234567');
  });

  test('other order PIN blocked', () {
    expect(
      () => MasOrangeDeliveryRepository.parsePinPuk({
        'order_id': 1201,
        'pin1': '1234',
      }, 1200),
      throwsStateError,
    );
  });

  test('invalid PUK length blocked', () {
    expect(
      () => MasOrangeDeliveryRepository.parsePinPuk({
        'order_id': 1200,
        'puk1': '1234',
      }, 1200),
      throwsStateError,
    );
  });

  test('financial preparation disabled by default', () {
    expect(MasOrangeFinanceRepository.prepareEnabled, isFalse);
  });
}
