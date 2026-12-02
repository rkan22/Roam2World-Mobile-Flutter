import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'pluscell_catalog.dart';

class PluscellCatalogRepository {
  PluscellCatalogRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  Future<PluscellCatalog> fetch() async {
    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    void ensureSession() {
      if (!auth.isAuthenticated || auth.sessionRevision != revision) {
        throw StateError('Pluscell session changed.');
      }
    }

    ensureSession();

    final profile = await _storage.readProfile();

    ensureSession();

    if (!const {'reseller', 'dealer'}.contains(profile?['role']?.toString()) ||
        (profile?['user_id']?.toString() ?? '').isEmpty) {
      throw StateError('Partner account required.');
    }

    final result = await _api.get<PluscellCatalog>(
      '/api/v1/tsim/pluscell-catalog/',
      parser: PluscellCatalog.fromResponse,
    );

    ensureSession();

    return result;
  }
}
