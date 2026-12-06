import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';

class ProviderOperationResult {
  const ProviderOperationResult({
    required this.success,
    required this.provider,
    required this.message,
    required this.data,
  });

  final bool success;
  final String provider;
  final String message;
  final Map<String, dynamic> data;

  factory ProviderOperationResult.fromResponse(dynamic response) {
    final root = response is Map
        ? Map<String, dynamic>.from(response)
        : <String, dynamic>{};
    final nested = root['data'];
    return ProviderOperationResult(
      success: root['success'] != false,
      provider: (root['provider'] ?? root['actual_provider'] ?? '').toString(),
      message: (root['message'] ?? root['error'] ?? '').toString(),
      data: nested is Map ? Map<String, dynamic>.from(nested) : root,
    );
  }
}

class TgtBulkItem {
  const TgtBulkItem({
    required this.packageId,
    required this.iccid,
    this.customerEmail,
    this.customerName,
    this.customerPhone,
  });

  final String packageId;
  final String iccid;
  final String? customerEmail;
  final String? customerName;
  final String? customerPhone;

  Map<String, dynamic> toJson() => {
    'package_id': packageId,
    'iccid': iccid,
    if (customerEmail?.trim().isNotEmpty == true)
      'customer_email': customerEmail!.trim(),
    if (customerName?.trim().isNotEmpty == true)
      'customer_name': customerName!.trim(),
    if (customerPhone?.trim().isNotEmpty == true)
      'customer_phone': customerPhone!.trim(),
  };
}

class ProviderLifecycleRepository {
  ProviderLifecycleRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  Future<Map<String, dynamic>> checkCxtravelOwnedUsage(int recordId) async {
    if (recordId <= 0) throw const FormatException('Owned line required');
    return _apiClient.get<Map<String, dynamic>>(
      '/api/v1/cxtravel/tracking/owned/',
      queryParameters: {'record_id': recordId},
      parser: (response) {
        if (response is! Map || response['provider'] != 'cxtravel' ||
            response['source'] != 'supplier' || response['read_only'] != true ||
            response['record_id'] != recordId || response['supplier'] is! Map) {
          throw const FormatException('Supplier identity not verified');
        }
        final supplier = Map<String, dynamic>.from(response['supplier'] as Map);
        if (supplier['operator'] != response['operator'] ||
            !const ['orange', 'vodafone', 'llamaya'].contains(supplier['operator']) ||
            supplier['read_only'] != true) {
          throw const FormatException('Supplier response not verified');
        }
        return supplier;
      },
    );
  }

  Future<Map<String, dynamic>> checkVerifiedUsage({
    required String provider, required String iccid,
    String reference = '', bool refresh = false,
  }) async {
    Map<String, dynamic> parse(dynamic value) {
      if (value is! Map || value['success'] == false) {
        throw const FormatException('Usage unavailable');
      }
      return Map<String, dynamic>.from(value);
    }
    if (provider == 'activationsim') {
      if (reference.trim().isEmpty) throw const FormatException('Line reference unavailable');
      return _apiClient.get<Map<String, dynamic>>(
        '/api/v1/activationsim/sales/lines/${Uri.encodeComponent(reference)}/usage/',
        parser: parse);
    }
    if (provider == 'tiekom') {
      if (!RegExp(r'^[0-9]{19}$').hasMatch(iccid)) throw const FormatException('Invalid ICCID');
      final cached = await _apiClient.post<Map<String, dynamic>>(
        '/api/v1/tiekom/tracking/owned/cached-usage/', data: {'iccid': iccid}, parser: parse);
      if (!refresh) return cached;
      try {
        final live = await _apiClient.post<Map<String, dynamic>>(
          '/api/v1/tiekom/tracking/owned/usage/', data: {'iccid': iccid}, parser: parse);
        if (live['usage_verified'] == true) return live;
      } catch (_) {
        return {...cached, 'usage_stale': true};
      }
      return {...cached, 'usage_stale': true};
    }
    if (iccid.trim().isEmpty) throw const FormatException('Line identifier unavailable');
    if (provider == 'tsim') {
      return _apiClient.post<Map<String, dynamic>>('/api/v1/tsim/usage/',
        data: {'iccid': iccid, 'topup_id': '', 'device_id': '', 'extra': <String, dynamic>{}},
        parser: parse);
    }
    if (provider == 'worldmove') {
      return _apiClient.post<Map<String, dynamic>>('/api/v1/worldmove/usage-status/',
        data: {'iccid': iccid}, parser: parse);
    }
    throw const FormatException('Verified usage contract unavailable');
  }

