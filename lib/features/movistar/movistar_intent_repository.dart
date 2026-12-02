import 'dart:math';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'movistar_quote.dart';
import 'movistar_pending_order.dart';
import 'movistar_recovery_repository.dart';

class MovistarIntentRepository {
  MovistarIntentRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  static final Set<String> _active = {};

  static const _base = '/api/v1/activationsim/sales/movistar';

  void _ensureSession(int revision) {
    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }
  }

  String _newReference() {
    final random = Random.secure();

    final suffix = List.generate(
      32,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();

    return 'movistar-mobile-$suffix';
  }

  Future<int> reserveIntent({
    required MovistarQuote quote,
    required int clientId,
  }) async {
    final revision = AuthState.instance.sessionRevision;

    if (!quote.canConfirm ||
        clientId <= 0 ||
        !MovistarQuote.validAmount(quote.amountUsd)) {
      throw StateError('Invalid confirmed order.');
    }

    final recovery = MovistarRecoveryRepository(
      apiClient: _apiClient,
      tokenStorage: _storage,
    );

    final key = await recovery.storageKey(quote.packageId, revision);

    _ensureSession(revision);

    if (!_active.add(key)) {
      throw StateError('Checkout already in progress.');
    }

    try {
      final existing = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (existing != null) {
        throw StateError('Existing order requires recovery.');
      }

      if (!quote.canConfirm) {
        throw StateError('Price quote expired.');
      }

      final pending = MovistarPendingOrder(
        reference: _newReference(),
        packageId: quote.packageId,
        clientId: clientId,
        amountUsd: quote.amountUsd,
      );

      await _storage.saveCheckoutReference(key, pending.encode());

      _ensureSession(revision);

      final intentId = await _apiClient.post<int>(
        '$_base/intents/',
        data: {
          'package_id': pending.packageId,
          'client_reference': pending.reference,
        },
        parser: (response) {
          if (response is! Map ||
              response['package_id'] != pending.packageId ||
              response['status'] != 'blocked' ||
              response['purchase_enabled'] != false ||
              response['wallet_charged'] != false) {
            throw StateError('Invalid intent response.');
          }

          final id = response['intent_id'];

          if (id is! int || id <= 0) {
            throw StateError('Invalid intent ID.');
          }

          return id;
        },
      );

      _ensureSession(revision);

      return intentId;
    } finally {
      _active.remove(key);
    }
  }
}
