import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/movistar/movistar_history_qr_repository.dart';

Map<String, dynamic> response() => {
  'provider': 'movistar_api',
  'order_id': 9,
  'state': 'delivered',
  'qr_ready': true,
  'read_only': true,
  'source': 'stored_original_activation',
  'new_qr_issued': false,
  'wallet_charged': false,
  'activation_code': r'LPA:1$test.example$TEST-CODE',
};

void main() {
  test('stored history QR accepted', () {
    expect(
      MovistarHistoryQrRepository.parse(response(), 9),
      r'LPA:1$test.example$TEST-CODE',
    );
  });

  final invalidFields = <String, dynamic>{
    'provider': 'other',
    'order_id': 10,
    'state': 'uncertain',
    'qr_ready': false,
    'read_only': false,
    'source': 'new_activation',
    'new_qr_issued': true,
    'wallet_charged': true,
    'activation_code': 'invalid',
  };

  for (final entry in invalidFields.entries) {
    test('rejects invalid ${entry.key}', () {
      expect(
        () => MovistarHistoryQrRepository.parse(
          response()..[entry.key] = entry.value,
          9,
        ),
        throwsStateError,
      );
    });
  }
}
