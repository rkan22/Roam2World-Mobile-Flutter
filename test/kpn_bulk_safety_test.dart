import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/kpn/kpn_bulk_repository.dart';

const sim = '89310000000000000001';
const sku = 'WM-EU-B-10GB-7D';
const batch = 'kpn-mobile-0123456789abcdef0123456789abcdef';

Map<String, dynamic> response() => {
  'success': true,
  'batch_id': batch,
  'daily_quote_token': 'signed-test-token',
  'quoted_total_usd': '9.87',
  'summary': {
    'total': 1,
    'valid': 1,
    'failed': 0,
    'success': 0,
    'processing': 0,
    'validate_only': true,
  },
  'results': [
    {
      'index': 0,
      'simNum': sim,
      'wmproductId': sku,
      'sku': sku,
      'success': true,
      'status': 'valid',
      'currency': 'USD',
      'client_id': 219,
      'quoted_charge_usd': '9.87',
    },
  ],
};

KpnBulkQuote parse(dynamic raw) => KpnBulkRepository.parseQuote(
  raw,
  iccids: [sim],
  sku: sku,
  batchId: batch,
  paymentMethod: 'cash',
);

void main() {
  test('payment default closed', () {
    expect(KpnBulkRepository.paymentEnabled, isFalse);
  });

  test('valid signed batch quote', () {
    expect(parse(response()).totalUsd, '9.87');
  });

  test('fresh quote', () {
    expect(parse(response()).isFresh, isTrue);
  });

  test('generated batch id valid', () {
    expect(
      KpnBulkRepository.validBatch(KpnBulkRepository.newBatchId()),
      isTrue,
    );
  });

  test('duplicate ICCID blocked', () {
    expect(
      () => KpnBulkRepository.validateIccids([sim, sim]),
      throwsStateError,
    );
  });

  test('empty batch blocked', () {
    expect(() => KpnBulkRepository.validateIccids([]), throwsStateError);
  });

  test('invalid ICCID blocked', () {
    expect(() => KpnBulkRepository.validateIccids(['123']), throwsStateError);
  });

  test('unsupported payment blocked', () {
    expect(KpnBulkRepository.validPayment('unknown'), isFalse);
  });

  final invalid = <String, dynamic>{
    'success': false,
    'batch_id': 'other-batch',
    'daily_quote_token': '',
    'quoted_total_usd': '9.88',
  };

  for (final item in invalid.entries) {
    test('${item.key} mismatch blocked', () {
      expect(
        () => parse(response()..[item.key] = item.value),
        throwsStateError,
      );
    });
  }

  final invalidRows = <String, dynamic>{
    'simNum': '89310000000000000002',
    'wmproductId': 'WM-EU-B-10GB-30D',
    'index': 1,
    'status': 'processing',
    'currency': 'EUR',
    'client_id': 0,
  };

  for (final item in invalidRows.entries) {
    test('row ${item.key} mismatch blocked', () {
      final raw = response();

      (raw['results'] as List).single[item.key] = item.value;

      expect(() => parse(raw), throwsStateError);
    });
  }

  test('partial batch blocked', () {
    final raw = response();

    (raw['summary'] as Map)['failed'] = 1;

    expect(() => parse(raw), throwsStateError);
  });

  test('non-preview response blocked', () {
    final raw = response();

    (raw['summary'] as Map)['validate_only'] = false;

    expect(() => parse(raw), throwsStateError);
  });
}
