import 'dart:convert';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'masorange_catalog.dart';
import 'masorange_repository.dart';
import 'masorange_finance_repository.dart';

class MasOrangeOperations {
  MasOrangeOperations({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage(),
      _guard = MasOrangeRepository(
        apiClient: apiClient,
        tokenStorage: tokenStorage,
      ),
      _finance = MasOrangeFinanceRepository(
        apiClient: apiClient,
        tokenStorage: tokenStorage,
      );

  final ApiClient _api;
  final TokenStorage _storage;
  final MasOrangeRepository _guard;
  final MasOrangeFinanceRepository _finance;

  static final Set<String> _active = {};

  static const paymentEnabled = bool.fromEnvironment(
    'MASORANGE_MOBILE_PAYMENT_ENABLED',
    defaultValue: false,
  );

  static const activationEnabled = bool.fromEnvironment(
    'MASORANGE_MOBILE_ACTIVATION_ENABLED',
    defaultValue: false,
  );

  static bool canFund(Map<String, dynamic> state) {
    return state['success'] == true &&
        state['provider'] == 'tiekom' &&
        state['order_status'] == 'pending' &&
        state['ledger_state'] == 'unfunded' &&
        state['exact_debit_pair'] == false &&
        state['activation_attempt_exists'] == false &&
        state['payment_record_exists'] == false &&
        state['manual_review_required'] == false &&
        state['mobile_payment_enabled'] == true;
  }

  static bool canActivate(Map<String, dynamic> state) {
    return state['success'] == true &&
        state['provider'] == 'tiekom' &&
        state['order_status'] == 'pending' &&
        state['ledger_state'] == 'reserved' &&
        state['exact_debit_pair'] == true &&
        state['activation_attempt_exists'] == false &&
        state['payment_record_exists'] == false &&
        state['manual_review_required'] == false &&
        state['mobile_activation_enabled'] == true;
  }

  Future<String> _key(int orderId, String operation, int revision) async {
    await _guard.requirePartner(revision);

    final profile = await _storage.readProfile();

    _guard.ensureSession(revision);

    final userId = profile?['user_id']?.toString() ?? '';

    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty ||
        orderId <= 0 ||
        !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Invalid partner identity.');
    }

    return 'masorange:$userId:$role:$orderId:$operation';
  }

  static int orderId(Map<String, dynamic> state) {
    final value = state['order_id'];

    if (value is! int || value <= 0) {
      throw StateError('Invalid financial order.');
    }

    return value;
  }

  Future<bool> hasPendingOperation({
    required int orderId,
    required String operation,
  }) async {
    final revision = AuthState.instance.sessionRevision;

    final key = await _key(orderId, operation, revision);

    final value = await _storage.readCheckoutReference(key);

    _guard.ensureSession(revision);

    return value != null;
  }

  Future<Map<String, dynamic>> fund({
    required Map<String, dynamic> draft,
    required bool physical,
    required int expectedOrderId,
    required String confirmedUsd,
    required bool confirmed,
  }) async {
    if (!paymentEnabled || !confirmed) {
      throw StateError('Mobile payment disabled.');
    }

    final cents = MasOrangeCatalog.cents(confirmedUsd);

    final revision = AuthState.instance.sessionRevision;

    final key = await _key(expectedOrderId, 'fund', revision);

    if (!_active.add(key)) {
      throw StateError('Payment in progress.');
    }

    try {
      if (await _storage.readCheckoutReference(key) != null) {
        throw StateError('Previous payment requires reconciliation.');
      }

      _guard.ensureSession(revision);

      final state = await _finance.recover(draft: draft, physical: physical);

      _guard.ensureSession(revision);

      if (!canFund(state) ||
          orderId(state) != expectedOrderId ||
          MasOrangeCatalog.cents('${state['wallet_charge_usd']}') != cents) {
        throw StateError('Payment authorization or amount changed.');
      }

      await _storage.saveCheckoutReference(
        key,
        jsonEncode({
          'order_id': expectedOrderId,
          'expected_charge_usd': confirmedUsd,
          'operation': 'fund',
        }),
      );

      _guard.ensureSession(revision);

      final operation = physical ? 'physical-fund' : 'esim-fund';

      await _api.post<Map<String, dynamic>>(
        '/api/v1/tiekom/orders/owned/'
        '$expectedOrderId/$operation/',
        data: {'expected_charge_usd': confirmedUsd},
        parser: (raw) {
          if (raw is! Map ||
              raw['success'] != true ||
              raw['provider'] != 'tiekom' ||
              raw['order_id'] != expectedOrderId ||
              raw['funding_state'] != 'reserved' ||
              raw['wallet_and_provider_allocation_debited'] != true ||
              raw['supplier_activation_sent'] != false ||
              raw['order_completed'] != false) {
            throw StateError('Payment requires reconciliation.');
          }

          return Map<String, dynamic>.from(raw);
        },
      );

      _guard.ensureSession(revision);

      final result = await _finance.recover(draft: draft, physical: physical);

      _guard.ensureSession(revision);

      if (orderId(result) != expectedOrderId ||
          result['exact_debit_pair'] != true ||
          result['ledger_state'] != 'reserved' ||
          MasOrangeCatalog.cents('${result['wallet_charge_usd']}') != cents) {
        throw StateError('Ledger reconciliation required.');
      }

      return result;
    } finally {
      _active.remove(key);
    }
  }

  Future<Map<String, dynamic>> activate({
    required Map<String, dynamic> draft,
    required bool physical,
    required int expectedOrderId,
    required bool confirmed,
  }) async {
    if (!activationEnabled || !confirmed) {
      throw StateError('Mobile activation disabled.');
    }

    final revision = AuthState.instance.sessionRevision;

    final key = await _key(expectedOrderId, 'activate', revision);

    if (!_active.add(key)) {
      throw StateError('Activation in progress.');
    }

    try {
      if (await _storage.readCheckoutReference(key) != null) {
        throw StateError('Prior activation requires reconciliation.');
      }

      _guard.ensureSession(revision);

      final state = await _finance.recover(draft: draft, physical: physical);

      _guard.ensureSession(revision);

      if (!canActivate(state) || orderId(state) != expectedOrderId) {
        throw StateError('Activation not authorized.');
      }

      await _storage.saveCheckoutReference(
        key,
        jsonEncode({'order_id': expectedOrderId, 'operation': 'activate'}),
      );

      _guard.ensureSession(revision);

      final operation = physical ? 'physical-activate' : 'esim-activate-once';

      await _api.post<Map<String, dynamic>>(
        '/api/v1/tiekom/orders/owned/'
        '$expectedOrderId/$operation/',
        data: <String, dynamic>{},
        parser: (raw) {
          if (raw is! Map ||
              raw['success'] != true ||
              raw['order_id'] != expectedOrderId ||
              raw['order_completed'] != false ||
              raw['retry_allowed'] != false) {
            throw StateError('Activation requires supplier review.');
          }

          return Map<String, dynamic>.from(raw);
        },
      );

      _guard.ensureSession(revision);

      final result = await _finance.recover(draft: draft, physical: physical);

      _guard.ensureSession(revision);

      if (orderId(result) != expectedOrderId) {
        throw StateError('Activation identity mismatch.');
      }

      return result;
    } finally {
      _active.remove(key);
    }
  }
}
