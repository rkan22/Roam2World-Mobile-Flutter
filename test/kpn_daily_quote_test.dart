import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_quote.dart';

const input = KpnDailyQuoteInput(
  packageId: 'WM-EU-B-10GB-7D',
  iccid: '89340481234567890123',
  clientId: 219,
  reference: 'kpn-mobile-test001',
  paymentMethod: 'cash',
);

Map<String, dynamic> response() => {
  'success': true,
  'provider': 'worldmove',
  'sku': input.packageId,
  'simNum': input.iccid,
  'client_id': input.clientId,
  'client_order_id': input.reference,
  'currency': 'USD',
  'quoted_charge_usd': '9.87',
  'quote_only': true,
  'wallet_charged': false,
  'supplier_order_created': false,
};

KpnDailyQuote parse(dynamic data) =>
    KpnDailyQuote.fromResponse(data, input: input);

void main() {
  test('valid quote input accepted', () {
    expect(input.isValid, isTrue);
    expect(input.toJson()['client_id'], 219);
  });

  test('quote request contains no debit amount', () {
    expect(input.toJson().keys.toSet(), {
      'wmproductId',
      'simNum',
      'client_id',
      'client_order_id',
      'customer_payment_method',
    });
  });

  test('verified USD quote accepted', () {
    final quote = parse(response());

    expect(quote.amountUsd, '9.87');
    expect(quote.isFresh, isTrue);
  });

  test('exact cent comparison accepts same price', () {
    final quote = parse(response()..['quoted_charge_usd'] = '9.80');

    expect(quote.matchesCatalogPrice('9.8'), isTrue);
  });

  test('price change requires reconfirmation', () {
    expect(parse(response()).matchesCatalogPrice('9.88'), isFalse);
  });

  test('expired quote rejected for confirmation', () {
    final quote = KpnDailyQuote(
      input: input,
      amountUsd: '9.87',
      receivedAt: DateTime.now().toUtc().subtract(const Duration(minutes: 3)),
    );

    expect(quote.isFresh, isFalse);
  });

  test('future quote timestamp rejected', () {
    final quote = KpnDailyQuote(
      input: input,
      amountUsd: '9.87',
      receivedAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
    );

    expect(quote.isFresh, isFalse);
  });

  final invalidFields = <String, dynamic>{
    'success': false,
    'provider': 'other',
    'sku': 'WM-EU-B-10GB-30D',
    'simNum': '89340481234567890124',
    'client_id': 220,
    'client_order_id': 'different-reference',
    'currency': 'EUR',
    'quote_only': false,
    'wallet_charged': true,
    'supplier_order_created': true,
  };

  for (final entry in invalidFields.entries) {
    test('rejects invalid ${entry.key}', () {
      expect(
        () => parse(response()..[entry.key] = entry.value),
        throwsStateError,
      );
    });
  }

  test('invalid charge amounts rejected', () {
    for (final value in ['', '0', '-1', 'NaN', 'Infinity', '9.871']) {
      expect(
        () => parse(response()..['quoted_charge_usd'] = value),
        throwsStateError,
      );
    }
  });

  test('invalid payment method rejected', () {
    const invalid = KpnDailyQuoteInput(
      packageId: 'WM-EU-B-10GB-7D',
      iccid: '89340481234567890123',
      clientId: 219,
      reference: 'kpn-mobile-test001',
      paymentMethod: 'wallet',
    );

    expect(invalid.isValid, isFalse);
    expect(invalid.toJson, throwsStateError);
  });

  test('invalid ICCID rejected', () {
    const invalid = KpnDailyQuoteInput(
      packageId: 'WM-EU-B-10GB-7D',
      iccid: '1234',
      clientId: 219,
      reference: 'kpn-mobile-test001',
      paymentMethod: 'cash',
    );

    expect(invalid.isValid, isFalse);
  });

  test('raw supplier SKU rejected', () {
    const invalid = KpnDailyQuoteInput(
      packageId: 'WM-EU-B-10GB',
      iccid: '89340481234567890123',
      clientId: 219,
      reference: 'kpn-mobile-test001',
      paymentMethod: 'cash',
    );

    expect(invalid.isValid, isFalse);
  });

  test('invalid reference rejected', () {
    const invalid = KpnDailyQuoteInput(
      packageId: 'WM-EU-B-10GB-7D',
      iccid: '89340481234567890123',
      clientId: 219,
      reference: '../invalid',
      paymentMethod: 'cash',
    );

    expect(invalid.isValid, isFalse);
  });
}
