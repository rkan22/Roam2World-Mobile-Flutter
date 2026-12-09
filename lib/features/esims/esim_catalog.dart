import '../../core/models/provider_line_number.dart';
import '../../core/currency/display_currency_controller.dart';

class EsimCatalog {
  const EsimCatalog({
    required this.esims,
    required this.count,
    this.hasMore = false,
    this.stockTotal,
    this.totalCount,
  });

  final List<MobileEsim> esims;
  final int count;
  final bool hasMore;
  final int? stockTotal;
  final int? totalCount;

  factory EsimCatalog.fromResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final nested = root['data'];
    final data = nested is Map ? Map<String, dynamic>.from(nested) : root;
    final raw = nested is List
        ? nested
        : data['esims'] ??
              data['lines'] ??
              data['results'] ??
              data['items'] ??
              const [];
    final esims = raw is List
        ? raw
              .whereType<Map>()
              .map(
                (item) => MobileEsim.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList()
        : <MobileEsim>[];
    return EsimCatalog(
      esims: esims,
      hasMore: data['has_more'] == true || data['sales_has_more'] == true,
      totalCount: int.tryParse('${data['total_count'] ?? ''}'),
      stockTotal: data['stock'] is Map
          ? int.tryParse('${data['stock']['total']}')
          : null,
      count:
          int.tryParse((data['count'] ?? esims.length).toString()) ??
          esims.length,
    );
  }
}

class MobileRenewalOption {
  const MobileRenewalOption({
    required this.provider,
    required this.displayProvider,
    required this.operation,
    required this.productCode,
    required this.dataGb,
    required this.validityDays,
    required this.price,
    required this.currency,
    required this.adminMarkupPercent,
    required this.resellerMarkupPercent,
    required this.dealerMarkupPercent,
  });

  final String provider;
  final String displayProvider;
  final String operation;
  final String productCode;
  final int dataGb;
  final int validityDays;
  final double price;
  final String currency;
  final double adminMarkupPercent;
  final double resellerMarkupPercent;
  final double dealerMarkupPercent;

  factory MobileRenewalOption.fromJson(Map<String, dynamic> json) {
    final pricing = json['pricing'] is Map
        ? Map<String, dynamic>.from(json['pricing'] as Map)
        : const <String, dynamic>{};
    double number(dynamic value) => double.tryParse('$value') ?? 0;

    return MobileRenewalOption(
      provider: '${json['provider'] ?? ''}',
      displayProvider:
          '${json['display_provider'] ?? json['provider'] ?? 'Roam2World'}',
      operation: '${json['operation'] ?? 'renew'}',
      productCode:
          '${json['product_code'] ?? json['plan_code'] ?? json['package_id'] ?? ''}',
      dataGb: number(json['data_gb']).round(),
      validityDays: number(json['validity_days']).round(),
      price: number(json['price']),
      currency: '${json['currency'] ?? 'USD'}',
      adminMarkupPercent: number(pricing['admin_markup_percent']),
      resellerMarkupPercent: number(pricing['reseller_markup_percent']),
      dealerMarkupPercent: number(pricing['dealer_markup_percent']),
    );
  }

  String get formattedPrice => DisplayCurrencyController.formatUsd(price);
}

class MobileEsim {
  const MobileEsim({
    required this.id,
    required this.iccid,
    required this.provider,
    required this.packageName,
    required this.customerName,
    required this.status,
    required this.installStatus,
    required this.activationCode,
    required this.qrCode,
    required this.expiresAt,
    this.actualProvider = '',
    this.packageId = '',
    this.providerOrderId = '',
    this.remainingMb,
    this.usedMb,
    this.lineType = '',
    this.recordId = '',
    this.reference = '',
    this.source = '',
    this.dataGb,
    this.validityDays,
    this.mobileNumber = '',
    this.capabilities = const {},
  });

