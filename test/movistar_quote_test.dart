import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/movistar/movistar_quote.dart';

const sku = 'MOVISTAR-UNL-EUROPE-PLUS-7D';

Map<String, dynamic> response() => {
  'success': true,
  'package_id': sku,
  'price_eur': '20.00',
  'expected_amount_usd': '21.89',
  'wallet_currency': 'USD',
  'sufficient_balance': true,
  'fx_verified': true,
  'quoted_at': DateTime.now().toUtc().toIso8601String(),
  'fx_quote_time': DateTime.now()
      .toUtc()
      .subtract(const Duration(seconds: 1))
      .toIso8601String(),
  'purchase_enabled': false,
  'quote_only': true,
  'wallet_charged': false,
};

MovistarQuote parse(dynamic data) =>
    MovistarQuote.fromResponse(data, packageId: sku);

void main() {
  test('verified USD quote is accepted', () {
    final quote = parse(response());

    expect(quote.amountUsd, '21.89');
    expect(quote.priceEur, '20.00');
    expect(quote.canConfirm, isTrue);
  });

  test('insufficient balance prevents confirmation', () {
    final data = response()..['sufficient_balance'] = false;

    expect(parse(data).canConfirm, isFalse);
  });

  test('different package quote is rejected', () {
    final data = response()..['package_id'] = 'OTHER-SKU';

    expect(() => parse(data), throwsStateError);
  });

  test('incorrect wallet currency is rejected', () {
    final data = response()..['wallet_currency'] = 'EUR';

    expect(() => parse(data), throwsStateError);
  });

  test('unverified FX is rejected', () {
    final data = response()..['fx_verified'] = false;

    expect(() => parse(data), throwsStateError);
  });

  test('invalid USD amounts are rejected', () {
    for (final amount in ['0', '-1', 'NaN', 'Infinity', '21.891']) {
      final data = response()..['expected_amount_usd'] = amount;

      expect(() => parse(data), throwsStateError);
    }
  });

  test('expired quote prevents confirmation', () {
    final data = response()
      ..['quoted_at'] = DateTime.now()
          .toUtc()
          .subtract(const Duration(minutes: 3))
          .toIso8601String();

    expect(parse(data).canConfirm, isFalse);
  });

  test('expired FX prevents confirmation', () {
    final data = response()
      ..['fx_quote_time'] = DateTime.now()
          .toUtc()
          .subtract(const Duration(minutes: 16))
          .toIso8601String();

    expect(parse(data).canConfirm, isFalse);
  });

  test('future quote prevents confirmation', () {
    final data = response()
      ..['quoted_at'] = DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 5))
          .toIso8601String();

    expect(parse(data).canConfirm, isFalse);
  });

  test('already charged response is rejected', () {
    final data = response()..['wallet_charged'] = true;

    expect(() => parse(data), throwsStateError);
  });

  test('purchase enabled response is rejected', () {
    final data = response()..['purchase_enabled'] = true;

    expect(() => parse(data), throwsStateError);
  });

  test('non quote response is rejected', () {
    final data = response()..['quote_only'] = false;

    expect(() => parse(data), throwsStateError);
  });
}
