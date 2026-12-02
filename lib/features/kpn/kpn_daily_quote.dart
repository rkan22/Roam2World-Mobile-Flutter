import 'kpn_daily_package.dart';

class KpnDailyQuoteInput {
  const KpnDailyQuoteInput({
    required this.packageId,
    required this.iccid,
    required this.clientId,
    required this.reference,
    required this.paymentMethod,
  });

  final String packageId;
  final String iccid;
  final int clientId;
  final String reference;
  final String paymentMethod;

  bool get isValid =>
      KpnDailyPackage.isDailySku(packageId) &&
      KpnDailyPackage.validIccid(iccid) &&
      clientId > 0 &&
      RegExp(r'^[A-Za-z0-9_-]{8,80}$').hasMatch(reference) &&
      const {'cash', 'bank_transfer', 'credit_card'}.contains(paymentMethod);

  Map<String, dynamic> toJson() {
    if (!isValid) {
      throw StateError('Invalid KPN quote input.');
    }

    return {
      'wmproductId': packageId,
      'simNum': iccid,
      'client_id': clientId,
      'client_order_id': reference,
      'customer_payment_method': paymentMethod,
    };
  }
}

class KpnDailyQuote {
  const KpnDailyQuote({
    required this.input,
    required this.amountUsd,
    required this.receivedAt,
  });

  final KpnDailyQuoteInput input;
  final String amountUsd;
  final DateTime receivedAt;

  static int cents(String amount) {
    if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(amount)) {
      throw StateError('Invalid USD amount.');
    }

    final parts = amount.split('.');

    final value =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);

    if (value <= 0) {
      throw StateError('Invalid USD amount.');
    }

    return value;
  }

  bool get isFresh {
    final age = DateTime.now().toUtc().difference(receivedAt);

    return !age.isNegative && age <= const Duration(minutes: 2);
  }

  bool matchesCatalogPrice(String amount) => cents(amount) == cents(amountUsd);

  factory KpnDailyQuote.fromResponse(
    dynamic response, {
    required KpnDailyQuoteInput input,
  }) {
    if (!input.isValid ||
        response is! Map ||
        response['success'] != true ||
        response['provider'] != 'worldmove' ||
        response['sku'] != input.packageId ||
        response['simNum'] != input.iccid ||
        response['client_id'] != input.clientId ||
        response['client_order_id'] != input.reference ||
        response['currency'] != 'USD' ||
        response['quote_only'] != true ||
        response['wallet_charged'] != false ||
        response['supplier_order_created'] != false) {
      throw StateError('Invalid KPN quote response.');
    }

    final amount = response['quoted_charge_usd']?.toString() ?? '';

    cents(amount);

    return KpnDailyQuote(
      input: input,
      amountUsd: amount,
      receivedAt: DateTime.now().toUtc(),
    );
  }
}
