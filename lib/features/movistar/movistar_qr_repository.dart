import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'movistar_pending_order.dart';
import 'movistar_recovery.dart';
import 'movistar_recovery_repository.dart';

class MovistarQrRepository {
  MovistarQrRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  static String parseQr(
    dynamic response, {
    required MovistarPendingOrder pending,
    required MovistarRecovery order,
  }) {
    if (!order.isDelivered ||
        response is! Map ||
        response['provider'] != 'movistar_api' ||
        response['execution_id'] != order.executionId ||
        response['order_id'] != order.orderId ||
        response['client_id'] != pending.clientId ||
        response['package_id'] != pending.packageId ||
        response['client_reference'] != pending.reference ||
        response['state'] != 'delivered' ||
        response['qr_ready'] != true ||
        response['source'] != 'stored_original_activation' ||
        response['new_qr_issued'] != false ||
        response['wallet_charged'] != false ||
        response['read_only'] != true) {
      throw StateError('Invalid installation response.');
    }

    final code = response['activation_code'];

    if (code is! String || code.length > 4096 || !code.startsWith(r'LPA:1$')) {
      throw StateError('Invalid installation code.');
    }

    final parts = code.split(r'$');

    if (parts.length < 3 ||
        parts[1].trim().isEmpty ||
        parts[2].trim().isEmpty) {
      throw StateError('Invalid installation code.');
    }

    return code;
  }

  Future<String> fetchQr(String packageId) async {
    final revision = AuthState.instance.sessionRevision;

    final recovery = MovistarRecoveryRepository(
      apiClient: _apiClient,
      tokenStorage: _storage,
    );

    final key = await recovery.storageKey(packageId, revision);

    final raw = await _storage.readCheckoutReference(key);

    if (raw == null || AuthState.instance.sessionRevision != revision) {
      throw StateError('Order unavailable.');
    }

    final pending = MovistarPendingOrder.decode(raw);

    if (pending.packageId != packageId) {
      throw StateError('Package mismatch.');
    }

    final order = await recovery.recover(packageId);

    if (order == null ||
        !order.isDelivered ||
        order.executionId == null ||
        AuthState.instance.sessionRevision != revision) {
      throw StateError('Delivered order unavailable.');
    }

    final code = await _apiClient.get<String>(
      '/api/v1/activationsim/sales/movistar/orders/'
      '${order.executionId}/qr/',
      parser: (response) => parseQr(response, pending: pending, order: order),
    );

    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }

    return code;
  }
}