  Future<ProviderOperationResult> checkTgtUsage({
    String? iccid,
    String? orderNo,
    String? channelOrderNo,
  }) => _post(ApiEndpoints.mobileTgtCheckGb, {
    if (iccid?.trim().isNotEmpty == true) 'iccid': iccid!.trim(),
    if (orderNo?.trim().isNotEmpty == true) 'order_no': orderNo!.trim(),
    if (channelOrderNo?.trim().isNotEmpty == true)
      'channel_order_no': channelOrderNo!.trim(),
  });

  Future<ProviderOperationResult> topUpWorldmove({
    required String packageId,
    required String simNumber,
  }) => _post(ApiEndpoints.mobileWorldmoveTopup, {
    'wmproductId': packageId.trim(),
    'simNum': simNumber.trim(),
  });

  Future<ProviderOperationResult> renewTgt({
    required String iccid,
    required String packageId,
    String? data,
    String? validity,
  }) => _post(ApiEndpoints.mobileTgtRenew, {
    'iccid': iccid.trim(),
    'esim_id': iccid.trim(),
    'package_id': packageId.trim(),
    if (data?.trim().isNotEmpty == true) 'data': data!.trim(),
    if (validity?.trim().isNotEmpty == true) 'validity': validity!.trim(),
  });

  Future<ProviderOperationResult> renewVodafone({
    required String esimId,
    required String dataGb,
  }) => _post(ApiEndpoints.mobileVodafoneRenew, {
    'iccid': esimId.trim(),
    'esim_id': esimId.trim(),
    'renewal_data_gb': dataGb.trim(),
  });

  Future<ProviderOperationResult> checkAirhubUsage({
    String? orderId,
    String? iccid,
  }) => _post(ApiEndpoints.mobileAirhubUsageCheck, {
    if (orderId?.trim().isNotEmpty == true) 'order_id': orderId!.trim(),
    if (iccid?.trim().isNotEmpty == true) 'iccid': iccid!.trim(),
  });

  Future<ProviderOperationResult> checkEsimcardUsage(String esimId) =>
      _post(ApiEndpoints.mobileEsimcardUsageCheck, {'esim_id': esimId.trim()});

  Future<ProviderOperationResult> topUpEsimcard({
    required String esimId,
    required String packageId,
  }) => _post(ApiEndpoints.mobileEsimcardTopupCheckout, {
    'esim_id': esimId.trim(),
    'package_id': packageId.trim(),
  });

  Future<ProviderOperationResult> checkSmartUsage({
    required String provider,
    String? esimId,
    String? iccid,
    String? orderId,
  }) => _post(ApiEndpoints.mobileSmartUsageCheck, {
    'provider': provider.trim(),
    if (esimId?.trim().isNotEmpty == true) 'esim_id': esimId!.trim(),
    if (iccid?.trim().isNotEmpty == true) 'iccid': iccid!.trim(),
    if (orderId?.trim().isNotEmpty == true) 'order_id': orderId!.trim(),
  });

  Future<ProviderOperationResult> syncFlexnetEsim(int esimId) =>
      _post(ApiEndpoints.mobileFlexnetEsimSync(esimId), const {});

  Future<ProviderOperationResult> submitTgtBulkTopup(
    List<TgtBulkItem> items, {
    bool validateOnly = false,
    String? batchId,
  }) => _submitTgtBulk(
    ApiEndpoints.mobileTgtBulkTopup,
    items,
    validateOnly: validateOnly,
    batchId: batchId,
  );

  Future<ProviderOperationResult> checkWorldmoveUsage({
    required String iccid,
    String? orderId,
  }) => _post(ApiEndpoints.mobileWorldmoveUsage, {
    'simNum': iccid.trim(),
    'iccid': iccid.trim(),
    if (orderId?.trim().isNotEmpty == true) 'orderId': orderId!.trim(),
  });

  Future<ProviderOperationResult> submitTgtBulkActivation(
    List<TgtBulkItem> items, {
    bool validateOnly = false,
    String? batchId,
  }) => _submitTgtBulk(
    ApiEndpoints.mobileTgtBulkActivate,
    items,
    validateOnly: validateOnly,
    batchId: batchId,
  );

  Future<ProviderOperationResult> _submitTgtBulk(
    String path,
    List<TgtBulkItem> items, {
    required bool validateOnly,
    String? batchId,
  }) => _post(path, {
    'validate_only': validateOnly,
    'items': items.map((item) => item.toJson()).toList(growable: false),
    if (batchId?.trim().isNotEmpty == true) 'batch_id': batchId!.trim(),
  });

  Future<ProviderOperationResult> _post(
    String path,
    Map<String, dynamic> data,
  ) => _apiClient.post<ProviderOperationResult>(
    path,
    data: data,
    parser: ProviderOperationResult.fromResponse,
  );
}
