import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';

class MovistarHistoryQrRepository {
  MovistarHistoryQrRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  static String parse(dynamic response, int orderId) {
    if (orderId <= 0 ||
        response is! Map ||
        response['provider'] != 'movistar_api' ||
        response['order_id'] != orderId ||
        response['state'] != 'delivered' ||
        response['qr_ready'] != true ||
        response['read_only'] != true ||
        response['source'] != 'stored_original_activation' ||
        response['new_qr_issued'] != false ||
        response['wallet_charged'] != false) {
      throw StateError('Invalid stored QR response.');
    }

    final code = response['activation_code'];

    if (code is! String || !code.startsWith(r'LPA:1$') || code.length > 4096) {
      throw StateError('Invalid activation code.');
    }

    final parts = code.split(r'$');

    if (parts.length < 3 ||
        parts[1].trim().isEmpty ||
        parts[2].trim().isEmpty) {
      throw StateError('Invalid activation code.');
    }

    return code;
  }

  Future<String> fetch(int orderId) async {
    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    if (!auth.isAuthenticated || orderId <= 0) {
      throw StateError('Invalid order session.');
    }

    final code = await _apiClient.get<String>(
      '/api/v1/activationsim/sales/movistar/'
      'order-history/$orderId/qr/',
      parser: (response) => parse(response, orderId),
    );

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('Order session changed.');
    }

    return code;
  }
}
