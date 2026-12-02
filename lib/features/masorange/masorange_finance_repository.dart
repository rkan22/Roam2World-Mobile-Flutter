import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'masorange_catalog.dart';
import 'masorange_repository.dart';

class MasOrangeFinanceRepository {
  MasOrangeFinanceRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _guard = MasOrangeRepository(
        apiClient: apiClient,
        tokenStorage: tokenStorage,
      );

  final ApiClient _api;
  final MasOrangeRepository _guard;

  static const prepareEnabled = bool.fromEnvironment(
    'MASORANGE_MOBILE_PREPARE_ENABLED',
    defaultValue: false,
  );

  static final Set<int> _active = {};

  static Map<String, dynamic> validate(
    dynamic response,
    Map<String, dynamic> draft,
    bool physical,
  ) {
    if (response is! Map ||
        response['success'] != true ||
        response['provider'] != 'tiekom' ||
        response['read_only'] != true ||
        response['sim_type'] != (physical ? 'physical' : 'esim') ||
        response['draft_id'] != draft['draft_id'] ||
        response['client_id'] != draft['client_id'] ||
        response['supplier_code'] != draft['supplier_code'] ||
        response['client_order_id'] != draft['client_order_id'] ||
        response['order_id'] is! int ||
        (response['order_id'] as int) <= 0 ||
        response['bookkeeping_currency'] != 'USD' ||
        response['mobile_payment_enabled'] != false ||
        response['mobile_activation_enabled'] != false) {
      throw StateError('Financial order identity mismatch.');
    }

    if (MasOrangeCatalog.cents('${response['selling_price_eur']}') !=
        MasOrangeCatalog.cents('${draft['selling_price_eur']}')) {
      throw StateError('Financial order EUR mismatch.');
    }

    MasOrangeCatalog.cents('${response['wallet_charge_usd']}');

    return Map<String, dynamic>.from(response);
  }

  Future<Map<String, dynamic>> recover({
    required Map<String, dynamic> draft,
    required bool physical,
  }) async {
    final id = draft['draft_id'];

    if (id is! int || id <= 0) {
      throw StateError('Invalid draft ID.');
    }

    final revision = AuthState.instance.sessionRevision;

    await _guard.requirePartner(revision);

    final result = await _api.get<Map<String, dynamic>>(
      '/api/v1/tiekom/mobile/finance/$id/',
      queryParameters: {'type': physical ? 'physical' : 'esim'},
      parser: (response) => validate(response, draft, physical),
    );

    _guard.ensureSession(revision);

    return result;
  }

  Future<Map<String, dynamic>> prepare({
    required Map<String, dynamic> draft,
    required bool physical,
    required bool confirmed,
  }) async {
    final id = draft['draft_id'];

    if (!prepareEnabled ||
        !confirmed ||
        id is! int ||
        id <= 0 ||
        draft['success'] != true ||
        draft['status'] != 'blocked' ||
        draft['funds_reserved'] != false ||
        draft['supplier_activation_sent'] != false) {
      throw StateError('Financial preparation unavailable.');
    }

    final revision = AuthState.instance.sessionRevision;

    await _guard.requirePartner(revision);

    if (!_active.add(id)) {
      throw StateError('Preparation already in progress.');
    }

    try {
      final path = physical
          ? '/api/v1/tiekom/physical-sim/draft/$id/prepare-order/'
          : '/api/v1/tiekom/esim/draft/$id/stage-checkout/';

      final response = await _api.post<Map<String, dynamic>>(
        path,
        data: <String, dynamic>{},
        parser: (raw) {
          if (raw is! Map ||
              raw['success'] != true ||
              raw['draft_id'] != id ||
              raw['order_id'] is! int ||
              (raw['order_id'] as int) <= 0 ||
              raw['wallet_debited'] != false ||
              (!physical && raw['funds_reserved'] != false) ||
              (physical && raw['order_completed'] != false) ||
              raw['supplier_activation_sent'] != false) {
            throw StateError('Financial preparation requires review.');
          }

          return Map<String, dynamic>.from(raw);
        },
      );

      _guard.ensureSession(revision);

      final result = await recover(draft: draft, physical: physical);

      _guard.ensureSession(revision);

      if (result['order_id'] != response['order_id']) {
        throw StateError('Financial order mismatch.');
      }

      return result;
    } finally {
      _active.remove(id);
    }
  }
}
