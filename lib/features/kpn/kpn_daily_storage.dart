import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'kpn_daily_package.dart';
import 'kpn_daily_pending_order.dart';
import 'kpn_daily_quote.dart';
import 'kpn_daily_status.dart';
import '../../core/api/api_client.dart';

class KpnDailyStorage {
  KpnDailyStorage({TokenStorage? storage})
    : _storage = storage ?? TokenStorage();

  final TokenStorage _storage;

  static final Set<String> _active = {};

  static String newReference() {
    final random = Random.secure();

    final suffix = List.generate(
      32,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();

    return 'kpn-mobile-$suffix';
  }

  void ensureSession(int revision) {
    final auth = AuthState.instance;

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('KPN checkout session changed.');
    }
  }

  Future<String> storageKey(String iccid, int revision) async {
    if (!KpnDailyPackage.validIccid(iccid)) {
      throw StateError('Invalid ICCID.');
    }

    ensureSession(revision);

    final profile = await _storage.readProfile();

    ensureSession(revision);

    final userId = profile?['user_id']?.toString() ?? '';

    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty || !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Authenticated partner required.');
    }

    return sha256
        .convert(
          utf8.encode(
            jsonEncode(['kpn-daily-physical-v1', userId, role, iccid]),
          ),
        )
        .toString();
  }

  Future<KpnDailyPendingOrder?> read(String iccid) async {
    final revision = AuthState.instance.sessionRevision;

    final key = await storageKey(iccid, revision);

    final raw = await _storage.readCheckoutReference(key);

    ensureSession(revision);

    if (raw == null) return null;

    final pending = KpnDailyPendingOrder.decode(raw);

    if (pending.input.iccid != iccid) {
      throw StateError('Pending ICCID mismatch.');
    }

    return pending;
  }

  Future<KpnDailyPendingOrder> reserve({
    required KpnDailyQuote quote,
    required bool confirmed,
  }) async {
    if (!confirmed || !quote.isFresh || !quote.input.isValid) {
      throw StateError('Invalid KPN confirmation.');
    }

    KpnDailyQuote.cents(quote.amountUsd);

    final revision = AuthState.instance.sessionRevision;

    final key = await storageKey(quote.input.iccid, revision);

    ensureSession(revision);

    if (!_active.add(key)) {
      throw StateError('KPN checkout already in progress.');
    }

    try {
      final existing = await _storage.readCheckoutReference(key);

      ensureSession(revision);

      if (existing != null) {
        throw StateError('Existing SIM top-up requires reconciliation.');
      }

      if (!quote.isFresh) {
        throw StateError('KPN quote expired.');
      }

      final pending = KpnDailyPendingOrder(
        input: quote.input,
        amountUsd: quote.amountUsd,
      );

      await _storage.saveCheckoutReference(key, pending.encode());

      ensureSession(revision);

      return pending;
    } finally {
      _active.remove(key);
    }
  }

  Future<KpnDailyStatus?> recover(String iccid, {ApiClient? apiClient}) async {
    final revision = AuthState.instance.sessionRevision;

    final key = await storageKey(iccid, revision);

    final raw = await _storage.readCheckoutReference(key);

    ensureSession(revision);

    if (raw == null) return null;

    final pending = KpnDailyPendingOrder.decode(raw);

    if (pending.input.iccid != iccid) {
      throw StateError('Pending ICCID mismatch.');
    }

    final result = await (apiClient ?? ApiClient()).get<KpnDailyStatus>(
      '/api/v1/mobile/worldmove/daily-status/',
      queryParameters: {'client_order_id': pending.input.reference},
      parser: KpnDailyStatus.fromResponse,
    );

    ensureSession(revision);

    final current = await _storage.readCheckoutReference(key);

    ensureSession(revision);

    if (current != raw) {
      throw StateError('Pending order changed.');
    }

    return result;
  }

  Future<void> close({
    required String iccid,
    required int orderId,
    required bool confirmed,
    ApiClient? apiClient,
  }) async {
    if (!confirmed || orderId <= 0) {
      throw StateError('KPN closure not confirmed.');
    }

    final revision = AuthState.instance.sessionRevision;

    final key = await storageKey(iccid, revision);

    ensureSession(revision);

    if (!_active.add(key)) {
      throw StateError('KPN operation in progress.');
    }

    try {
      final raw = await _storage.readCheckoutReference(key);

      ensureSession(revision);

      if (raw == null) {
        throw StateError('Pending order unavailable.');
      }

      final pending = KpnDailyPendingOrder.decode(raw);

      if (pending.input.iccid != iccid) {
        throw StateError('Pending ICCID mismatch.');
      }

      final result = await recover(iccid, apiClient: apiClient);

      ensureSession(revision);

      if (result == null || result.orderId != orderId || !result.canClose) {
        throw StateError('KPN financial reconciliation required.');
      }

      final current = await _storage.readCheckoutReference(key);

      ensureSession(revision);

      if (current != raw) {
        throw StateError('Pending order changed.');
      }

      await _storage.deleteCheckoutReference(key);
    } finally {
      _active.remove(key);
    }
  }
}
