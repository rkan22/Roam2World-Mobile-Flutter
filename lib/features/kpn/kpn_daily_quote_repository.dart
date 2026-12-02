import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'kpn_daily_quote.dart';

class KpnDailyQuoteRepository {
  KpnDailyQuoteRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  Future<KpnDailyQuote> fetch(KpnDailyQuoteInput input) async {
    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    void ensureSession() {
      if (!auth.isAuthenticated || auth.sessionRevision != revision) {
        throw StateError('Quote session changed.');
      }
    }

    ensureSession();

    final data = input.toJson();
    final profile = await _storage.readProfile();

    ensureSession();

    final userId = profile?['user_id']?.toString() ?? '';

    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty || !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Authenticated partner required.');
    }

    final result = await _apiClient.post<KpnDailyQuote>(
      '/api/v1/mobile/worldmove/daily-quote/',
      data: data,
      parser: (response) => KpnDailyQuote.fromResponse(response, input: input),
    );

    ensureSession();

    if (!result.isFresh) {
      throw StateError('Price quote expired.');
    }

    return result;
  }
}
