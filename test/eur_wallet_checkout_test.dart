import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/wallet/eur_wallet_checkout.dart';

void main() {
  final stripe = {
    'success': true,
    'data': {'payment_id': 42, 'session_id': 'cs_test_123',
      'currency': 'EUR', 'amount': 50.0,
      'checkout_url': 'https://checkout.stripe.com/c/pay/cs_test_123'},
  };

  test('EUR amounts are exact cents, not FX or rounded', () {
    expect(parseEurTopUpCents('50,01'), 5001);
    expect(formatEurTopUpCents(5001), '50.01');
    for (final input in ['0', '-1', '1.001', '10000.01', 'NaN', '1e3']) {
      expect(() => parseEurTopUpCents(input), throwsFormatException);
    }
  });
  test('Stripe checkout roundtrips and rejects unexpected amount and currency', () {
    final payment = EurWalletCheckout.fromResponse(WalletGateway.stripe, 5000, stripe);
    expect(payment.paymentId, 42);
    final restored = EurWalletCheckout.fromStored(jsonEncode(payment.toJson()));
    expect(restored.reference, payment.reference);
    expect(restored.cents, 5000);
    expect(() => EurWalletCheckout.fromResponse(WalletGateway.stripe, 100, stripe),
      throwsFormatException);
    expect(() => trustedCheckoutUrl(WalletGateway.stripe, 'https://checkout.stripe.com.evil.test/pay'),
      throwsFormatException);
    expect(() => trustedCheckoutUrl(WalletGateway.revolut, 'https://partners.roam2world.com/return'),
      throwsFormatException);
  });
  test('Only verified matching backend completion marks payment completed', () {
    final payment = EurWalletCheckout.fromResponse(WalletGateway.stripe, 5000, stripe);
    expect(parseEurWalletPaymentState(payment,
      {'payment_id': 42, 'currency': 'EUR', 'status': 'completed', 'amount': 50}),
      EurWalletPaymentState.completed);
    expect(parseEurWalletPaymentState(payment,
      {'payment_id': 42, 'currency': 'EUR', 'status': 'pending'}),
      EurWalletPaymentState.pending);
    expect(parseEurWalletPaymentState(payment,
      {'payment_id': 42, 'currency': 'EUR', 'status': 'completed', 'finance_review_required': true}),
      EurWalletPaymentState.pending);
    expect(parseEurWalletPaymentState(payment,
      {'payment_id': 42, 'currency': 'EUR', 'local_status': 'completed', 'amount_total': 50}),
      EurWalletPaymentState.completed);
    expect(() => parseEurWalletPaymentState(payment,
      {'payment_id': 42, 'currency': 'EUR', 'status': 'completed', 'amount': 49}), throwsFormatException);
    expect(() => parseEurWalletPaymentState(payment,
      {'payment_id': 43, 'currency': 'EUR', 'status': 'completed'}), throwsFormatException);
  });
}
