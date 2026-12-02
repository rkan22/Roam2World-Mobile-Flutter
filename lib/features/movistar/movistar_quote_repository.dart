import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'movistar_quote.dart';

class MovistarQuoteRepository {
  MovistarQuoteRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _storage;

  Future<MovistarQuote> fetchQuote(String packageId) async {
    if (!RegExp(r'^MOVISTAR-UNL-[A-Z0-9-]+$').hasMatch(packageId)) {
      throw ArgumentError('Invalid Movistar package.');
    }

    final revision = AuthState.instance.sessionRevision;
    final profile = await _storage.readProfile();

    if (!const {'reseller', 'dealer'}.contains(profile?['role']) ||
        AuthState.instance.sessionRevision != revision) {
      throw StateError('Invalid checkout session.');
    }

    final result = await _apiClient.get<MovistarQuote>(
      '/api/v1/activationsim/sales/movistar/quote/$packageId/',
      parser: (response) =>
          MovistarQuote.fromResponse(response, packageId: packageId),
    );

    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }

    if (!result.isFresh) {
      throw StateError('Price quote expired.');
    }

    return result;
  }
}
