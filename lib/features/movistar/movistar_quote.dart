class MovistarQuote {
  const MovistarQuote({
    required this.packageId,
    required this.priceEur,
    required this.amountUsd,
    required this.sufficientBalance,
    required this.quotedAt,
    required this.fxQuoteTime,
  });

  final String packageId;
  final String priceEur;
  final String amountUsd;
  final bool sufficientBalance;
  final DateTime quotedAt;
  final DateTime fxQuoteTime;

  bool get isFresh {
    final now = DateTime.now();
    final age = now.difference(quotedAt);
    final fxAge = now.difference(fxQuoteTime);

    return !age.isNegative &&
        age <= const Duration(minutes: 2) &&
        !fxAge.isNegative &&
        fxAge <= const Duration(minutes: 15);
  }

  bool get canConfirm => sufficientBalance && isFresh;

  static bool validAmount(String value) {
    final number = double.tryParse(value);

    return RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(value) &&
        number != null &&
        number.isFinite &&
        number > 0;
  }

  factory MovistarQuote.fromResponse(
    dynamic response, {
    required String packageId,
  }) {
    if (response is! Map ||
        response['success'] != true ||
        response['package_id'] != packageId ||
        response['wallet_currency'] != 'USD' ||
        response['fx_verified'] != true ||
        response['quote_only'] != true ||
        response['wallet_charged'] != false ||
        response['purchase_enabled'] != false ||
        response['sufficient_balance'] is! bool) {
      throw StateError('Invalid Movistar quote.');
    }

    final eur = '${response['price_eur']}';
    final usd = '${response['expected_amount_usd']}';

    final quotedAt = DateTime.tryParse('${response['quoted_at']}');

    final fxQuoteTime = DateTime.tryParse('${response['fx_quote_time']}');

    if (!validAmount(eur) ||
        !validAmount(usd) ||
        quotedAt == null ||
        fxQuoteTime == null ||
        !quotedAt.isUtc ||
        !fxQuoteTime.isUtc) {
      throw StateError('Invalid verified price.');
    }

    return MovistarQuote(
      packageId: packageId,
      priceEur: eur,
      amountUsd: usd,
      sufficientBalance: response['sufficient_balance'] == true,
      quotedAt: quotedAt,
      fxQuoteTime: fxQuoteTime,
    );
  }
}
