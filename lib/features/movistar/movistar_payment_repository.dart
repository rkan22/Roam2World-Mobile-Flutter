import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'movistar_quote.dart';
import 'movistar_intent_repository.dart';
import 'movistar_pending_order.dart';
import 'movistar_recovery.dart';
import 'movistar_recovery_repository.dart';

class MovistarPaymentRepository {
  MovistarPaymentRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  static const paymentEnabled = bool.fromEnvironment(
    'MOVISTAR_MOBILE_CHECKOUT_ENABLED',
    defaultValue: false,
  );

  static final Set<String> _active = {};

  void _ensureSession(int revision) {
    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }
  }

  Future<MovistarRecovery> checkout({
    required MovistarQuote quote,
    required int clientId,
    required String deliveryEmail,
    required bool confirmed,
  }) async {
    if (!paymentEnabled) {
      throw StateError('Movistar mobile payment is disabled.');
    }

    final revision = AuthState.instance.sessionRevision;
    final email = deliveryEmail.trim();

    if (!confirmed ||
        !quote.canConfirm ||
        clientId <= 0 ||
        email.length > 254 ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      throw StateError('Invalid payment confirmation.');
    }

    final recovery = MovistarRecoveryRepository(
      apiClient: _apiClient,
      tokenStorage: _storage,
    );

    final key = await recovery.storageKey(quote.packageId, revision);

    _ensureSession(revision);

    if (!_active.add(key)) {
      throw StateError('Payment already in progress.');
    }

    try {
      final existing = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (existing != null) {
        throw StateError(
          'Existing order requires recovery. '
          'Do not purchase again.',
        );
      }

      final intentId = await MovistarIntentRepository(
        apiClient: _apiClient,
        tokenStorage: _storage,
      ).reserveIntent(quote: quote, clientId: clientId);

      _ensureSession(revision);

      final stored = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (stored == null) {
        throw StateError('Pending reference unavailable.');
      }

      final pending = MovistarPendingOrder.decode(stored);

      if (pending.clientId != clientId ||
          pending.packageId != quote.packageId ||
          pending.amountUsd != quote.amountUsd ||
          !quote.canConfirm) {
        throw StateError('Payment confirmation changed.');
      }

      final executionId = await _apiClient.post<int>(
        '/api/v1/activationsim/sales/movistar/checkout/',
        data: {
          'intent_id': intentId,
          'client_id': clientId,
          'delivery_email': email,
          'expected_amount_usd': pending.amountUsd,
        },
        parser: (response) {
          if (response is! Map ||
              response['execution_id'] is! int ||
              response['execution_id'] <= 0) {
            throw StateError('Invalid payment receipt.');
          }

          return response['execution_id'] as int;
        },
      );

      _ensureSession(revision);

      final result = await recovery.recover(pending.packageId);

      _ensureSession(revision);

      if (result == null ||
          !result.executionExists ||
          result.intentId != intentId ||
          result.executionId != executionId) {
        throw StateError('Order requires manual reconciliation.');
      }

      return result;
    } finally {
      _active.remove(key);
    }
  }
}
