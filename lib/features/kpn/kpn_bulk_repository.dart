import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import '../worldmove/worldmove_fixed_catalog.dart';
import 'kpn_daily_package.dart';
import 'kpn_daily_catalog.dart';

class KpnBulkQuote {
  const KpnBulkQuote({
    required this.batchId,
    required this.sku,
    required this.paymentMethod,
    required this.iccids,
    required this.totalUsd,
    required this.token,
    required this.receivedAt,
    required this.rows,
  });

  final String batchId;
  final String sku;
  final String paymentMethod;
  final List<String> iccids;
  final String totalUsd;
  final String token;
  final DateTime receivedAt;
  final List<Map<String, dynamic>> rows;

  bool get isFresh {
    final age = DateTime.now().toUtc().difference(receivedAt.toUtc());

    return !age.isNegative && age < const Duration(minutes: 8);
  }
}

class KpnBulkRecoveryRow {
  const KpnBulkRecoveryRow({
    required this.iccid,
    required this.reference,
    required this.state,
    required this.orderId,
    required this.unlockAllowed,
  });

  final String iccid;
  final String reference;
  final String state;
  final int? orderId;
  final bool unlockAllowed;

  bool get canClose =>
      orderId != null &&
      orderId! > 0 &&
      unlockAllowed &&
      const {'completed', 'cancelled'}.contains(state);
}

class KpnBulkRecovery {
  const KpnBulkRecovery({required this.batchId, required this.rows});

  final String batchId;
  final List<KpnBulkRecoveryRow> rows;

  bool get canClose =>
      rows.isNotEmpty &&
      rows.every((row) => row.canClose) &&
      rows.map((row) => row.orderId).toSet().length == rows.length;

  int get completed =>
      rows.where((row) => row.state == 'completed' && row.canClose).length;

  int get cancelled =>
      rows.where((row) => row.state == 'cancelled' && row.canClose).length;

  int get unresolved => rows.length - completed - cancelled;
}

class KpnBulkRepository {
  KpnBulkRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  static const paymentEnabled = bool.fromEnvironment(
    'KPN_MOBILE_BULK_PAYMENT_ENABLED',
    defaultValue: false,
  );

  static const endpoint = '/api/v1/mobile/worldmove/bulk-topup/';

  static final Set<String> _active = {};

  static String newBatchId() {
    final random = Random.secure();

    return 'kpn-mobile-${List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  static List<String> validateIccids(List<String> values) {
    if (values.isEmpty ||
        values.length > 100 ||
        values.toSet().length != values.length ||
        values.any((value) => !KpnDailyPackage.validIccid(value))) {
      throw StateError('Invalid or duplicate SIM cards.');
    }

    return List.unmodifiable(values);
  }

  static bool validPayment(String method) =>
      const {'cash', 'bank_transfer', 'credit_card'}.contains(method);

  static bool validBatch(String batch) =>
      RegExp(r'^kpn-mobile-[a-f0-9]{32}$').hasMatch(batch);

