import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

enum PluscellOperation { esim, renewal, ota }

class PluscellOperations {
  PluscellOperations({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  static final Set<String> _active = {};

  static const paymentEnabled = bool.fromEnvironment(
    'PLUSCELL_MOBILE_CHECKOUT_ENABLED',
    defaultValue: false,
  );

  static String newReference() {
    final random = Random.secure();

    return 'pluscell-mobile-${List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  static int cents(String value) {
    if (!RegExp(r'^[0-9]{1,8}(\.[0-9]{1,2})?$').hasMatch(value)) {
      throw StateError('Invalid USD amount.');
    }

    final parts = value.split('.');
    final result =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);

    if (result <= 0) {
      throw StateError('Invalid USD amount.');
    }

    return result;
  }

  void ensureSession(int revision) {
    final auth = AuthState.instance;

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('Pluscell session changed.');
    }
  }

  Future<String> _key(
    PluscellOperation operation,
    String target,
    int revision,
  ) async {
    ensureSession(revision);

    final profile = await _storage.readProfile();

    ensureSession(revision);

    final role = profile?['role']?.toString() ?? '';
    final userId = profile?['user_id']?.toString() ?? '';

    if (userId.isEmpty ||
        target.isEmpty ||
        !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Partner identity unavailable.');
    }

    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'pluscell-operation-v1',
              userId,
              role,
              operation.name,
              target,
            ]),
          ),
        )
        .toString();
  }

  Future<String> quoteEsim({
    required String sku,
    required int clientId,
    required String reference,
    required String paymentMethod,
  }) async {
    final revision = AuthState.instance.sessionRevision;

    await _key(PluscellOperation.esim, '$clientId', revision);

    final result = await _api.post<String>(
      '/api/v1/tsim/mobile-quote/',
      data: {
        'channel_dataplan_id': sku,
        'client_id': clientId,
        'client_order_id': reference,
        'customer_payment_method': paymentMethod,
      },
      parser: (response) {
        if (response is! Map ||
            response['success'] != true ||
            response['provider'] != 'tsim' ||
            response['quote_only'] != true ||
            response['currency'] != 'USD' ||
            response['channel_dataplan_id'] != sku ||
            response['client_id'] != clientId ||
            response['client_order_id'] != reference ||
            response['customer_payment_method'] != paymentMethod ||
            response['wallet_charged'] != false ||
            response['supplier_submitted'] != false) {
          throw StateError('Invalid Pluscell quote.');
        }

        final value = '${response['quoted_charge_usd']}';

        cents(value);

        return value;
      },
    );

    ensureSession(revision);

    return result;
  }

  Future<Map<String, dynamic>> recover({
    required PluscellOperation operation,
    required String target,
  }) async {
    final revision = AuthState.instance.sessionRevision;

    final key = await _key(operation, target, revision);

    final raw = await _storage.readCheckoutReference(key);

    ensureSession(revision);

    if (raw == null) {
      return {'pending': false};
    }

    final pending = Map<String, dynamic>.from(jsonDecode(raw) as Map);

    final reference = pending['client_order_id'];

    final response = await _api.get<Map<String, dynamic>>(
      '/api/v1/tsim/mobile-recovery/',
      queryParameters: {
        'operation': operation.name,
        'client_order_id': reference,
      },
      parser: (response) {
        final data = Map<String, dynamic>.from(response as Map);

        if (data['success'] != true ||
            data['read_only'] != true ||
            data['provider'] != 'tsim' ||
            data['operation'] != operation.name ||
            data['target_id']?.toString() != target ||
            data['customer_payment_method'] !=
                pending['customer_payment_method'] ||
            data['client_order_id'] != reference ||
            data['financial_order_id'] is! int ||
            data['channel_dataplan_id'] != pending['channel_dataplan_id'] ||
            (pending.containsKey('client_id') &&
                data['client_id'] != pending['client_id']) ||
            cents('${data['charged_usd']}') !=
                cents('${pending['expected_charge_usd']}')) {
          throw StateError('Order requires reconciliation.');
        }

        return data;
      },
    );

    ensureSession(revision);

    return response;
  }

  Future<Map<String, dynamic>> submit({
    required PluscellOperation operation,
    required String sku,
    required String amountUsd,
    required String reference,
    required String paymentMethod,
    required DateTime quotedAt,
    required bool confirmed,
    int? clientId,
    int? esimId,
    int? inventoryId,
  }) async {
    final age = DateTime.now().toUtc().difference(quotedAt.toUtc());

    if (!paymentEnabled ||
        !confirmed ||
        age.isNegative ||
        age > const Duration(minutes: 2)) {
      throw StateError('Payment is unavailable.');
    }

    cents(amountUsd);

    if (sku.trim().isEmpty ||
        !RegExp(r'^[a-zA-Z0-9_-]{8,100}$').hasMatch(reference) ||
        !const {
          'cash',
          'bank_transfer',
          'credit_card',
        }.contains(paymentMethod)) {
      throw StateError('Invalid checkout input.');
    }

    final target = switch (operation) {
      PluscellOperation.esim =>
        clientId != null && clientId > 0 ? '$clientId' : '',
      PluscellOperation.renewal =>
        esimId != null && esimId > 0 ? '$esimId' : '',
      PluscellOperation.ota =>
        inventoryId != null &&
                inventoryId > 0 &&
                clientId != null &&
                clientId > 0
            ? '$inventoryId'
            : '',
    };

    final revision = AuthState.instance.sessionRevision;

    final key = await _key(operation, target, revision);

    if (!_active.add(key)) {
      throw StateError('Operation already in progress.');
    }

    try {
      final existing = await _storage.readCheckoutReference(key);

      ensureSession(revision);

      if (existing != null) {
        throw StateError('Previous operation requires reconciliation.');
      }

      final data = <String, dynamic>{
        'channel_dataplan_id': sku,
        'client_order_id': reference,
        'customer_payment_method': paymentMethod,
        'expected_charge_usd': amountUsd,
        if (operation != PluscellOperation.renewal) 'client_id': clientId,
        if (operation == PluscellOperation.renewal) 'esim_id': esimId,
        if (operation == PluscellOperation.ota) 'inventory_id': inventoryId,
      };

      await _storage.saveCheckoutReference(key, jsonEncode(data));

      ensureSession(revision);

      final path = switch (operation) {
        PluscellOperation.esim => 'mobile-checkout',
        PluscellOperation.renewal => 'mobile-renewal',
        PluscellOperation.ota => 'mobile-ota-pay',
      };

      await _api.post<dynamic>(
        '/api/v1/tsim/$path/',
        data: data,
        parser: (response) => response,
      );

      ensureSession(revision);

      return await recover(operation: operation, target: target);
    } finally {
      _active.remove(key);
    }
  }

  static bool canClose(PluscellOperation operation, Map<String, dynamic> data) {
    return data['success'] == true &&
        data['provider'] == 'tsim' &&
        data['read_only'] == true &&
        data['operation'] == operation.name &&
        data['financial_order_id'] is int &&
        (data['financial_order_id'] as int) > 0 &&
        data['order_status'] == 'completed' &&
        data['supplier_status'] == 'success' &&
        data['financial_status'] == 'fully_posted' &&
        data['unlock_allowed'] == true &&
        (operation != PluscellOperation.esim ||
            (data['delivery_verified'] == true &&
                data['esim_id'] is int &&
                (data['esim_id'] as int) > 0 &&
                '${data['activation_code']}'.startsWith(r'LPA:1$')));
  }

  Future<void> close({
    required PluscellOperation operation,
    required String target,
    required int orderId,
    required bool confirmed,
  }) async {
    if (!confirmed || orderId <= 0) {
      throw StateError('Order closure not confirmed.');
    }

    final revision = AuthState.instance.sessionRevision;
    final key = await _key(operation, target, revision);

    if (!_active.add(key)) {
      throw StateError('Operation already in progress.');
    }

    try {
      final original = await _storage.readCheckoutReference(key);

      ensureSession(revision);

      if (original == null) {
        throw StateError('Pending order unavailable.');
      }

      final result = await recover(operation: operation, target: target);

      ensureSession(revision);

      if (result['financial_order_id'] != orderId ||
          !canClose(operation, result)) {
        throw StateError('Order requires reconciliation.');
      }

      final current = await _storage.readCheckoutReference(key);

      ensureSession(revision);

      if (current != original) {
        throw StateError('Order reference changed.');
      }

      await _storage.deleteCheckoutReference(key);
    } finally {
      _active.remove(key);
    }
  }
}
