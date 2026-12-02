import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';

class LlamayaStockRepository {
  LlamayaStockRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  static List<String> parseAvailableStock(dynamic response) {
    if (response is! Map || response['data'] is! List) {
      return const [];
    }

    final stock = <String>{};

    for (final row in response['data'] as List) {
      if (row is! Map || row['status'] != 'available') {
        continue;
      }

      final iccid = row['iccid'];

      if (iccid is! String || !RegExp(r'^[0-9]{19,20}$').hasMatch(iccid)) {
        continue;
      }

      stock.add(iccid);
    }

    return stock.toList(growable: false);
  }

  Future<List<String>> fetchAvailableStock() async {
    final revision = AuthState.instance.sessionRevision;

    final result = await _apiClient.get<List<String>>(
      '/api/v1/activationsim/sales/physical-sims/',
      parser: parseAvailableStock,
    );

    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('SIM stock session changed.');
    }

    return result;
  }
}
