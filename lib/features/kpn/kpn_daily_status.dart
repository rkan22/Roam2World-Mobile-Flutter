class KpnDailyStatus {
  const KpnDailyStatus({
    required this.orderId,
    required this.state,
    required this.unlockAllowed,
  });

  final int orderId;
  final String state;
  final bool unlockAllowed;

  bool get canClose =>
      orderId > 0 &&
      unlockAllowed &&
      const {'completed', 'cancelled'}.contains(state);

  bool get requiresReview => !canClose;

  factory KpnDailyStatus.fromResponse(dynamic response) {
    if (response is! Map ||
        response['success'] != true ||
        response['order_id'] is! int ||
        response['order_status'] is! String ||
        response['unlock_allowed'] is! bool) {
      throw StateError('Invalid KPN status response.');
    }

    final id = response['order_id'] as int;
    final state = response['order_status'] as String;
    final unlock = response['unlock_allowed'] as bool;

    if (id <= 0 || state.trim().isEmpty) {
      throw StateError('Invalid KPN order status.');
    }

    if (unlock && !const {'completed', 'cancelled'}.contains(state)) {
      throw StateError('Unsafe KPN unlock response.');
    }

    return KpnDailyStatus(orderId: id, state: state, unlockAllowed: unlock);
  }
}
