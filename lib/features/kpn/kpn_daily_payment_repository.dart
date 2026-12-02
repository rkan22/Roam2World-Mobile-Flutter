import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'kpn_daily_storage.dart';
import 'kpn_daily_quote.dart';
import 'kpn_daily_status.dart';

class KpnDailyPaymentRepository {
  KpnDailyPaymentRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = KpnDailyStorage(storage: tokenStorage);

  final ApiClient _api;
  final KpnDailyStorage _storage;

  static const paymentEnabled = bool.fromEnvironment(
    'KPN_DAILY_MOBILE_CHECKOUT_ENABLED',
    defaultValue: false,
  );

  Future<KpnDailyStatus> submit({
    required KpnDailyQuote quote,
    required bool confirmed,
  }) async {
    if (!paymentEnabled || !confirmed || !quote.isFresh) {
      throw StateError('KPN payment unavailable.');
    }

    final revision = AuthState.instance.sessionRevision;

    _storage.ensureSession(revision);

    final pending = await _storage.reserve(quote: quote, confirmed: confirmed);

    _storage.ensureSession(revision);

    if (!quote.isFresh) {
      throw StateError('KPN quote expired.');
    }

    final result = await _api.post<int>(
      '/api/v1/mobile/worldmove/topup/',
      data: {...pending.input.toJson(), 'quoted_charge_usd': pending.amountUsd},
      parser: (response) {
        if (response is! Map ||
            response['order_id'] is! int ||
            (response['order_id'] as int) <= 0) {
          throw StateError('Top-up requires reconciliation.');
        }

        return response['order_id'] as int;
      },
    );

    _storage.ensureSession(revision);

    final status = await _storage.recover(pending.input.iccid, apiClient: _api);

    if (status == null || status.orderId != result) {
      throw StateError('Top-up requires reconciliation.');
    }

    return status;
  }
}
