import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'movistar_pending_order.dart';
import 'movistar_recovery.dart';

class MovistarRecoveryRepository {
  MovistarRecoveryRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  void _ensureSession(int revision) {
    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }
  }

  Future<String> storageKey(String packageId, int revision) async {
    if (!RegExp(r'^MOVISTAR-UNL-[A-Z0-9-]+$').hasMatch(packageId)) {
      throw ArgumentError('Invalid Movistar package.');
    }

    _ensureSession(revision);

    final profile = await _storage.readProfile();

    _ensureSession(revision);

    final userId = profile?['user_id']?.toString() ?? '';

    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty || !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Authenticated partner required.');
    }

    return sha256
        .convert(
          utf8.encode(
            jsonEncode(['movistar-checkout-v1', userId, role, packageId]),
          ),
        )
        .toString();
  }

  Future<MovistarRecovery?> recover(String packageId) async {
    final revision = AuthState.instance.sessionRevision;

    final key = await storageKey(packageId, revision);

    final raw = await _storage.readCheckoutReference(key);

    _ensureSession(revision);

    if (raw == null) return null;

    final pending = MovistarPendingOrder.decode(raw);

    if (pending.packageId != packageId) {
      throw StateError('Pending package mismatch.');
    }

    final result = await _apiClient.get<MovistarRecovery>(
      '/api/v1/activationsim/sales/movistar/recovery/'
      '${pending.reference}/',
      parser: (response) =>
          MovistarRecovery.fromResponse(response, pending: pending),
    );

    _ensureSession(revision);

    return result;
  }
}
