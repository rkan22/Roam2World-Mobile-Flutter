import 'dart:convert';

import 'movistar_quote.dart';

class MovistarPendingOrder {
  const MovistarPendingOrder({
    required this.reference,
    required this.packageId,
    required this.clientId,
    required this.amountUsd,
  });

  final String reference;
  final String packageId;
  final int clientId;
  final String amountUsd;

  String encode() => jsonEncode({
    'reference': reference,
    'package_id': packageId,
    'client_id': clientId,
    'amount_usd': amountUsd,
  });

  factory MovistarPendingOrder.decode(String value) {
    final data = jsonDecode(value);

    if (data is! Map) {
      throw StateError('Invalid pending order.');
    }

    final reference = '${data['reference']}';
    final packageId = '${data['package_id']}';
    final clientId = data['client_id'];
    final amount = '${data['amount_usd']}';

    if (!RegExp(r'^[A-Za-z0-9_-]{8,100}$').hasMatch(reference) ||
        !RegExp(r'^MOVISTAR-UNL-[A-Z0-9-]+$').hasMatch(packageId) ||
        clientId is! int ||
        clientId <= 0 ||
        !MovistarQuote.validAmount(amount)) {
      throw StateError('Invalid pending order.');
    }

    return MovistarPendingOrder(
      reference: reference,
      packageId: packageId,
      clientId: clientId,
      amountUsd: amount,
    );
  }
}