  final int id;
  final String iccid;
  final String provider;
  final String packageName;
  final String customerName;
  final String status;
  final String installStatus;
  final String activationCode;
  final String qrCode;
  final DateTime? expiresAt;
  final String actualProvider;
  final String packageId;
  final String providerOrderId;
  final double? remainingMb;
  final double? usedMb;
  final String lineType;
  final String recordId;
  final String reference;
  final String source;
  final double? dataGb;
  final int? validityDays;
  final String mobileNumber;
  final Map<String, dynamic> capabilities;
  bool get isSupplemental => id <= 0 && recordId.isNotEmpty;
  String get inventoryKey => isSupplemental ? recordId : 'esim:$id';
  bool get isPhysical =>
      const ['sim', 'physical_sim', 'physical'].contains(lineType);
  bool get isExplicitEsim => lineType == 'esim';

  // Backend stores these counters in MB. Zero-only counters may be uninitialized.
  bool get hasUsageSnapshot =>
      remainingMb != null &&
      usedMb != null &&
      remainingMb! >= 0 &&
      usedMb! >= 0 &&
      remainingMb! + usedMb! > 0;

  factory MobileEsim.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic value) =>
        value == null ? null : DateTime.tryParse(value.toString());

    double? counter(dynamic value) {
      final parsed = double.tryParse('$value');
      return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
    }

    String firstText(List<dynamic> values, [String fallback = '']) {
      for (final value in values) {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty) return text;
      }
      return fallback;
    }

    final customerParts =
        [json['customer_first_name'], json['customer_last_name']]
            .map((v) => v?.toString().trim() ?? '')
            .where((v) => v.isNotEmpty)
            .join(' ');
    final bundle = json['bundle_details'] is Map
        ? json['bundle_details'] as Map
        : const {};
    final type = firstText([
      json['line_type'],
      json['product_type'],
      json['sim_type'],
      bundle['product_type'],
    ]).toLowerCase();
    return MobileEsim(
      remainingMb: counter(json['data_remaining']),
      usedMb: counter(json['data_used']),
      recordId: firstText([json['id']]),
      reference: firstText([json['reference']]),
      source: firstText([json['source']]),
      dataGb: counter(json['data_gb']),
      validityDays: int.tryParse('${json['validity_days']}'),
      mobileNumber: providerLineNumber([json['mobile_number'], json['phone_number'], json['msisdn']]) ?? '',
      capabilities: json['capabilities'] is Map
          ? Map<String, dynamic>.from(json['capabilities'] as Map)
          : const {},
      id: int.tryParse((json['id'] ?? 0).toString()) ?? 0,
      iccid: json['iccid']?.toString() ?? '',
      provider:
          json['display_provider']?.toString() ??
          json['provider']?.toString() ??
          'Roam2World',
      packageName: firstText([
        json['package_name'],
        json['bundle_name'],
        json['plan_name'],
        bundle['package_name'],
        bundle['plan_name'],
      ], 'eSIM package'),
      customerName: firstText([
        json['customer_name'],
        json['delivery_recipient_name'],
        customerParts,
      ]),
      lineType: type,
      status: json['status']?.toString() ?? 'ready',
      installStatus:
          json['install_status']?.toString() ??
          json['profile_status']?.toString() ??
          '',
      activationCode: json['activation_code']?.toString() ?? '',
      qrCode: json['qr_code']?.toString() ?? '',
      expiresAt: parseDate(json['expires_at'] ?? json['expiry_date']),
      actualProvider:
          json['actual_provider']?.toString() ??
          json['provider']?.toString() ??
          '',
      packageId:
          json['package_id']?.toString() ??
          json['product_id']?.toString() ??
          json['wmproductId']?.toString() ??
          '',
      providerOrderId:
          json['provider_order_id']?.toString() ??
          json['order_id']?.toString() ??
          '',
    );
  }

  bool get isInstalled => installStatus.toLowerCase().contains('install');
  bool get hasQr =>
      !isPhysical &&
      lineType != 'unknown' &&
      capabilities['qr'] != false &&
      (qrCode.isNotEmpty || activationCode.isNotEmpty);
  String get providerKey => actualProvider.isEmpty ? provider : actualProvider;
}
