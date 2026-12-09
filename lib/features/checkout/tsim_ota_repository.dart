import '../../core/api/api_client.dart';

class TsimOtaQuote {
  const TsimOtaQuote({
    required this.inventoryId,
    required this.iccid,
    required this.sku,
    required this.clientId,
    required this.amount,
  });
  final int inventoryId, clientId;
  final String iccid, sku;
  final double amount;
}

class TsimOtaRepository {
  TsimOtaRepository({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();
  final ApiClient _api;

  Future<TsimOtaQuote> preview({
    required String iccid,
    required String sku,
    required int clientId,
  }) async {
    if (!RegExp(r'^[0-9]{19,20}$').hasMatch(iccid) ||
        !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(sku) ||
        clientId <= 0) {
      throw StateError('Invalid SIM, package or customer.');
    }
    final enabled = await _api.get<bool>(
      '/api/v1/tsim/physical-ota-pay/',
      parser: (body) => body is Map && body['paid_checkout_enabled'] == true,
    );
    if (!enabled) throw StateError('Physical SIM checkout is not enabled.');
    final inventoryId = await _api.get<int>(
      '/api/v1/inventory/items/',
      queryParameters: {'provider': 'tsim', 'q': iccid},
      parser: (body) {
        dynamic rows = body;
        if (rows is Map) rows = rows['results'] ?? rows['data'];
        if (rows is Map) rows = rows['results'];
        if (rows is! List) throw StateError('Inventory could not be verified.');
        final matches = rows.whereType<Map>().where((row) {
          final meta = row['metadata'];
          return row['iccid']?.toString() == iccid &&
              row['provider'] == 'tsim' &&
              meta is Map &&
              meta['sim_type'] == 'physical' &&
              !const [
                'rejected',
                'quarantined',
              ].contains(meta['ota_verification']) &&
              const [
                'available',
                'reserved',
                'assigned',
                'activated',
              ].contains(row['status']);
        }).toList();
        if (matches.length != 1)
          throw StateError('SIM not available in your inventory.');
        final card = matches.single;
        final assigned = card['client_id'] ?? card['client'];
        if (assigned != null && int.tryParse('$assigned') != clientId) {
          throw StateError('SIM is assigned to another customer.');
        }
        final id = int.tryParse('${card['id']}') ?? 0;
        if (id <= 0) throw StateError('Invalid inventory identity.');
        return id;
      },
    );
    return _api.get<TsimOtaQuote>(
      '/api/v1/tsim/physical-ota-finance-preview/',
      queryParameters: {
        'inventory_id': inventoryId,
        'channel_dataplan_id': sku,
      },
      parser: (body) {
        if (body is! Map ||
            body['success'] != true ||
            int.tryParse('${body['inventory_id']}') != inventoryId ||
            body['channel_dataplan_id'] != sku ||
            body['price_status'] != 'server_pricing_quote' ||
            body['selling_currency'] != 'USD' ||
            body['wallet_sufficient'] != true ||
            body['provider_allocation_sufficient'] != true) {
          throw StateError('SIM preparation, pricing or balance check failed.');
        }
        final amount = double.tryParse('${body['selling_price']}');
        if (amount == null || !amount.isFinite || amount <= 0) {
          throw StateError('Invalid server quote.');
        }
        return TsimOtaQuote(
          inventoryId: inventoryId,
          iccid: iccid,
          sku: sku,
          clientId: clientId,
          amount: amount,
        );
      },
    );
  }
}