  void _ensureSession(int revision) {
    final auth = AuthState.instance;

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('Partner session changed.');
    }
  }

  Future<String> _key(int revision) async {
    _ensureSession(revision);

    final profile = await _storage.readProfile();

    _ensureSession(revision);

    final userId = profile?['user_id']?.toString() ?? '';

    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty || !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Partner required.');
    }

    return 'kpn-bulk-v1:$userId:$role';
  }

  static KpnBulkQuote parseQuote(
    dynamic raw, {
    required List<String> iccids,
    required String sku,
    required String batchId,
    required String paymentMethod,
  }) {
    validateIccids(iccids);

    if (!validBatch(batchId) ||
        !validPayment(paymentMethod) ||
        !KpnDailyPackage.isDailySku(sku)) {
      throw StateError('Invalid batch identity.');
    }

    if (raw is! Map ||
        raw['success'] != true ||
        raw['batch_id'] != batchId ||
        raw['summary'] is! Map ||
        raw['results'] is! List ||
        raw['daily_quote_token'] is! String ||
        (raw['daily_quote_token'] as String).isEmpty) {
      throw StateError('Bulk quote unavailable.');
    }

    final summary = raw['summary'] as Map;
    final rows = raw['results'] as List;

    if (summary['validate_only'] != true ||
        summary['total'] != iccids.length ||
        summary['valid'] != iccids.length ||
        summary['failed'] != 0 ||
        summary['success'] != 0 ||
        summary['processing'] != 0 ||
        rows.length != iccids.length) {
      throw StateError('Batch validation incomplete.');
    }

    var total = 0;

    final verified = <Map<String, dynamic>>[];

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];

      if (row is! Map ||
          row['index'] != i ||
          row['simNum'] != iccids[i] ||
          row['wmproductId'] != sku ||
          row['sku'] != sku ||
          row['status'] != 'valid' ||
          row['success'] != true ||
          row['currency'] != 'USD' ||
          row['client_id'] is! int ||
          (row['client_id'] as int) <= 0) {
        throw StateError('Bulk row identity mismatch.');
      }

      total += WorldmoveFixedCatalog.cents('${row['quoted_charge_usd']}');

      verified.add(
        Map<String, dynamic>.unmodifiable(Map<String, dynamic>.from(row)),
      );
    }

    final amount = '${raw['quoted_total_usd']}';

    if (WorldmoveFixedCatalog.cents(amount) != total) {
      throw StateError('Bulk total mismatch.');
    }

    return KpnBulkQuote(
      batchId: batchId,
      sku: sku,
      paymentMethod: paymentMethod,
      iccids: List.unmodifiable(iccids),
      totalUsd: amount,
      token: raw['daily_quote_token'] as String,
      receivedAt: DateTime.now().toUtc(),
      rows: List.unmodifiable(verified),
    );
  }

  Future<KpnBulkQuote> quote({
    required KpnDailyOffer offer,
    required List<String> iccids,
    required String paymentMethod,
  }) async {
    final values = validateIccids(iccids);

    if (!offer.purchaseEnabled || !validPayment(paymentMethod)) {
      throw StateError('KPN checkout not released.');
    }

    final revision = AuthState.instance.sessionRevision;
    final key = await _key(revision);

    if (await _storage.readCheckoutReference(key) != null) {
      throw StateError('Recover previous batch first.');
    }

    _ensureSession(revision);

    final batchId = newBatchId();

    final result = await _api.post<KpnBulkQuote>(
      endpoint,
      data: {
        'batch_id': batchId,
        'validate_only': true,
        'customer_payment_method': paymentMethod,
        'items': [
          for (final iccid in values)
            {'simNum': iccid, 'wmproductId': offer.package.id},
        ],
      },
      parser: (raw) => parseQuote(
        raw,
        iccids: values,
        sku: offer.package.id,
        batchId: batchId,
        paymentMethod: paymentMethod,
      ),
    );

    _ensureSession(revision);

    return result;
  }

  Future<Map<String, dynamic>?> pendingBatch() async {
    final revision = AuthState.instance.sessionRevision;
    final key = await _key(revision);

    final raw = await _storage.readCheckoutReference(key);

    _ensureSession(revision);

    if (raw == null) return null;

    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  static String rowReference(String batchId, int index) {
    if (!validBatch(batchId) || index < 0 || index >= 100) {
      throw StateError('Invalid batch row.');
    }

    final digest = sha256.convert(utf8.encode('$batchId:$index')).toString();

    return 'daily-bulk-${digest.substring(0, 48)}';
  }

  static KpnBulkRecoveryRow parseRecoveryRow(
    dynamic raw, {
    required String iccid,
    required String reference,
  }) {
    if (raw is! Map ||
        raw['success'] != true ||
        raw['order_id'] is! int ||
        (raw['order_id'] as int) <= 0 ||
        raw['order_status'] is! String ||
        raw['unlock_allowed'] is! bool) {
      throw StateError('Invalid recovery response.');
    }

    final state = raw['order_status'] as String;
    final unlock = raw['unlock_allowed'] as bool;

    if (state.isEmpty ||
        (unlock && !const {'completed', 'cancelled'}.contains(state))) {
      throw StateError('Unsafe recovery response.');
    }

    return KpnBulkRecoveryRow(
      iccid: iccid,
      reference: reference,
      state: state,
      orderId: raw['order_id'] as int,
      unlockAllowed: unlock,
    );
  }

  Future<KpnBulkRecovery> recover() async {
    final revision = AuthState.instance.sessionRevision;
    final key = await _key(revision);

    final raw = await _storage.readCheckoutReference(key);

    _ensureSession(revision);

    if (raw == null) {
      throw StateError('No pending batch.');
    }

    final manifest = Map<String, dynamic>.from(jsonDecode(raw) as Map);

    final batchId = manifest['batch_id'];
    final sku = manifest['sku'];
    final payment = manifest['customer_payment_method'];

    if (batchId is! String ||
        !validBatch(batchId) ||
        sku is! String ||
        !KpnDailyPackage.isDailySku(sku) ||
        payment is! String ||
        !validPayment(payment) ||
        manifest['iccids'] is! List) {
      throw StateError('Invalid batch manifest.');
    }

    WorldmoveFixedCatalog.cents('${manifest['total_usd']}');

    final iccids = validateIccids(
      List<String>.from(manifest['iccids'] as List),
    );

    final rows = <KpnBulkRecoveryRow>[];

    for (var i = 0; i < iccids.length; i++) {
      _ensureSession(revision);

      final reference = rowReference(batchId, i);

      try {
        final result = await _api.get<KpnBulkRecoveryRow>(
          '/api/v1/mobile/worldmove/daily-status/',
          queryParameters: {'client_order_id': reference},
          parser: (data) =>
              parseRecoveryRow(data, iccid: iccids[i], reference: reference),
        );

        _ensureSession(revision);
        rows.add(result);
      } catch (_) {
        _ensureSession(revision);

        rows.add(
          KpnBulkRecoveryRow(
            iccid: iccids[i],
            reference: reference,
            state: 'review_required',
            orderId: null,
            unlockAllowed: false,
          ),
        );
      }
    }

    _ensureSession(revision);

    return KpnBulkRecovery(batchId: batchId, rows: List.unmodifiable(rows));
  }

  Future<void> closeVerifiedBatch({required String expectedBatchId}) async {
    final revision = AuthState.instance.sessionRevision;
    final key = await _key(revision);

    if (!_active.add(key)) {
      throw StateError('Batch operation in progress.');
    }

    try {
      final original = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (original == null) {
        throw StateError('No pending batch.');
      }

      final verified = await recover();

      _ensureSession(revision);

      if (verified.batchId != expectedBatchId || !verified.canClose) {
        throw StateError('Batch requires reconciliation.');
      }

      final current = await _storage.readCheckoutReference(key);

      _ensureSession(revision);

      if (current != original) {
        throw StateError('Batch identity changed.');
      }

      await _storage.deleteCheckoutReference(key);

      _ensureSession(revision);
    } finally {
      _active.remove(key);
    }
  }

  Future<Map<String, dynamic>> submit({
    required KpnBulkQuote quote,
    required String confirmedUsd,
    required bool confirmed,
  }) async {
    if (!paymentEnabled ||
        !confirmed ||
        !quote.isFresh ||
        !validBatch(quote.batchId) ||
        !validPayment(quote.paymentMethod) ||
        !KpnDailyPackage.isDailySku(quote.sku) ||
        WorldmoveFixedCatalog.cents(confirmedUsd) !=
            WorldmoveFixedCatalog.cents(quote.totalUsd)) {
      throw StateError('Bulk payment not authorized.');
    }

    validateIccids(quote.iccids);

    final revision = AuthState.instance.sessionRevision;
    final key = await _key(revision);

    if (!_active.add(key)) {
      throw StateError('Batch already in progress.');
    }

    try {
      if (await _storage.readCheckoutReference(key) != null) {
        throw StateError('Previous batch requires review.');
      }

      _ensureSession(revision);

      final manifest = {
        'batch_id': quote.batchId,
        'sku': quote.sku,
        'iccids': quote.iccids,
        'total_usd': quote.totalUsd,
        'customer_payment_method': quote.paymentMethod,
      };

      await _storage.saveCheckoutReference(key, jsonEncode(manifest));

      _ensureSession(revision);

      final result = await _api.post<Map<String, dynamic>>(
        endpoint,
        data: {
          'batch_id': quote.batchId,
          'validate_only': false,
          'daily_quote_token': quote.token,
          'customer_payment_method': quote.paymentMethod,
          'items': [
            for (final iccid in quote.iccids)
              {'simNum': iccid, 'wmproductId': quote.sku},
          ],
        },
        parser: (raw) {
          if (raw is! Map ||
              raw['batch_id'] != quote.batchId ||
              raw['results'] is! List ||
              raw['summary'] is! Map) {
            throw StateError('Batch outcome unconfirmed.');
          }

          return Map<String, dynamic>.from(raw);
        },
      );

      _ensureSession(revision);

      // Submission acknowledgement is not completion.
      // The manifest is deliberately not deleted here.
      return result;
    } finally {
      _active.remove(key);
    }
  }
}
