import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import 'esim_catalog.dart';

class EsimsRepository {
  EsimsRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  Future<EsimCatalog> fetchEsims({String? search, String? status, int? limit, int? offset}) {
    return _apiClient.get<EsimCatalog>(
      ApiEndpoints.mobileEsims,
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (status != null && status.isNotEmpty) 'status': status,
      },
      parser: EsimCatalog.fromResponse,
    );
  }

  Future<EsimCatalog> fetchPhysicalInventory({int offset = 0}) =>
      _apiClient.get<EsimCatalog>(
        '/api/v1/mobile/physical-inventory/',
        queryParameters: {'offset': offset},
        parser: EsimCatalog.fromResponse,
      );

  Future<EsimCatalog> fetchOwnedInventory() async {
    final rows = <String, MobileEsim>{};
    int? stock;
    var offset = 0;
    while (true) {
      final page = await fetchEsims(limit: 100, offset: offset);
      for (final row in page.esims) {
        if (row.id > 0) rows[row.inventoryKey] = row;
      }
      if (!page.hasMore) break;
      if (page.count <= 0) throw StateError('Invalid inventory pagination.');
      offset += page.count;
    }
    offset = 0;
    while (true) {
      final page = await fetchPhysicalInventory(offset: offset);
      stock ??= page.stockTotal;
      for (final row in page.esims) {
        if (row.isSupplemental && row.isPhysical) {
          rows.putIfAbsent(row.inventoryKey, () => row);
        }
      }
      if (!page.hasMore) break;
      offset += 100;
    }
    return EsimCatalog(esims: rows.values.toList(), count: rows.length,
        stockTotal: stock, totalCount: rows.length);
  }

  Map<String, dynamic> _responseMap(dynamic value) {
    if (value is! Map || value['success'] == false || value['isSuccess'] == false) {
      throw StateError('Provider data is unavailable.');
    }
    return Map<String, dynamic>.from(value);
  }

  Future<Map<String, dynamic>> fetchOwnedUsage(MobileEsim line, {bool live = false}) async {
    if (live) {
      final request = line.capabilities['live_usage_request'];
      if (request is! Map || request['method'] != 'POST' ||
          request['verified_response_field'] != 'verified_usage' ||
          line.id <= 0 || line.iccid.isEmpty) {
        throw StateError('Verified live usage is unavailable.');
      }
      final path = request['path'];
      final body = request['body'];
      final tsim = line.providerKey.toLowerCase() == 'tsim' &&
          path == '/api/v1/tsim/usage/' && line.isExplicitEsim;
      final worldmove = line.providerKey.toLowerCase() == 'worldmove' &&
          path == '/api/v1/worldmove/usage-status/' &&
          (line.isExplicitEsim || line.isPhysical);
      final key = worldmove && line.isPhysical ? 'simNum' : 'iccid';
      if ((!tsim && !worldmove) || body is! Map ||
          body.length != 1 || body[key] != line.iccid) {
        throw StateError('Invalid owned usage request.');
      }
      final result = await _apiClient.post<Map<String, dynamic>>(
        path as String, data: {key: line.iccid}, parser: _responseMap);
      final verified = result['verified_usage'];
      if (verified is! Map) throw StateError('No verified supplier usage returned.');
      return {...Map<String, dynamic>.from(verified), 'source': 'verified_supplier_response'};
    }
    if (line.id <= 0 || line.capabilities['usage'] != true) {
      throw StateError('Stored usage is unavailable.');
    }
    final result = await _apiClient.post<Map<String, dynamic>>(
      '/api/v1/mobile/esims/${line.id}/usage/', data: const {}, parser: _responseMap);
    if (result['usage'] is! Map) throw StateError('Usage snapshot unavailable.');
    return Map<String, dynamic>.from(result['usage'] as Map);
  }

  Future<Map<String, dynamic>> fetchPhysicalTracking(MobileEsim line, {bool refresh = false}) async {
    final request = line.capabilities['tracking_workspace_request'];
    final id = line.recordId.replaceFirst('cxtravel-physical-', '');
    if (!line.isSupplemental || line.source != 'cxtravel_physical' ||
        int.tryParse(id) == null || request is! Map || request['method'] != 'GET' ||
        request['path'] != '/api/v1/cxtravel/physical-sim/lines/$id/owned-tracking/') {
      throw StateError('Tracking workspace unavailable.');
    }
    final path = request['path'] as String;
    final root = await _apiClient.get<Map<String, dynamic>>(path, parser: _responseMap);
    final data = root['data'] is Map ? Map<String, dynamic>.from(root['data'] as Map) : root;
    if (!refresh) return data;
    if (data['usage_query_enabled'] != true) throw StateError('Live tracking is not approved.');
    final updated = await _apiClient.post<Map<String, dynamic>>(path, data: const {}, parser: _responseMap);
    return updated['data'] is Map ? Map<String, dynamic>.from(updated['data'] as Map) : updated;
  }

  Future<MobileEsim> fetchEsimDetail(int id) {
    return _apiClient.get<MobileEsim>(
      ApiEndpoints.mobileEsimDetail(id),
      parser: (response) {
        final root = Map<String, dynamic>.from(response as Map);
        final data = root['data'] is Map
            ? Map<String, dynamic>.from(root['data'] as Map)
            : root;
        final item = data['esim'] is Map
            ? Map<String, dynamic>.from(data['esim'] as Map)
            : data;
        return MobileEsim.fromJson(item);
      },
    );
  }

  Future<List<MobileRenewalOption>> fetchRenewalOptions(MobileEsim esim) async {
    final provider = esim.providerKey.toLowerCase();
    final path = provider.contains('tgt') || provider.contains('balkan')
        ? ApiEndpoints.mobileTgtRenewalOptions(esim.id)
        : provider.contains('vodafone') || provider.contains('airhub')
        ? ApiEndpoints.mobileVodafoneRenewalOptions(esim.id)
        : null;
    if (path == null) return const [];

    return _apiClient.get<List<MobileRenewalOption>>(
      path,
      parser: (response) {
        final root = Map<String, dynamic>.from(response as Map);
        final data = root['data'] is Map
            ? Map<String, dynamic>.from(root['data'] as Map)
            : root;
        final rows = data['renewal_options'];
        if (rows is! List) return const [];
        return rows
            .whereType<Map>()
            .map(
              (item) =>
                  MobileRenewalOption.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      },
    );
  }

  Future<String> renewTgtEsim(
    int id, {
    String? productCode,
    int? dataGb,
    double? finalPrice,
  }) {
    return _apiClient.post<String>(
      ApiEndpoints.mobileTgtRenew,
      data: {
        'esim_id': id,
        'source': 'mobile',
        'product_code': productCode,
        'renewal_data_gb': dataGb,
        'final_price': finalPrice,
      },
      parser: (response) {
        final root = Map<String, dynamic>.from(response as Map);
        return '${root['message'] ?? root['data']?['message'] ?? 'Renewal submitted.'}';
      },
    );
  }

  Future<String> renewVodafoneEsim(int id, int dataGb, {double? finalPrice}) {
    return _apiClient.post<String>(
      ApiEndpoints.mobileVodafoneRenew,
      data: {
        'esim_id': id,
        'renewal_data_gb': dataGb,
        'source': 'mobile',
        'final_price': finalPrice,
      },
      parser: (response) {
        final root = Map<String, dynamic>.from(response as Map);
        return '${root['message'] ?? 'Vodafone renewal submitted.'}';
      },
    );
  }
}
