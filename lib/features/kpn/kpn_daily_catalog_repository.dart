import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'kpn_daily_catalog.dart';

class KpnDailyCatalogRepository {
  KpnDailyCatalogRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  Future<KpnDailyCatalog> fetch() async {
    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    if (!auth.isAuthenticated) {
      throw StateError('Authenticated partner required.');
    }

    final profile = await _storage.readProfile();

    if (auth.sessionRevision != revision) {
      throw StateError('Catalog session changed.');
    }

    final userId = profile?['user_id']?.toString() ?? '';
    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty || !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Authenticated partner required.');
    }

    final catalog = await _apiClient.get<KpnDailyCatalog>(
      ApiEndpoints.mobileWorldmovePackages,
      queryParameters: const {'scope': 'all', 'daily_topup_preview': '1'},
      parser: (response) => KpnDailyCatalog.fromResponse(response, role: role),
    );

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('Catalog session changed.');
    }

    return catalog;
  }
}
