import 'movistar_pending_order.dart';
import 'movistar_quote.dart';

class MovistarRecovery {
  const MovistarRecovery({
    required this.state,
    required this.intentId,
    required this.executionExists,
    required this.qrReady,
    this.executionId,
    this.orderId,
    this.orderNumber,
  });

  final String state;
  final int intentId;
  final bool executionExists;
  final bool qrReady;
  final int? executionId;
  final int? orderId;
  final String? orderNumber;

  bool get isDelivered => executionExists && state == 'delivered' && qrReady;

  bool get requiresReview =>
      !executionExists || const {'submitting', 'uncertain'}.contains(state);

  static int _cents(String value) {
    if (!MovistarQuote.validAmount(value)) {
      throw StateError('Invalid USD amount.');
    }

    final parts = value.split('.');

    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  factory MovistarRecovery.fromResponse(
    dynamic response, {
    required MovistarPendingOrder pending,
  }) {
    if (response is! Map ||
        response['provider'] != 'movistar_api' ||
        response['client_reference'] != pending.reference ||
        response['package_id'] != pending.packageId ||
        response['read_only'] != true ||
        response['purchase_enabled'] != false ||
        response['execution_exists'] is! bool) {
      throw StateError('Invalid recovery response.');
    }

    final intentId = response['intent_id'];

    if (intentId is! int || intentId <= 0) {
      throw StateError('Invalid intent ID.');
    }

    if (response['execution_exists'] == false) {
      if (response['state'] != 'intent_only' ||
          response['execution_id'] != null ||
          response['qr_ready'] != false) {
        throw StateError('Invalid intent state.');
      }

      return MovistarRecovery(
        state: 'intent_only',
        intentId: intentId,
        executionExists: false,
        qrReady: false,
      );
    }

    final executionId = response['execution_id'];
    final orderId = response['order_id'];
    final state = '${response['state']}';
    final amount = '${response['total_amount_usd']}';

    if (executionId is! int ||
        executionId <= 0 ||
        orderId is! int ||
        orderId <= 0 ||
        response['client_id'] != pending.clientId ||
        response['currency'] != 'USD' ||
        _cents(amount) != _cents(pending.amountUsd) ||
        state.trim().isEmpty ||
        response['qr_ready'] is! bool ||
        (response['qr_ready'] == true && state != 'delivered')) {
      throw StateError('Existing order requires reconciliation.');
    }

    return MovistarRecovery(
      state: state,
      intentId: intentId,
      executionExists: true,
      qrReady: response['qr_ready'] == true,
      executionId: executionId,
      orderId: orderId,
      orderNumber: response['order_number']?.toString(),
    );
  }
}
