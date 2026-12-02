class LlamayaOrderResult {
  const LlamayaOrderResult({
    required this.reference,
    required this.orderId,
    required this.status,
    required this.amountUsd,
    required this.simType,
    required this.orderNumber,
    this.esimId,
    this.activationCode,
  });

  final String reference;
  final String orderId;
  final String orderNumber;
  final String status;
  final String amountUsd;
  final String simType;
  final String? esimId;
  final String? activationCode;

  bool get isCompleted => status == 'completed';

  bool get requiresReview => status == 'review_required';

  bool get isRefunded => status == 'refunded';

  bool get hasReadyQr =>
      isCompleted &&
      simType == 'esim' &&
      (activationCode?.trim().isNotEmpty ?? false);

  bool get isDelivered =>
      isCompleted &&
      (simType == 'esim'
          ? hasReadyQr
          : simType == 'sim' && (esimId?.isNotEmpty ?? false));

  factory LlamayaOrderResult.fromResponse(
    dynamic response, {
    required String expectedReference,
  }) {
    if (response is! Map) {
      throw StateError('Invalid order response.');
    }

    final reference = response['client_reference']?.toString() ?? '';

    final orderId = response['order_id']?.toString() ?? '';

    final amount = response['amount']?.toString() ?? '';

    final parsedAmount = double.tryParse(amount);

    final simType = response['sim_type']?.toString() ?? '';

    if (reference.isEmpty ||
        reference != expectedReference ||
        orderId.isEmpty ||
        response['currency'] != 'USD' ||
        parsedAmount == null ||
        !parsedAmount.isFinite ||
        parsedAmount <= 0 ||
        !const {'esim', 'sim'}.contains(simType)) {
      throw StateError('Order could not be verified.');
    }

    final status = response['status']?.toString() ?? 'unknown';

    return LlamayaOrderResult(
      reference: reference,
      orderId: orderId,
      orderNumber: response['order_number']?.toString() ?? '',
      status: status,
      amountUsd: amount,
      simType: simType,
      esimId: response['esim_id']?.toString(),
      activationCode: status == 'completed'
          ? response['activation_code']?.toString()
          : null,
    );
  }
}
