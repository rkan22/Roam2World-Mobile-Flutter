import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'movistar_pending_order.dart';
import 'movistar_recovery.dart';
import 'movistar_recovery_repository.dart';

class MovistarCloseRepository {
  MovistarCloseRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  static final Set<String> _active = {};

  static bool canClose(MovistarRecovery order) {
    return order.executionExists &&
        order.executionId != null &&
        order.orderId != null &&
        (order.isDelivered || (order.state == 'refunded' && !order.qrReady));
  }

  void _ensureSession(int revision) {
    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }
  }

  Future<void> close({
    required String packageId,
    required int executionId,
    required bool confirmed,
  }) async {
    if (!confirmed || executionId <= 0) {
      throw StateError('Order closure not confirmed.');
    }

    final revision = AuthState.instance.sessionRevision;

    final recovery = MovistarRecoveryRepository(
      apiClient: _apiClient,
      tokenStorage: _storage,
    );

    final key = await recovery.storageKey(packageId, revision);

    _ensureSession(revision);

    if (!_active.add(key)) {
      throw StateError('Order closure already in progress.');
    }

    try {
      final raw = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (raw == null) {
        throw StateError('Pending order unavailable.');
      }

      final pending = MovistarPendingOrder.decode(raw);

      if (pending.packageId != packageId) {
        throw StateError('Package mismatch.');
      }

      final order = await recovery.recover(packageId);

      _ensureSession(revision);

      if (order == null ||
          order.executionId != executionId ||
          !canClose(order)) {
        throw StateError('Order is not safely completed.');
      }

      final current = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (current != raw) {
        throw StateError('Pending order changed.');
      }

      await _storage.deleteCheckoutReference(key);
    } finally {
      _active.remove(key);
    }
  }
}
