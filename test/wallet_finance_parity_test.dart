import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/wallet/wallet_data.dart';

void main() {
  test('missing currency and balances are not verified', () {
    final wallet = WalletData.fromResponse({'data': {'role': 'reseller'}});
    expect(wallet.currencyVerified, isFalse);
    expect(wallet.availableVerified, isFalse);
    expect(wallet.currentVerified, isFalse);
    expect(wallet.canRequestTopUp, isFalse);
    expect(wallet.copyWith(transactions: []).availableVerified, isFalse);
  });

  test('valid zero balance remains distinct from missing balance', () {
    final wallet = WalletData.fromResponse({'data': {
      'role': 'dealer', 'currency': ' eur ',
      'available_balance': '0', 'current_balance': '0',
      'total_spent': '12.50',
    }});
    expect(wallet.currency, 'EUR');
    expect(wallet.availableVerified, isTrue);
    expect(wallet.availableAmount, 0);
    expect(wallet.canRequestTopUp, isTrue);
  });

  test('invalid ledger values cannot be treated as verified amounts', () {
    for (final value in [null, 'NaN', 'Infinity', 'invalid']) {
      final txn = WalletTransaction.fromJson({
        'currency': 'EUR', 'amount': value,
        'balance_before': 'Infinity', 'balance_after': '12',
      });
      expect(txn.hasVerifiedAmount, isFalse);
      expect(txn.hasVerifiedDirection, isFalse);
    }
  });

  test('ledger direction is based on actual balance movement', () {
    final txn = WalletTransaction.fromJson({
      'currency': 'USD', 'amount': '5',
      'balance_before': '20', 'balance_after': '15',
      'transaction_type': 'topup',
    });
    expect(txn.hasVerifiedAmount, isTrue);
    expect(txn.hasVerifiedDirection, isTrue);
    expect(txn.isCredit, isFalse);
  });
}
