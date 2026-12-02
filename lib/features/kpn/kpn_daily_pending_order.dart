import 'dart:convert';

import 'kpn_daily_quote.dart';

class KpnDailyPendingOrder {
  const KpnDailyPendingOrder({required this.input, required this.amountUsd});

  final KpnDailyQuoteInput input;
  final String amountUsd;

  String encode() {
    KpnDailyQuote.cents(amountUsd);

    return jsonEncode({...input.toJson(), 'quoted_charge_usd': amountUsd});
  }

  factory KpnDailyPendingOrder.decode(String value) {
    final data = jsonDecode(value);

    if (data is! Map || data['client_id'] is! int) {
      throw StateError('Invalid pending KPN order.');
    }

    final input = KpnDailyQuoteInput(
      packageId: '${data['wmproductId']}',
      iccid: '${data['simNum']}',
      clientId: data['client_id'] as int,
      reference: '${data['client_order_id']}',
      paymentMethod: '${data['customer_payment_method']}',
    );

    final amount = '${data['quoted_charge_usd']}';

    if (!input.isValid) {
      throw StateError('Invalid pending KPN order.');
    }

    KpnDailyQuote.cents(amount);

    return KpnDailyPendingOrder(input: input, amountUsd: amount);
  }
}
