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
      if (page.esims.isEmpty) throw StateError('Invalid inventory pagination.');
      offset += page.esims.length;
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

  Future<Map<String, dynamic>> fetchLlamayaOwnedUsage(MobileEsim line) async {
    final descriptor = line.capabilities['live_usage_request'];
    final reference = line.reference;
    if (!line.isSupplemental || !line.isPhysical ||
        line.source != 'activationsim_physical' ||
        descriptor is! Map || descriptor['method'] != 'GET' ||
        reference.isEmpty || reference == '.' || reference == '..' ||
        reference.contains('/') || reference.contains(String.fromCharCode(92))) {
      throw StateError('Owned Llamaya usage unavailable.');
    }
    final path = '/api/v1/activationsim/sales/lines/${Uri.encodeComponent(reference)}/usage/';
    if (descriptor['path'] != path) throw StateError('Usage reference mismatch.');
    final root = await _apiClient.get<Map<String, dynamic>>(path, parser: _responseMap);
    final payload = root['data'];
    if (payload is! Map || payload['simulated'] != false ||
        payload['dataSource'] != 'masorange_readonly' ||
        !const ['in-use', 'active'].contains(payload['lineStatus'])) {
      throw StateError('No verified operator reading.');
    }
    String phone(dynamic value) {
      final text = value?.toString() ?? '';
      return RegExp(r'^(?:\+34)?[0-9]{9}$').hasMatch(text)
          ? text.substring(text.length - 9) : '';
    }
    if (phone(line.mobileNumber).isEmpty ||
        phone(payload['msisdn']) != phone(line.mobileNumber)) {
      throw StateError('Usage phone mismatch.');
    }
    return {'line_status': payload['lineStatus'],
      'usage_verified': false, 'source': 'masorange_readonly'};
  }

  Future<List<OwnedPlanQuote>> fetchOwnedPlanQuotes(MobileEsim line) async {
    final renewal = line.capabilities['renewal_options_request'];
    final topup = line.capabilities['topup_options_request'];
    if (line.id <= 0) return const [];
    if (line.providerKey.toLowerCase() == 'tsim' && line.isExplicitEsim &&
        renewal is Map && renewal['method'] == 'GET' &&
        renewal['path'] == '/api/v1/tsim/esim-renewal-packages/' &&
        renewal['query'] is Map && renewal['query']['iccid'] == line.iccid) {
      final root = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/tsim/esim-renewal-packages/',
        queryParameters: {'iccid': line.iccid}, parser: _responseMap);
      if ('${root['esim_id']}' != '${line.id}' || root['iccid'] != line.iccid) {
        throw StateError('Renewal quote ownership mismatch.');
      }
      final rows = root['packages'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().where((row) =>
        row['price_status'] == 'server_pricing_quote' &&
        row['selling_currency'] == 'USD').map((row) =>
          OwnedPlanQuote(
            id: '${row['channel_dataplan_id'] ?? ''}',
            name: '${row['name'] ?? 'Data package'}',
            days: int.tryParse('${row['days']}'),
            usdPrice: double.tryParse('${row['selling_price']}'),
            released: root['paid_checkout_enabled'] == true && line.capabilities['renew'] == true,
          )).where((row) => row.valid).toList();
    }
    if (line.providerKey.toLowerCase() == 'worldmove' && line.isPhysical &&
        topup is Map && topup['method'] == 'GET' &&
        topup['path'] == '/api/v1/mobile/worldmove/packages/' &&
        topup['query'] is Map) {
      final query = topup['query'] as Map;
      final sku = '${topup['supplier_sku'] ?? ''}';
      final turkey = query['turkey_premium_preview'] == '1' && sku == 'WM-TR-10MAX';
      final kpn = query['daily_topup_preview'] == '1' && sku.isNotEmpty && sku != 'WM-TR-10MAX';
      if (!turkey && !kpn) return const [];
      final root = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/mobile/worldmove/packages/',
        queryParameters: {'scope': 'physical',
          if (turkey) 'turkey_premium_preview': '1',
          if (kpn) 'daily_topup_preview': '1',
        }, parser: _responseMap);
      final rows = root['packages'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().where((row) =>
        row['is_esim'] == false &&
        (row['supplier_sku'] ?? row['supplier_product_code']) == sku &&
        row['preview_pricing'] is Map &&
        row['preview_pricing']['is_price_visible'] == true &&
        row['preview_pricing']['currency'] == 'USD').map((row) =>
          OwnedPlanQuote(
            id: '${row['id'] ?? ''}',
            name: '${row['name'] ?? 'Data package'}',
            days: int.tryParse('${row['package_validity']}'),
            usdPrice: double.tryParse('${row['preview_pricing']['charge_amount']}'),
            released: row['checkout_enabled'] == true &&
                row['purchase_enabled'] == true &&
                line.capabilities['topup'] == true,
          )).where((row) => row.valid &&
              row.id == '$sku-${row.days}D').toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>> fetchWorldmoveTopupStatus(String reference) {
    return _apiClient.get<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/daily-status/',
      queryParameters: {'client_order_id': reference}, parser: _responseMap);
  }

  Future<Map<String, dynamic>> submitOwnedWorldmoveTopup(
    MobileEsim line, OwnedPlanQuote quote, {
    required String reference,
    required String payment,
  }) async {
    final request = line.capabilities['topup_checkout_request'];
    final options = line.capabilities['topup_options_request'];
    if (line.id <= 0 || !line.isPhysical ||
        line.providerKey.toLowerCase() != 'worldmove' ||
        line.capabilities['topup'] != true || !quote.valid || !quote.released ||
        request is! Map || request['method'] != 'POST' ||
        request['path'] != '/api/v1/mobile/worldmove/topup/' ||
        request['body'] is! Map || options is! Map ||
        !RegExp(r'^[0-9]{20}$').hasMatch(line.iccid) ||
        !const ['cash', 'bank_transfer', 'credit_card'].contains(payment) ||
        !RegExp(r'^[a-zA-Z0-9_-]{8,80}$').hasMatch(reference)) {
      throw StateError('Top-up checkout is unavailable.');
    }
    final body = request['body'] as Map;
    final customer = int.tryParse('${body['client_id']}');
    final sku = options['supplier_sku'];
    if (body['simNum'] != line.iccid || customer == null || customer <= 0 ||
        quote.days == null || quote.id != '$sku-${quote.days}D') {
      throw StateError('Top-up identity mismatch.');
    }
    final current = await fetchOwnedPlanQuotes(line);
    if (!current.any((p) => p.id == quote.id && p.released &&
        p.usdPrice == quote.usdPrice)) {
      throw StateError('Quote changed. Refresh packages before ordering.');
    }
    return _apiClient.post<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/topup/',
      data: {
        'simNum': line.iccid,
        'client_id': customer,
        'wmproductId': quote.id,
        'client_order_id': reference,
        'customer_payment_method': payment,
        'quoted_charge_usd': quote.usdPrice!.toStringAsFixed(2),
      },
      parser: (value) => Map<String, dynamic>.from(value as Map),
    );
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(line.iccid) ||
        !const ['cash', 'bank_transfer', 'credit_card'].contains(payment) ||
        !RegExp(r'^[a-zA-Z0-9_-]{8,80}(int id) {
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(reference)) {
      throw StateError('Top-up checkout is unavailable.');
    }
    final body = request['body'] as Map;
    final customer = int.tryParse('${body['client_id']}');
    final sku = options['supplier_sku'];
    if (body['simNum'] != line.iccid || customer == null || customer <= 0 ||
        quote.days == null || quote.id != '$sku-${quote.days}D') {
      throw StateError('Top-up identity mismatch.');
    }
    final current = await fetchOwnedPlanQuotes(line);
    if (!current.any((p) => p.id == quote.id && p.released &&
        p.usdPrice == quote.usdPrice)) {
      throw StateError('Quote changed. Refresh packages before ordering.');
    }
    return _apiClient.post<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/topup/',
      data: {
        'simNum': line.iccid,
        'client_id': customer,
        'wmproductId': quote.id,
        'client_order_id': reference,
        'customer_payment_method': payment,
        'quoted_charge_usd': quote.usdPrice!.toStringAsFixed(2),
      },
      parser: (value) => Map<String, dynamic>.from(value as Map),
    );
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(path)) {
      throw StateError('Invalid usage endpoint.');
    }
    final segment = path.split('/')[6];
    final reference = Uri.decodeComponent(segment);
    if (reference.isEmpty || reference == '.' || reference == '..' ||
        reference.contains('/') || reference.contains(r'\') ||
        reference != line.reference) {
      throw StateError('Usage reference mismatch.');
    }
    final root = await _apiClient.get<Map<String, dynamic>>(path, parser: _responseMap);
    final payload = root['data'];
    if (payload is! Map || payload['simulated'] != false ||
        payload['dataSource'] != 'masorange_readonly' ||
        !const ['in-use', 'active'].contains(payload['lineStatus'])) {
      throw StateError('No verified operator reading.');
    }
    String phone(dynamic value) {
      final text = '$value';
      return RegExp(r'^(?:\+34)?[0-9]{9}(MobileEsim line) async {
    final renewal = line.capabilities['renewal_options_request'];
    final topup = line.capabilities['topup_options_request'];
    if (line.id <= 0) return const [];
    if (line.providerKey.toLowerCase() == 'tsim' && line.isExplicitEsim &&
        renewal is Map && renewal['method'] == 'GET' &&
        renewal['path'] == '/api/v1/tsim/esim-renewal-packages/' &&
        renewal['query'] is Map && renewal['query']['iccid'] == line.iccid) {
      final root = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/tsim/esim-renewal-packages/',
        queryParameters: {'iccid': line.iccid}, parser: _responseMap);
      if ('${root['esim_id']}' != '${line.id}' || root['iccid'] != line.iccid) {
        throw StateError('Renewal quote ownership mismatch.');
      }
      final rows = root['packages'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().where((row) =>
        row['price_status'] == 'server_pricing_quote' &&
        row['selling_currency'] == 'USD').map((row) =>
          OwnedPlanQuote(
            id: '${row['channel_dataplan_id'] ?? ''}',
            name: '${row['name'] ?? 'Data package'}',
            days: int.tryParse('${row['days']}'),
            usdPrice: double.tryParse('${row['selling_price']}'),
            released: root['paid_checkout_enabled'] == true && line.capabilities['renew'] == true,
          )).where((row) => row.valid).toList();
    }
    if (line.providerKey.toLowerCase() == 'worldmove' && line.isPhysical &&
        topup is Map && topup['method'] == 'GET' &&
        topup['path'] == '/api/v1/mobile/worldmove/packages/' &&
        topup['query'] is Map) {
      final query = topup['query'] as Map;
      final sku = '${topup['supplier_sku'] ?? ''}';
      final turkey = query['turkey_premium_preview'] == '1' && sku == 'WM-TR-10MAX';
      final kpn = query['daily_topup_preview'] == '1' && sku.isNotEmpty && sku != 'WM-TR-10MAX';
      if (!turkey && !kpn) return const [];
      final root = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/mobile/worldmove/packages/',
        queryParameters: {'scope': 'physical',
          if (turkey) 'turkey_premium_preview': '1',
          if (kpn) 'daily_topup_preview': '1',
        }, parser: _responseMap);
      final rows = root['packages'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().where((row) =>
        row['is_esim'] == false &&
        (row['supplier_sku'] ?? row['supplier_product_code']) == sku &&
        row['preview_pricing'] is Map &&
        row['preview_pricing']['is_price_visible'] == true &&
        row['preview_pricing']['currency'] == 'USD').map((row) =>
          OwnedPlanQuote(
            id: '${row['id'] ?? ''}',
            name: '${row['name'] ?? 'Data package'}',
            days: int.tryParse('${row['package_validity']}'),
            usdPrice: double.tryParse('${row['preview_pricing']['charge_amount']}'),
            released: row['checkout_enabled'] == true &&
                row['purchase_enabled'] == true &&
                line.capabilities['topup'] == true,
          )).where((row) => row.valid &&
              row.id == '$sku-${row.days}D').toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>> fetchWorldmoveTopupStatus(String reference) {
    return _apiClient.get<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/daily-status/',
      queryParameters: {'client_order_id': reference}, parser: _responseMap);
  }

  Future<Map<String, dynamic>> submitOwnedWorldmoveTopup(
    MobileEsim line, OwnedPlanQuote quote, {
    required String reference,
    required String payment,
  }) async {
    final request = line.capabilities['topup_checkout_request'];
    final options = line.capabilities['topup_options_request'];
    if (line.id <= 0 || !line.isPhysical ||
        line.providerKey.toLowerCase() != 'worldmove' ||
        line.capabilities['topup'] != true || !quote.valid || !quote.released ||
        request is! Map || request['method'] != 'POST' ||
        request['path'] != '/api/v1/mobile/worldmove/topup/' ||
        request['body'] is! Map || options is! Map ||
        !RegExp(r'^[0-9]{20}(int id) {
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(line.iccid) ||
        !const ['cash', 'bank_transfer', 'credit_card'].contains(payment) ||
        !RegExp(r'^[a-zA-Z0-9_-]{8,80}(int id) {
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(reference)) {
      throw StateError('Top-up checkout is unavailable.');
    }
    final body = request['body'] as Map;
    final customer = int.tryParse('${body['client_id']}');
    final sku = options['supplier_sku'];
    if (body['simNum'] != line.iccid || customer == null || customer <= 0 ||
        quote.days == null || quote.id != '$sku-${quote.days}D') {
      throw StateError('Top-up identity mismatch.');
    }
    final current = await fetchOwnedPlanQuotes(line);
    if (!current.any((p) => p.id == quote.id && p.released &&
        p.usdPrice == quote.usdPrice)) {
      throw StateError('Quote changed. Refresh packages before ordering.');
    }
    return _apiClient.post<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/topup/',
      data: {
        'simNum': line.iccid,
        'client_id': customer,
        'wmproductId': quote.id,
        'client_order_id': reference,
        'customer_payment_method': payment,
        'quoted_charge_usd': quote.usdPrice!.toStringAsFixed(2),
      },
      parser: (value) => Map<String, dynamic>.from(value as Map),
    );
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(text)
          ? text.substring(text.length - 9) : '';
    }
    if (phone(line.mobileNumber).isEmpty ||
        phone(payload['msisdn']) != phone(line.mobileNumber)) {
      throw StateError('Usage phone mismatch.');
    }
    // Do not aggregate bonuses without server-confirmed package identity.
    // Only return the verified line status; never expose raw supplier data.
    return {'line_status': payload['lineStatus'],
      'usage_verified': false, 'source': 'masorange_readonly'};
  }

  Future<List<OwnedPlanQuote>> fetchOwnedPlanQuotes(MobileEsim line) async {
    final renewal = line.capabilities['renewal_options_request'];
    final topup = line.capabilities['topup_options_request'];
    if (line.id <= 0) return const [];
    if (line.providerKey.toLowerCase() == 'tsim' && line.isExplicitEsim &&
        renewal is Map && renewal['method'] == 'GET' &&
        renewal['path'] == '/api/v1/tsim/esim-renewal-packages/' &&
        renewal['query'] is Map && renewal['query']['iccid'] == line.iccid) {
      final root = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/tsim/esim-renewal-packages/',
        queryParameters: {'iccid': line.iccid}, parser: _responseMap);
      if ('${root['esim_id']}' != '${line.id}' || root['iccid'] != line.iccid) {
        throw StateError('Renewal quote ownership mismatch.');
      }
      final rows = root['packages'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().where((row) =>
        row['price_status'] == 'server_pricing_quote' &&
        row['selling_currency'] == 'USD').map((row) =>
          OwnedPlanQuote(
            id: '${row['channel_dataplan_id'] ?? ''}',
            name: '${row['name'] ?? 'Data package'}',
            days: int.tryParse('${row['days']}'),
            usdPrice: double.tryParse('${row['selling_price']}'),
            released: root['paid_checkout_enabled'] == true && line.capabilities['renew'] == true,
          )).where((row) => row.valid).toList();
    }
    if (line.providerKey.toLowerCase() == 'worldmove' && line.isPhysical &&
        topup is Map && topup['method'] == 'GET' &&
        topup['path'] == '/api/v1/mobile/worldmove/packages/' &&
        topup['query'] is Map) {
      final query = topup['query'] as Map;
      final sku = '${topup['supplier_sku'] ?? ''}';
      final turkey = query['turkey_premium_preview'] == '1' && sku == 'WM-TR-10MAX';
      final kpn = query['daily_topup_preview'] == '1' && sku.isNotEmpty && sku != 'WM-TR-10MAX';
      if (!turkey && !kpn) return const [];
      final root = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/mobile/worldmove/packages/',
        queryParameters: {'scope': 'physical',
          if (turkey) 'turkey_premium_preview': '1',
          if (kpn) 'daily_topup_preview': '1',
        }, parser: _responseMap);
      final rows = root['packages'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().where((row) =>
        row['is_esim'] == false &&
        (row['supplier_sku'] ?? row['supplier_product_code']) == sku &&
        row['preview_pricing'] is Map &&
        row['preview_pricing']['is_price_visible'] == true &&
        row['preview_pricing']['currency'] == 'USD').map((row) =>
          OwnedPlanQuote(
            id: '${row['id'] ?? ''}',
            name: '${row['name'] ?? 'Data package'}',
            days: int.tryParse('${row['package_validity']}'),
            usdPrice: double.tryParse('${row['preview_pricing']['charge_amount']}'),
            released: row['checkout_enabled'] == true &&
                row['purchase_enabled'] == true &&
                line.capabilities['topup'] == true,
          )).where((row) => row.valid &&
              row.id == '$sku-${row.days}D').toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>> fetchWorldmoveTopupStatus(String reference) {
    return _apiClient.get<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/daily-status/',
      queryParameters: {'client_order_id': reference}, parser: _responseMap);
  }

  Future<Map<String, dynamic>> submitOwnedWorldmoveTopup(
    MobileEsim line, OwnedPlanQuote quote, {
    required String reference,
    required String payment,
  }) async {
    final request = line.capabilities['topup_checkout_request'];
    final options = line.capabilities['topup_options_request'];
    if (line.id <= 0 || !line.isPhysical ||
        line.providerKey.toLowerCase() != 'worldmove' ||
        line.capabilities['topup'] != true || !quote.valid || !quote.released ||
        request is! Map || request['method'] != 'POST' ||
        request['path'] != '/api/v1/mobile/worldmove/topup/' ||
        request['body'] is! Map || options is! Map ||
        !RegExp(r'^[0-9]{20}(int id) {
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(line.iccid) ||
        !const ['cash', 'bank_transfer', 'credit_card'].contains(payment) ||
        !RegExp(r'^[a-zA-Z0-9_-]{8,80}(int id) {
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
).hasMatch(reference)) {
      throw StateError('Top-up checkout is unavailable.');
    }
    final body = request['body'] as Map;
    final customer = int.tryParse('${body['client_id']}');
    final sku = options['supplier_sku'];
    if (body['simNum'] != line.iccid || customer == null || customer <= 0 ||
        quote.days == null || quote.id != '$sku-${quote.days}D') {
      throw StateError('Top-up identity mismatch.');
    }
    final current = await fetchOwnedPlanQuotes(line);
    if (!current.any((p) => p.id == quote.id && p.released &&
        p.usdPrice == quote.usdPrice)) {
      throw StateError('Quote changed. Refresh packages before ordering.');
    }
    return _apiClient.post<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/topup/',
      data: {
        'simNum': line.iccid,
        'client_id': customer,
        'wmproductId': quote.id,
        'client_order_id': reference,
        'customer_payment_method': payment,
        'quoted_charge_usd': quote.usdPrice!.toStringAsFixed(2),
      },
      parser: (value) => Map<String, dynamic>.from(value as Map),
    );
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


class OwnedPlanQuote {
  const OwnedPlanQuote({required this.id, required this.name, required this.days,
    required this.usdPrice, required this.released});
  final String id;
  final String name;
  final int? days;
  final double? usdPrice;
  final bool released;
  bool get valid => id.isNotEmpty && usdPrice != null &&
      usdPrice!.isFinite && usdPrice! > 0;
}
