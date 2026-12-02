import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';

class SimStockItem {
  const SimStockItem({
    required this.id,
    required this.iccid,
    required this.provider,
    required this.status,
    required this.clientId,
  });

  final int id;
  final String iccid;
  final String provider;
  final String status;
  final int? clientId;
}

class SimStockSnapshot {
  const SimStockSnapshot({required this.items, required this.truncated});

  final List<SimStockItem> items;
  final bool truncated;
}

class SimStockRepository {
  SimStockRepository({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  static SimStockSnapshot parse(dynamic data) {
    if (data is! Map ||
        data['success'] != true ||
        data['read_only'] != true ||
        data['data'] is! List ||
        data['truncated'] is! bool) {
      throw StateError('Invalid stock response.');
    }

    final ids = <int>{};
    final iccids = <String>{};

    final items = <SimStockItem>[];

    for (final row in data['data'] as List) {
      if (row is! Map ||
          row['id'] is! int ||
          (row['id'] as int) <= 0 ||
          row['iccid'] is! String ||
          !RegExp(r'^[0-9]{19,20}$').hasMatch(row['iccid'] as String) ||
          row['provider'] is! String ||
          row['package_type'] != 'physical' ||
          !const {
            'available',
            'reserved',
            'assigned',
            'activated',
            'suspended',
            'expired',
            'lost',
          }.contains(row['status']) ||
          (row['client_id'] != null &&
              (row['client_id'] is! int || (row['client_id'] as int) <= 0))) {
        throw StateError('Invalid SIM inventory row.');
      }

      if (!ids.add(row['id'] as int) || !iccids.add(row['iccid'] as String)) {
        throw StateError('Duplicate inventory row.');
      }

      items.add(
        SimStockItem(
          id: row['id'] as int,
          iccid: row['iccid'] as String,
          provider: row['provider'] as String,
          status: row['status'] as String,
          clientId: row['client_id'] as int?,
        ),
      );
    }

    if (items.length != data['count']) {
      throw StateError('Inventory count mismatch.');
    }

    return SimStockSnapshot(
      items: List.unmodifiable(items),
      truncated: data['truncated'] as bool,
    );
  }

  Future<SimStockSnapshot> fetch() async {
    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    if (!auth.isAuthenticated) {
      throw StateError('Session expired.');
    }

    final result = await _api.get<SimStockSnapshot>(
      '/api/v1/mobile/sim-stock/',
      parser: parse,
    );

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('Stock session changed.');
    }

    return result;
  }
}
