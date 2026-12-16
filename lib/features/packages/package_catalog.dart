import '../../core/currency/display_currency_controller.dart';

// Exact identities shared with the web checkout; never infer release from a price.
bool isMovistarApiSku(String id) {
  return RegExp(r'^MOVISTAR-UNL-(?:(?:SPAIN|EU-BALKANS|AFRICA|ASIA|MIDDLE-EAST|AMERICA-PLUS)-28D|(?:EUROPE-PLUS|AMERICA-PLUS)-(?:7|14)D|FLAG-(?:(?:AMERICAS-CARIBBEAN|MIDDLE-EAST|NORTH-AFRICA|NORTH-AMERICA)-(?:7|14)D|(?:ASIA|EUROPE-CH)-(?:7|14|28)D|EUROPE-CH-BALKANS-(?:7|28)D))
  const PackageCatalog({required this.packages, required this.hasMore});
  final List<MobilePackage> packages;
  final bool hasMore;

  factory PackageCatalog.fromResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final data = root['data'] is Map
        ? Map<String, dynamic>.from(root['data'])
        : root;
    final raw =
        data['packages'] ?? data['results'] ?? data['items'] ?? const [];
    final pagination = data['pagination'];
    return PackageCatalog(
      packages: _parseList(raw),
      hasMore:
          (pagination is Map && pagination['has_more'] == true) ||
          data['has_more'] == true,
    );
  }

  factory PackageCatalog.fromWorldmoveResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final nested = root['data'];
    final raw =
        root['packages'] ??
        (nested is Map
            ? nested['packages'] ?? nested['results'] ?? nested['items']
            : nested) ??
        root['results'] ??
        root['items'] ??
        const [];
    return PackageCatalog(packages: _parseList(raw), hasMore: false);
  }

  factory PackageCatalog.fromManualResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final raw = root['data'] ?? root['products'] ?? root['results'] ?? const [];
    if (raw is! List) return const PackageCatalog(packages: [], hasMore: false);
    return PackageCatalog(
      packages: raw
          .whereType<Map>()
          .map((rawItem) {
            final item = Map<String, dynamic>.from(rawItem);
            final coverage =
                item['coverage_countries'] ??
                item['coverageCountries'] ??
                const [];
            return MobilePackage.fromJson({
              ...item,
              'id': item['package_id'] ?? item['id'],
              'provider': 'manual',
              'display_provider': item['operator_name'] ?? item['operator'],
              'name': item['product_name'] ?? item['name'],
              'package_type': item['product_type'] ?? item['package_type'],
              'destination':
                  item['destination'] ??
                  (coverage is List && coverage.isNotEmpty
                      ? coverage.join(', ')
                      : 'Global'),
              'price': item['base_price'] ?? item['price'],
            });
          })
          .toList(growable: false),
      hasMore: false,
    );
  }

  // Partner catalog DTOs already contain account-specific prices. Do not
  // feed those prices back into the wholesale pricing engine.
  factory PackageCatalog.fromPartnerResponse(
    dynamic response, {
    required String provider,
    required String displayProvider,
    bool physicalOta = false,
    bool movistar = false,
    bool cxtravel = false,
  }) {
    dynamic value = response;
    for (var i = 0; i < 4 && value is Map; i++) {
      if (value['success'] == false) {
        throw const FormatException('Partner catalog unavailable');
      }
      value = value['products'] ?? value['data'] ?? value['results'] ??
          value['packages'] ?? value['items'];
    }
    if (value is! List) throw const FormatException('Invalid partner catalog');
    final packages = <MobilePackage>[];
    for (final raw in value.whereType<Map>()) {
      final row = Map<String, dynamic>.from(raw);
      if (row['is_hidden'] == true || row['sales_status'] == 'hidden') continue;
      if (physicalOta && row['physical_ota_catalog'] != true) continue;
      final id = ((movistar ? row['package_id'] : row['id']) ?? row['package_id'] ?? row['channel_dataplan_id'] ??
          row['sku'] ?? '').toString().trim();
      if (id.isEmpty || (movistar && !isMovistarApiSku(id))) continue;
      if (physicalOta && !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(id)) continue;
      final brand = (row['display_brand'] ?? row['operatorName'] ??
          row['display_provider'] ?? row['operator'] ?? displayProvider).toString();
      var key = (row['operator_id'] ?? row['operatorId'] ?? '').toString().toLowerCase();
      if (provider == 'activationsim' &&
          const ['lyca', 'lycamobile', 'llamaya'].contains(brand.toLowerCase())) {
        key = 'llamaya';
      }
      if (provider == 'tsim' && key == 'pluscell') key = 'balcell';
      if (provider == 'tsim' && key == 'turkey') key = 'tsim-turkiye';
      if (movistar) key = 'movistar';
      if (cxtravel && row['ctexcel_partner_preview'] == true) key = 'ctexcel';
      final rawPrice = cxtravel
          ? (row['dealer_price_eur'] ?? row['reseller_buy_price_eur'])
          : row['price'];
      final amount = double.tryParse('$rawPrice');
      final visible = amount != null && amount.isFinite && amount > 0 &&
          (cxtravel || row['is_price_visible'] == true);
      if (cxtravel && (!visible || row['kind'] != 'esim' ||
          row['catalog_visible'] != false || row['checkout_enabled'] != false)) {
        continue;
      }
      packages.add(MobilePackage.fromJson({
        ...row,
        'id': id,
        'provider': provider,
        'operator_id': key,
        'display_brand': key == 'llamaya' ? 'Llamaya' :
            key == 'ctexcel' ? 'CTExcel' : movistar ? 'Movistar' : brand,
        'display_provider': key == 'llamaya' ? 'Llamaya' : brand,
        'name': row['name'] ?? row['product_name'] ?? row['channel_dataplan_name'] ?? id,
        'package_type': movistar ? 'esim' : physicalOta ? 'simcard' : row['package_type'] ?? row['type'] ?? 'esim',
        if (movistar && row['coverage_verified'] != true) 'coverage_countries': const [],
        'validity_days': row['validity_days'] ?? row['validityDays'] ?? row['duration_days'],
        'data_gb': row['data_gb'] ?? row['dataGb'],
        'data_unlimited': movistar || row['data_unlimited'] == true,
        'currency': cxtravel || movistar ? 'EUR' : row['currency'] ?? 'USD',
        'price': visible ? amount : 0,
        'final_price': visible ? amount : 0,
        'is_price_visible': visible,
        'isPriceVisible': visible,
        // Dedicated mobile checkout adapters must be verified before release.
        'purchase_enabled': (movistar && provider == 'activationsim' &&
            visible && row['currency'] == 'EUR' && row['product_type'] == 'esim' &&
            row['sales_status'] == 'available' && row['purchase_enabled'] == true &&
            row['is_available'] == true && row['stock'] != false &&
            row['catalog_preview'] != true && row['catalogPreview'] != true) ||
            (provider == 'activationsim' && !movistar && key == 'llamaya' &&
            row['is_available'] == true && row['catalog_status'] == 'active' &&
            row['is_price_visible'] == true && row['currency'] == 'USD' &&
            const ['esim', 'simcard'].contains(row['package_type'])) ||
            provider == 'tsim' &&
            row['purchase_enabled'] == true &&
            row['is_available'] != false && row['stock'] != false &&
            row['catalogPreview'] != true && row['catalog_preview'] != true &&
            RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(id),
      }));
    }
    return PackageCatalog(packages: packages, hasMore: false);
  }

  factory PackageCatalog.fromProviderResponse(
    dynamic response, {
    required String provider,
    required String displayProvider,
  }) {
    dynamic value = response;
    for (var i = 0; i < 3 && value is Map; i++) {
      value =
          value['data'] ??
          value['results'] ??
          value['packages'] ??
          value['plans'] ??
          value['list'] ??
          value['items'] ??
          const [];
    }
    return PackageCatalog(
      packages: value is List
          ? value
                .whereType<Map>()
                .map(
                  (raw) => MobilePackage.fromJson({
                    ...Map<String, dynamic>.from(raw),
                    'provider': provider,
                    'display_provider': displayProvider,
                  }),
                )
                .toList(growable: false)
          : const [],
      hasMore: false,
    );
  }
}

List<MobilePackage> _parseList(dynamic raw) => raw is List
    ? raw
          .whereType<Map>()
          .map(
            (item) => MobilePackage.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false)
    : const [];

class MobilePackage {
  const MobilePackage({
    required this.id,
    required this.name,
    required this.provider,
    required this.displayProvider,
    required this.destination,
    required this.destinationKey,
    required this.dataLabel,
    required this.validityLabel,
    required this.price,
    required this.currency,
    required this.packageType,
    required this.countryCode,
    required this.isFeatured,
    this.isPriceVisible = true,
    this.purchaseEnabled = true,
    this.dailyQuoteUsd,
    this.dailyReleased = false,
    this.publicOperatorKey = '',
    this.badgeLabel,
    this.description = '',
    this.supportedCountries = const [],
    this.renewalLabel = 'Not specified',
    this.voiceSmsLabel = 'Not specified',
  });

  final String id,
      name,
      provider,
      displayProvider,
      destination,
      destinationKey,
      dataLabel,
      validityLabel,
      currency,
      packageType,
      countryCode,
      description,
      renewalLabel,
      voiceSmsLabel;
  final double price;
  final bool isFeatured;
  final bool isPriceVisible;
  final bool purchaseEnabled;
  final double? dailyQuoteUsd;
  final bool dailyReleased;
  final String publicOperatorKey;
  final String? badgeLabel;
  final List<PackageCountry> supportedCountries;

  factory MobilePackage.fromJson(Map<String, dynamic> json) {
    final provider = _text(json, ['provider', 'source_provider']);
    final identity = _identity(json);
    final wmCode = _worldmoveCode(json);
    final countries = _countries(json);
    final first = countries.isNotEmpty
        ? countries.first
        : const PackageCountry(name: '', code: '');
    final data = _first([
      json['data_quantity'],
      json['data_gb'],
      json['data'],
      json['dataAmount'],
      json['dataAllowance'],
      json['data_allowance'],
      json['capacity'],
      _dataFromText(identity),
    ]);
    final validity = _first([
      json['package_validity'],
      json['validity_days'],
      json['validityDays'],
      json['days'],
      json['durationDays'],
      json['validity'],
      _validityFromText(identity),
    ]);
    final price =
        double.tryParse(
          '${_first([json['final_price'], json['finalPrice'], json['price'], json['sale_price'], json['salePrice'], json['reseller_price'], json['resellerPrice'], 0])}',
        ) ??
        0;

    final renewalLabel = _text(json, ['renewal_label', 'renewalLabel']);
    final voiceSmsLabel = _text(json, ['voice_sms_label', 'voiceSmsLabel']);

    final rawDestination = _text(json, [
      'destination_label',
      'coverage_label',
      'productRegion',
      'destination',
      'region',
    ]);

    final explicitDestinationKey = _text(json, [
      'destination_key',
    ]).toLowerCase();

    var destinationKey = explicitDestinationKey.isNotEmpty
        ? explicitDestinationKey
        : _destination(json, identity);

    if (destinationKey == 'eu') destinationKey = 'europe';
    if (destinationKey == 'world') destinationKey = 'global';
    if (destinationKey == 'turkiye') destinationKey = 'turkey';

    final countryCode = first.code.toUpperCase();

    var destination = rawDestination.isNotEmpty
        ? rawDestination
        : (first.name.isNotEmpty ? first.name : 'Global');

    if (destinationKey == 'europe' || countryCode == 'EU') {
      destination = 'Europe';
    } else if (destinationKey == 'turkey' || countryCode == 'TR') {
      destination = 'Turkey';
    } else if (destinationKey == 'global') {
      destination = 'Global';
    }

    return MobilePackage(
      id: provider.toLowerCase() == 'worldmove' && wmCode.isNotEmpty
          ? wmCode
          : _text(json, [
              'id',
              'package_id',
              'planCode',
              'channel_dataplan_id',
              'sku',
              'productCode',
              'product_code',
              'code',
            ]),
      name: _name(json, identity, wmCode, data, validity),
      provider: provider,
      displayProvider: _display(json, identity, wmCode),
      destination: destination,
      destinationKey: destinationKey,
      dataLabel: json['data_unlimited'] == true || json['unlimited'] == true
          ? 'Unlimited'
          : data == null
          ? 'Data'
          : '${_clean(data)} ${_text(json, ['data_unit']).isNotEmpty ? _text(json, ['data_unit']) : 'GB'}',
      validityLabel: validity == null
          ? 'Flexible'
          : '${_clean(validity)} ${_text(json, ['package_validity_unit']).isNotEmpty ? _text(json, ['package_validity_unit']) : 'Days'}',
      price: price,
      currency: _text(json, ['currency']).isNotEmpty
          ? _text(json, ['currency'])
          : 'USD',
      packageType: _type(json, identity, provider),
      countryCode: countryCode,
      isFeatured: json['is_featured'] == true || json['isFeatured'] == true,
      purchaseEnabled: json['purchase_enabled'] != false &&
          json['checkout_enabled'] != false && json['is_available'] != false &&
          json['stock'] != false && json['catalogPreview'] != true &&
          !const ['hidden', 'out_of_stock', 'coming_soon'].contains(json['sales_status']),
      dailyQuoteUsd: json['preview_pricing'] is Map &&
          json['preview_pricing']['currency'] == 'USD'
          ? double.tryParse('${json['preview_pricing']['charge_amount']}') : null,
      dailyReleased: json['purchase_enabled'] == true &&
          json['checkout_enabled'] == true && json['stock'] == true &&
          json['is_available'] == true && json['catalogPreview'] != true &&
          json['catalog_preview'] != true,
      publicOperatorKey: _text(json, ['operator_id', 'operatorId']),
      isPriceVisible:
          json['is_price_visible'] == true ||
          json['isPriceVisible'] == true ||
          (!json.containsKey('is_price_visible') &&
              !json.containsKey('isPriceVisible') &&
              price > 0),
      badgeLabel: _badgeLabel(json),
      description: _description(json),
      supportedCountries: countries,
      renewalLabel: renewalLabel.isEmpty ? 'Not specified' : renewalLabel,
      voiceSmsLabel: voiceSmsLabel.isEmpty ? 'Not specified' : voiceSmsLabel,
    );
  }

  static String? _badgeLabel(Map<String, dynamic> json) {
    if (json['is_best_seller'] == true || json['bestSeller'] == true) {
      return 'Best Seller';
    }
    if (json['is_best_value'] == true || json['bestValue'] == true) {
      return 'Best Value';
    }
    if (json['is_new'] == true || json['isNew'] == true) {
      return 'New';
    }
    if (json['is_featured'] == true || json['isFeatured'] == true) {
      return 'Featured';
    }
    return null;
  }

  bool get isPriceAvailable => isPriceVisible && price > 0;
  String get formattedPrice => isPriceAvailable
      ? DisplayCurrencyController.formatUsd(price)
      : 'Contact Admin';

  num? get dataGb => num.tryParse(
    RegExp(r'\d+(?:\.\d+)?').firstMatch(dataLabel)?.group(0) ?? '',
  );
  int? get validityDays =>
      int.tryParse(RegExp(r'\d+').firstMatch(validityLabel)?.group(0) ?? '');

  MobilePackage withPrice(double value) => MobilePackage(
    id: id,
    name: name,
    provider: provider,
    displayProvider: displayProvider,
    destination: destination,
    destinationKey: destinationKey,
    dataLabel: dataLabel,
    validityLabel: validityLabel,
    price: value,
    currency: currency,
    packageType: packageType,
    countryCode: countryCode,
    isFeatured: isFeatured,
    isPriceVisible: value > 0,
    purchaseEnabled: purchaseEnabled,
    dailyQuoteUsd: dailyQuoteUsd,
    dailyReleased: dailyReleased,
    publicOperatorKey: publicOperatorKey,
    badgeLabel: badgeLabel,
    description: description,
    supportedCountries: supportedCountries,
    renewalLabel: renewalLabel,
    voiceSmsLabel: voiceSmsLabel,
  );

  int? get worldmoveDailyDays {
    if (provider.toLowerCase() != 'worldmove' || packageType != 'simcard') return null;
    final match = RegExp(r'^(?:WM-EU-B-10GB-(7|10|15|20|30)|WM-TR-10MAX-(5|10|15|20|30))D$',
        caseSensitive: false).firstMatch(id);
    return int.tryParse(match?.group(1) ?? match?.group(2) ?? '');
  }

  bool get canPurchase => isPriceAvailable && purchaseEnabled &&
      (worldmoveDailyDays == null ||
        (dailyReleased && dailyQuoteUsd != null && dailyQuoteUsd!.isFinite &&
         dailyQuoteUsd! > 0 && currency == 'USD' &&
         (price - dailyQuoteUsd!).abs() < .005));

  String get operatorKey {
    if (publicOperatorKey.isNotEmpty) {
      final key = publicOperatorKey.toLowerCase();
      if (const ['lyca', 'lycamobile'].contains(key)) return 'llamaya';
      return key;
    }
    final p = provider.toLowerCase(),
        label = displayProvider.toLowerCase(),
        code = id.toUpperCase();
    if (p == 'worldmove') {
      if (code.startsWith('WM-EU-B-')) return 'kpn';
      if (code.startsWith('WM-TR-')) return 'turkey';
      if (code.startsWith('WM-E-J1-WLD-')) return 'orange-world';
      if (code.startsWith('WM-E-J1-VDFES-')) return 'vodafone';
      if (code.startsWith('WM-E-J1-O-')) return 'worldmove';
      return 'worldmove';
    }

    if (p == 'tgt') return 'orange-balkans';
    if (p == 'flexnet') return 'flexnet';
    if (p.contains('airhub')) return 'vodafone';
    if (p == 'manual') return 'manual';

    if (label.contains('movistar')) return 'movistar';
    if (label.contains('kpn')) return 'kpn';
    if (label.contains('orange') && label.contains('europe')) {
      return 'worldmove';
    }
    if (label.contains('orange') && label.contains('world')) {
      return 'orange-world';
    }
    if (label.contains('orange') && label.contains('balkan')) {
      return 'orange-balkans';
    }
    if (label.contains('vodafone')) return 'vodafone';
    if (label.contains('big data')) return 'flexnet';
    if (label.contains('balkan')) return 'orange-balkans';
    return p;
  }

  static String _name(
    Map<String, dynamic> j,
    String identity,
    String wmCode,
    dynamic data,
    dynamic validity,
  ) {
    final p = _text(j, ['provider']).toLowerCase();
    final rawName = _text(j, [
      'name',
      'package_name',
      'productName',
      'product_name',
      'planName',
      'title',
    ]);
    final fallbackName = _simplifyRawName(
      rawName.isEmpty ? 'Package' : rawName,
    );
    final dataText = _displayData(data);
    final validityText = _displayValidity(validity);
    final suffix = [
      dataText,
      validityText,
    ].where((value) => value.isNotEmpty).join(' ');

    if (p == 'worldmove') {
      final code = wmCode.isNotEmpty ? wmCode : identity.toUpperCase();
      final operator = code.startsWith('WM-EU-B-')
          ? 'KPN Europe'
          : code.startsWith('WM-TR-')
          ? 'Turkey'
          : code.startsWith('WM-E-J1-WLD-')
          ? 'Orange World'
          : code.startsWith('WM-E-J1-VDFES-')
          ? 'Vodafone'
          : code.startsWith('WM-E-J1-O-')
          ? 'Orange Europe'
          : 'Worldmove';
      return suffix.isEmpty ? fallbackName : '$operator $suffix';
    }
    if (p == 'tgt') {
      return suffix.isEmpty ? 'Orange Balkans' : 'Orange Balkans $suffix';
    }
    if (p == 'flexnet') {
      return suffix.isEmpty ? 'Orange Big Data' : 'Orange Big Data $suffix';
    }
    if (p.contains('airhub')) {
      return suffix.isEmpty ? fallbackName : 'Vodafone $suffix';
    }
    return fallbackName.isEmpty ? 'Package' : fallbackName;
  }

  static String _display(
    Map<String, dynamic> j,
    String identity,
    String wmCode,
  ) {
    if (_text(j, ['provider']).toLowerCase() == 'worldmove') {
      final c = wmCode.isNotEmpty ? wmCode : identity.toUpperCase();
      if (c.startsWith('WM-EU-B-')) return 'KPN Europe';
      if (c.startsWith('WM-TR-')) return 'T.T Turkey';
      if (c.startsWith('WM-E-J1-WLD-')) return 'Orange World';
      if (c.startsWith('WM-E-J1-VDFES-')) return 'Vodafone';
      if (c.startsWith('WM-E-J1-O-')) return 'Orange Europe';
      return 'Worldmove';
    }
    final value = _text(j, [
      'display_brand',
      'display_provider',
      'provider_label',
      'operator_name',
      'provider',
    ]);
    return value.isEmpty ? 'Roam2World' : value;
  }

  static String _destination(Map<String, dynamic> j, String text) {
    final n = '${j['productRegion'] ?? ''} ${j['destination'] ?? ''} $text'
        .toLowerCase();
    if (n.contains('wm-tr-') || n.contains('turkey') || n.contains('turkiye')) {
      return 'turkey';
    }
    if (n.contains('wm-e-j1-wld-') ||
        n.contains('global') ||
        n.contains('world')) {
      return 'global';
    }
    if (n.contains('wm-eu-b-') ||
        n.contains('wm-e-j1-') ||
        n.contains('europe')) {
      return 'europe';
    }
    return '';
  }

  static String _type(
    Map<String, dynamic> j,
    String identity,
    String provider,
  ) {
    final value = _text(j, [
      'package_type',
      'packageType',
      'product_type',
    ]).toLowerCase();
    final code = identity.toUpperCase();
    if (j['is_esim'] == false ||
        value == 'sim' ||
        value == 'simcard' ||
        value == 'physical_sim' ||
        (provider.toLowerCase() == 'worldmove' &&
            code.startsWith('WM-EU-B-')) ||
        (provider.toLowerCase() == 'tgt' && code.contains('E-185-SC-'))) {
      return 'simcard';
    }
    return 'esim';
  }

  static List<PackageCountry> _countries(Map<String, dynamic> j) {
    final values = <dynamic>[
      j['supported_countries'],
      j['supportedCountries'],
      j['coverage_countries'],
      j['coverageCountries'],
      j['country_list'],
      j['countryList'],
      j['country_codes'],
      j['countryCodes'],
      j['countries'],
      j['coverage'],
      j['country'],
    ];

    final result = <PackageCountry>[];
    final seen = <String>{};
    for (final value in values) {
      for (final item in _flattenCoverage(value)) {
        final country = _countryFromCoverage(item);
        if (country == null) continue;
        final key = country.code.isNotEmpty
            ? country.code
            : country.name.toLowerCase();
        if (seen.add(key)) result.add(country);
      }
    }

    final identity = _identity(j).toUpperCase();
    if (identity.startsWith('WM-TR-') && seen.add('TR')) {
      result.add(const PackageCountry(name: 'Turkey', code: 'TR'));
    }

    if (identity.startsWith('WM-E-J1-VDFES-')) {
      for (final country in const [
        PackageCountry(name: 'Europe', code: 'EU'),
        PackageCountry(name: 'United States', code: 'US'),
        PackageCountry(name: 'United Kingdom', code: 'GB'),
        PackageCountry(name: 'Turkey', code: 'TR'),
      ]) {
        if (seen.add(country.code)) result.add(country);
      }
    }

    return result;
  }

  static String _description(Map<String, dynamic> j) {
    for (final key in const [
      'description',
      'package_description',
      'plan_description',
      'product_description',
      'short_description',
    ]) {
      final text = j[key]?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }
}

class PackageCountry {
  const PackageCountry({required this.name, required this.code});
  final String name, code;
}

String _displayData(dynamic value) {
  if (value == null) return '';
  final text = '$value'.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || RegExp(r'^n\/?a$', caseSensitive: false).hasMatch(text)) {
    return '';
  }
  final numeric = num.tryParse(text);
  return numeric == null ? text : '${_clean(numeric)}GB';
}

String _displayValidity(dynamic value) {
  if (value == null) return '';
  var text = '$value'.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || RegExp(r'^n\/?a$', caseSensitive: false).hasMatch(text)) {
    return '';
  }
  final numeric = num.tryParse(text);
  if (numeric != null) return '${_clean(numeric)} Days';
  text = text.replaceAll(RegExp(r'\bD\b', caseSensitive: false), 'Days');
  return text;
}

String _simplifyRawName(String value) {
  var text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceFirst(
    RegExp(r'^\s*[\[【]?(?:eSIM|Sim|SIM)[\]】]?\s*', caseSensitive: false),
    '',
  );
  text = text.replaceAll(
    RegExp(r'\([^)]*countries?[^)]*\)', caseSensitive: false),
    '',
  );
  text = text.replaceAll(RegExp(r'\(e0?1\)', caseSensitive: false), '');
  text = text.replaceAll(
    RegExp(r'\busage\s+package\b', caseSensitive: false),
    '',
  );
  text = text.replaceAll(RegExp(r'\s*\/\s*'), ' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text;
}

Iterable<dynamic> _flattenCoverage(dynamic value) sync* {
  if (value == null) return;
  if (value is List) {
    for (final item in value) {
      yield* _flattenCoverage(item);
    }
    return;
  }
  if (value is Map) {
    yield value;
    return;
  }
  final text = '$value'.trim();
  if (text.isEmpty) return;
  for (final token in text.split(RegExp(r'[,;/|]'))) {
    final trimmed = token.trim();
    if (trimmed.isNotEmpty) yield trimmed;
  }
}

PackageCountry? _countryFromCoverage(dynamic item) {
  if (item is Map) {
    final m = Map<String, dynamic>.from(item);
    final rawCode =
        '${m['code'] ?? m['country_code'] ?? m['iso2'] ?? m['countryCode'] ?? ''}'
            .trim()
            .toUpperCase();
    final rawName =
        '${m['name'] ?? m['country_name'] ?? m['country'] ?? m['countryName'] ?? rawCode}'
            .trim();
    final code = rawCode.isNotEmpty ? rawCode : _countryCode(rawName);
    if (code.isEmpty && rawName.isEmpty) return null;
    return PackageCountry(
      name: rawName.isEmpty || rawName.length == 2
          ? _countryName(code)
          : rawName,
      code: code,
    );
  }

  final text = '$item'.trim();
  if (text.isEmpty) return null;
  final code = text.length == 2 ? text.toUpperCase() : _countryCode(text);
  if (code.isEmpty) return null;
  return PackageCountry(name: _countryName(code), code: code);
}

String _countryCode(String name) {
  final normalized = name.trim().toLowerCase();
  return const {
        'austria': 'AT',
        'belgium': 'BE',
        'bulgaria': 'BG',
        'switzerland': 'CH',
        'cyprus': 'CY',
        'czechia': 'CZ',
        'czech republic': 'CZ',
        'germany': 'DE',
        'denmark': 'DK',
        'estonia': 'EE',
        'spain': 'ES',
        'finland': 'FI',
        'france': 'FR',
        'united kingdom': 'GB',
        'uk': 'GB',
        'greece': 'GR',
        'croatia': 'HR',
        'hungary': 'HU',
        'ireland': 'IE',
        'iceland': 'IS',
        'italy': 'IT',
        'lithuania': 'LT',
        'luxembourg': 'LU',
        'latvia': 'LV',
        'malta': 'MT',
        'netherlands': 'NL',
        'norway': 'NO',
        'poland': 'PL',
        'portugal': 'PT',
        'romania': 'RO',
        'serbia': 'RS',
        'sweden': 'SE',
        'slovenia': 'SI',
        'slovakia': 'SK',
        'turkey': 'TR',
        'turkiye': 'TR',
        'türkiye': 'TR',
        'ukraine': 'UA',
        'united states': 'US',
        'usa': 'US',
        'canada': 'CA',
        'mexico': 'MX',
        'brazil': 'BR',
        'australia': 'AU',
        'new zealand': 'NZ',
        'japan': 'JP',
        'united arab emirates': 'AE',
        'saudi arabia': 'SA',
        'europe': 'EU',
      }[normalized] ??
      '';
}

String _worldmoveCode(Map<String, dynamic> j) => _text(j, [
  'wmproductId',
  'wmproduct_id',
  'wmProductId',
  'productCode',
  'product_code',
  'code',
  'sku',
  'id',
]).toUpperCase();

String _identity(Map<String, dynamic> j) => [
  j['id'],
  j['wmproductId'],
  j['wmproduct_id'],
  j['wmProductId'],
  j['package_id'],
  j['planCode'],
  j['productCode'],
  j['product_code'],
  j['code'],
  j['sku'],
  j['name'],
  j['package_name'],
  j['productName'],
  j['product_name'],
  j['planName'],
  j['productRegion'],
  j['operator_name'],
  j['operator'],
].where((v) => v != null && '$v'.trim().isNotEmpty).join(' ');

String _text(Map<String, dynamic> j, List<String> keys) {
  for (final key in keys) {
    final v = j[key];
    if (v != null && v.toString().trim().isNotEmpty) return v.toString().trim();
  }
  return '';
}

dynamic _first(List<dynamic> values) {
  for (final v in values) {
    if (v != null && v.toString().trim().isNotEmpty) return v;
  }
  return null;
}

String _clean(dynamic v) {
  final n = num.tryParse('$v');
  if (n == null) return '$v';
  return n == n.roundToDouble() ? '${n.toInt()}' : '$n';
}

num? _dataFromText(String text) {
  final match = RegExp(
    r'(\d+(?:\.\d+)?)\s*GB',
    caseSensitive: false,
  ).firstMatch(text);
  if (match != null) return num.tryParse(match.group(1)!);
  const fallbacks = {
    'WM-E-J1-VDFES-M': 25,
    'WM-E-J1-VDFES-XL': 45,
    'WM-E-J1-VDFES-XXL': 60,
    'WM-E-J1-WLD-O-14D': 20,
    'WM-E-J1-WLD-O-MINI-30D': 3,
  };
  for (final e in fallbacks.entries) {
    if (text.toUpperCase().contains(e.key)) return e.value;
  }
  return null;
}

int? _validityFromText(String text) {
  final match = RegExp(
    r'(\d+)\s*(?:D|DAY|DAYS)(?:\b|/)',
    caseSensitive: false,
  ).firstMatch(text);
  if (match != null) return int.tryParse(match.group(1)!);
  if (text.toUpperCase().contains('WM-E-J1-VDFES-')) return 30;
  return null;
}

String _countryName(String code) =>
    const {
      'AT': 'Austria',
      'BE': 'Belgium',
      'BG': 'Bulgaria',
      'CH': 'Switzerland',
      'CY': 'Cyprus',
      'CZ': 'Czechia',
      'DE': 'Germany',
      'DK': 'Denmark',
      'EE': 'Estonia',
      'ES': 'Spain',
      'FI': 'Finland',
      'FR': 'France',
      'GB': 'United Kingdom',
      'GR': 'Greece',
      'HR': 'Croatia',
      'HU': 'Hungary',
      'IE': 'Ireland',
      'IS': 'Iceland',
      'IT': 'Italy',
      'LT': 'Lithuania',
      'LU': 'Luxembourg',
      'LV': 'Latvia',
      'MT': 'Malta',
      'NL': 'Netherlands',
      'NO': 'Norway',
      'PL': 'Poland',
      'PT': 'Portugal',
      'RO': 'Romania',
      'RS': 'Serbia',
      'SE': 'Sweden',
      'SI': 'Slovenia',
      'SK': 'Slovakia',
      'TR': 'Turkey',
      'UA': 'Ukraine',
      'US': 'United States',
      'CA': 'Canada',
      'MX': 'Mexico',
      'BR': 'Brazil',
      'AU': 'Australia',
      'NZ': 'New Zealand',
      'JP': 'Japan',
      'AE': 'United Arab Emirates',
      'SA': 'Saudi Arabia',
      'EU': 'Europe',
    }[code] ??
    code;
).hasMatch(id);
}

class PackageCatalog {
  const PackageCatalog({required this.packages, required this.hasMore});
  final List<MobilePackage> packages;
  final bool hasMore;

  factory PackageCatalog.fromResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final data = root['data'] is Map
        ? Map<String, dynamic>.from(root['data'])
        : root;
    final raw =
        data['packages'] ?? data['results'] ?? data['items'] ?? const [];
    final pagination = data['pagination'];
    return PackageCatalog(
      packages: _parseList(raw),
      hasMore:
          (pagination is Map && pagination['has_more'] == true) ||
          data['has_more'] == true,
    );
  }

  factory PackageCatalog.fromWorldmoveResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final nested = root['data'];
    final raw =
        root['packages'] ??
        (nested is Map
            ? nested['packages'] ?? nested['results'] ?? nested['items']
            : nested) ??
        root['results'] ??
        root['items'] ??
        const [];
    return PackageCatalog(packages: _parseList(raw), hasMore: false);
  }

  factory PackageCatalog.fromManualResponse(dynamic response) {
    final root = Map<String, dynamic>.from(response as Map);
    final raw = root['data'] ?? root['products'] ?? root['results'] ?? const [];
    if (raw is! List) return const PackageCatalog(packages: [], hasMore: false);
    return PackageCatalog(
      packages: raw
          .whereType<Map>()
          .map((rawItem) {
            final item = Map<String, dynamic>.from(rawItem);
            final coverage =
                item['coverage_countries'] ??
                item['coverageCountries'] ??
                const [];
            return MobilePackage.fromJson({
              ...item,
              'id': item['package_id'] ?? item['id'],
              'provider': 'manual',
              'display_provider': item['operator_name'] ?? item['operator'],
              'name': item['product_name'] ?? item['name'],
              'package_type': item['product_type'] ?? item['package_type'],
              'destination':
                  item['destination'] ??
                  (coverage is List && coverage.isNotEmpty
                      ? coverage.join(', ')
                      : 'Global'),
              'price': item['base_price'] ?? item['price'],
            });
          })
          .toList(growable: false),
      hasMore: false,
    );
  }

  // Partner catalog DTOs already contain account-specific prices. Do not
  // feed those prices back into the wholesale pricing engine.
  factory PackageCatalog.fromPartnerResponse(
    dynamic response, {
    required String provider,
    required String displayProvider,
    bool physicalOta = false,
    bool movistar = false,
    bool cxtravel = false,
  }) {
    dynamic value = response;
    for (var i = 0; i < 4 && value is Map; i++) {
      if (value['success'] == false) {
        throw const FormatException('Partner catalog unavailable');
      }
      value = value['products'] ?? value['data'] ?? value['results'] ??
          value['packages'] ?? value['items'];
    }
    if (value is! List) throw const FormatException('Invalid partner catalog');
    final packages = <MobilePackage>[];
    for (final raw in value.whereType<Map>()) {
      final row = Map<String, dynamic>.from(raw);
      if (row['is_hidden'] == true || row['sales_status'] == 'hidden') continue;
      if (physicalOta && row['physical_ota_catalog'] != true) continue;
      final id = (row['id'] ?? row['package_id'] ?? row['channel_dataplan_id'] ??
          row['sku'] ?? '').toString().trim();
      if (id.isEmpty || (movistar && !id.startsWith('MOVISTAR-UNL-'))) continue;
      if (physicalOta && !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(id)) continue;
      final brand = (row['display_brand'] ?? row['operatorName'] ??
          row['display_provider'] ?? row['operator'] ?? displayProvider).toString();
      var key = (row['operator_id'] ?? row['operatorId'] ?? '').toString().toLowerCase();
      if (provider == 'activationsim' &&
          const ['lyca', 'lycamobile', 'llamaya'].contains(brand.toLowerCase())) {
        key = 'llamaya';
      }
      if (provider == 'tsim' && key == 'pluscell') key = 'balcell';
      if (provider == 'tsim' && key == 'turkey') key = 'tsim-turkiye';
      if (movistar) key = 'movistar';
      if (cxtravel && row['ctexcel_partner_preview'] == true) key = 'ctexcel';
      final rawPrice = cxtravel
          ? (row['dealer_price_eur'] ?? row['reseller_buy_price_eur'])
          : row['price'];
      final amount = double.tryParse('$rawPrice');
      final visible = amount != null && amount.isFinite && amount > 0 &&
          (cxtravel || row['is_price_visible'] == true);
      if (cxtravel && (!visible || row['kind'] != 'esim' ||
          row['catalog_visible'] != false || row['checkout_enabled'] != false)) {
        continue;
      }
      packages.add(MobilePackage.fromJson({
        ...row,
        'id': id,
        'provider': provider,
        'operator_id': key,
        'display_brand': key == 'llamaya' ? 'Llamaya' :
            key == 'ctexcel' ? 'CTExcel' : movistar ? 'Movistar' : brand,
        'display_provider': key == 'llamaya' ? 'Llamaya' : brand,
        'name': row['name'] ?? row['product_name'] ?? row['channel_dataplan_name'] ?? id,
        'package_type': physicalOta ? 'simcard' : row['package_type'] ?? row['type'] ?? 'esim',
        'validity_days': row['validity_days'] ?? row['validityDays'] ?? row['duration_days'],
        'data_gb': row['data_gb'] ?? row['dataGb'],
        'data_unlimited': movistar || row['data_unlimited'] == true,
        'currency': cxtravel || movistar ? 'EUR' : row['currency'] ?? 'USD',
        'price': visible ? amount : 0,
        'final_price': visible ? amount : 0,
        'is_price_visible': visible,
        'isPriceVisible': visible,
        // Dedicated mobile checkout adapters must be verified before release.
        'purchase_enabled': (provider == 'activationsim' && !movistar && key == 'llamaya' &&
            row['is_available'] == true && row['catalog_status'] == 'active' &&
            row['is_price_visible'] == true && row['currency'] == 'USD' &&
            const ['esim', 'simcard'].contains(row['package_type'])) ||
            provider == 'tsim' &&
            row['purchase_enabled'] == true &&
            row['is_available'] != false && row['stock'] != false &&
            row['catalogPreview'] != true && row['catalog_preview'] != true &&
            RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(id),
      }));
    }
    return PackageCatalog(packages: packages, hasMore: false);
  }

  factory PackageCatalog.fromProviderResponse(
    dynamic response, {
    required String provider,
    required String displayProvider,
  }) {
    dynamic value = response;
    for (var i = 0; i < 3 && value is Map; i++) {
      value =
          value['data'] ??
          value['results'] ??
          value['packages'] ??
          value['plans'] ??
          value['list'] ??
          value['items'] ??
          const [];
    }
    return PackageCatalog(
      packages: value is List
          ? value
                .whereType<Map>()
                .map(
                  (raw) => MobilePackage.fromJson({
                    ...Map<String, dynamic>.from(raw),
                    'provider': provider,
                    'display_provider': displayProvider,
                  }),
                )
                .toList(growable: false)
          : const [],
      hasMore: false,
    );
  }
}

List<MobilePackage> _parseList(dynamic raw) => raw is List
    ? raw
          .whereType<Map>()
          .map(
            (item) => MobilePackage.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false)
    : const [];

class MobilePackage {
  const MobilePackage({
    required this.id,
    required this.name,
    required this.provider,
    required this.displayProvider,
    required this.destination,
    required this.destinationKey,
    required this.dataLabel,
    required this.validityLabel,
    required this.price,
    required this.currency,
    required this.packageType,
    required this.countryCode,
    required this.isFeatured,
    this.isPriceVisible = true,
    this.purchaseEnabled = true,
    this.dailyQuoteUsd,
    this.dailyReleased = false,
    this.publicOperatorKey = '',
    this.badgeLabel,
    this.description = '',
    this.supportedCountries = const [],
    this.renewalLabel = 'Not specified',
    this.voiceSmsLabel = 'Not specified',
  });

  final String id,
      name,
      provider,
      displayProvider,
      destination,
      destinationKey,
      dataLabel,
      validityLabel,
      currency,
      packageType,
      countryCode,
      description,
      renewalLabel,
      voiceSmsLabel;
  final double price;
  final bool isFeatured;
  final bool isPriceVisible;
  final bool purchaseEnabled;
  final double? dailyQuoteUsd;
  final bool dailyReleased;
  final String publicOperatorKey;
  final String? badgeLabel;
  final List<PackageCountry> supportedCountries;

  factory MobilePackage.fromJson(Map<String, dynamic> json) {
    final provider = _text(json, ['provider', 'source_provider']);
    final identity = _identity(json);
    final wmCode = _worldmoveCode(json);
    final countries = _countries(json);
    final first = countries.isNotEmpty
        ? countries.first
        : const PackageCountry(name: '', code: '');
    final data = _first([
      json['data_quantity'],
      json['data_gb'],
      json['data'],
      json['dataAmount'],
      json['dataAllowance'],
      json['data_allowance'],
      json['capacity'],
      _dataFromText(identity),
    ]);
    final validity = _first([
      json['package_validity'],
      json['validity_days'],
      json['validityDays'],
      json['days'],
      json['durationDays'],
      json['validity'],
      _validityFromText(identity),
    ]);
    final price =
        double.tryParse(
          '${_first([json['final_price'], json['finalPrice'], json['price'], json['sale_price'], json['salePrice'], json['reseller_price'], json['resellerPrice'], 0])}',
        ) ??
        0;

    final renewalLabel = _text(json, ['renewal_label', 'renewalLabel']);
    final voiceSmsLabel = _text(json, ['voice_sms_label', 'voiceSmsLabel']);

    final rawDestination = _text(json, [
      'destination_label',
      'coverage_label',
      'productRegion',
      'destination',
      'region',
    ]);

    final explicitDestinationKey = _text(json, [
      'destination_key',
    ]).toLowerCase();

    var destinationKey = explicitDestinationKey.isNotEmpty
        ? explicitDestinationKey
        : _destination(json, identity);

    if (destinationKey == 'eu') destinationKey = 'europe';
    if (destinationKey == 'world') destinationKey = 'global';
    if (destinationKey == 'turkiye') destinationKey = 'turkey';

    final countryCode = first.code.toUpperCase();

    var destination = rawDestination.isNotEmpty
        ? rawDestination
        : (first.name.isNotEmpty ? first.name : 'Global');

    if (destinationKey == 'europe' || countryCode == 'EU') {
      destination = 'Europe';
    } else if (destinationKey == 'turkey' || countryCode == 'TR') {
      destination = 'Turkey';
    } else if (destinationKey == 'global') {
      destination = 'Global';
    }

    return MobilePackage(
      id: provider.toLowerCase() == 'worldmove' && wmCode.isNotEmpty
          ? wmCode
          : _text(json, [
              'id',
              'package_id',
              'planCode',
              'channel_dataplan_id',
              'sku',
              'productCode',
              'product_code',
              'code',
            ]),
      name: _name(json, identity, wmCode, data, validity),
      provider: provider,
      displayProvider: _display(json, identity, wmCode),
      destination: destination,
      destinationKey: destinationKey,
      dataLabel: json['data_unlimited'] == true || json['unlimited'] == true
          ? 'Unlimited'
          : data == null
          ? 'Data'
          : '${_clean(data)} ${_text(json, ['data_unit']).isNotEmpty ? _text(json, ['data_unit']) : 'GB'}',
      validityLabel: validity == null
          ? 'Flexible'
          : '${_clean(validity)} ${_text(json, ['package_validity_unit']).isNotEmpty ? _text(json, ['package_validity_unit']) : 'Days'}',
      price: price,
      currency: _text(json, ['currency']).isNotEmpty
          ? _text(json, ['currency'])
          : 'USD',
      packageType: _type(json, identity, provider),
      countryCode: countryCode,
      isFeatured: json['is_featured'] == true || json['isFeatured'] == true,
      purchaseEnabled: json['purchase_enabled'] != false &&
          json['checkout_enabled'] != false && json['is_available'] != false &&
          json['stock'] != false && json['catalogPreview'] != true &&
          !const ['hidden', 'out_of_stock', 'coming_soon'].contains(json['sales_status']),
      dailyQuoteUsd: json['preview_pricing'] is Map &&
          json['preview_pricing']['currency'] == 'USD'
          ? double.tryParse('${json['preview_pricing']['charge_amount']}') : null,
      dailyReleased: json['purchase_enabled'] == true &&
          json['checkout_enabled'] == true && json['stock'] == true &&
          json['is_available'] == true && json['catalogPreview'] != true &&
          json['catalog_preview'] != true,
      publicOperatorKey: _text(json, ['operator_id', 'operatorId']),
      isPriceVisible:
          json['is_price_visible'] == true ||
          json['isPriceVisible'] == true ||
          (!json.containsKey('is_price_visible') &&
              !json.containsKey('isPriceVisible') &&
              price > 0),
      badgeLabel: _badgeLabel(json),
      description: _description(json),
      supportedCountries: countries,
      renewalLabel: renewalLabel.isEmpty ? 'Not specified' : renewalLabel,
      voiceSmsLabel: voiceSmsLabel.isEmpty ? 'Not specified' : voiceSmsLabel,
    );
  }

  static String? _badgeLabel(Map<String, dynamic> json) {
    if (json['is_best_seller'] == true || json['bestSeller'] == true) {
      return 'Best Seller';
    }
    if (json['is_best_value'] == true || json['bestValue'] == true) {
      return 'Best Value';
    }
    if (json['is_new'] == true || json['isNew'] == true) {
      return 'New';
    }
    if (json['is_featured'] == true || json['isFeatured'] == true) {
      return 'Featured';
    }
    return null;
  }

  bool get isPriceAvailable => isPriceVisible && price > 0;
  String get formattedPrice => isPriceAvailable
      ? DisplayCurrencyController.formatUsd(price)
      : 'Contact Admin';

  num? get dataGb => num.tryParse(
    RegExp(r'\d+(?:\.\d+)?').firstMatch(dataLabel)?.group(0) ?? '',
  );
  int? get validityDays =>
      int.tryParse(RegExp(r'\d+').firstMatch(validityLabel)?.group(0) ?? '');

  MobilePackage withPrice(double value) => MobilePackage(
    id: id,
    name: name,
    provider: provider,
    displayProvider: displayProvider,
    destination: destination,
    destinationKey: destinationKey,
    dataLabel: dataLabel,
    validityLabel: validityLabel,
    price: value,
    currency: currency,
    packageType: packageType,
    countryCode: countryCode,
    isFeatured: isFeatured,
    isPriceVisible: value > 0,
    purchaseEnabled: purchaseEnabled,
    dailyQuoteUsd: dailyQuoteUsd,
    dailyReleased: dailyReleased,
    publicOperatorKey: publicOperatorKey,
    badgeLabel: badgeLabel,
    description: description,
    supportedCountries: supportedCountries,
    renewalLabel: renewalLabel,
    voiceSmsLabel: voiceSmsLabel,
  );

  int? get worldmoveDailyDays {
    if (provider.toLowerCase() != 'worldmove' || packageType != 'simcard') return null;
    final match = RegExp(r'^(?:WM-EU-B-10GB-(7|10|15|20|30)|WM-TR-10MAX-(5|10|15|20|30))D$',
        caseSensitive: false).firstMatch(id);
    return int.tryParse(match?.group(1) ?? match?.group(2) ?? '');
  }

  bool get canPurchase => isPriceAvailable && purchaseEnabled &&
      (worldmoveDailyDays == null ||
        (dailyReleased && dailyQuoteUsd != null && dailyQuoteUsd!.isFinite &&
         dailyQuoteUsd! > 0 && currency == 'USD' &&
         (price - dailyQuoteUsd!).abs() < .005));

  String get operatorKey {
    if (publicOperatorKey.isNotEmpty) {
      final key = publicOperatorKey.toLowerCase();
      if (const ['lyca', 'lycamobile'].contains(key)) return 'llamaya';
      return key;
    }
    final p = provider.toLowerCase(),
        label = displayProvider.toLowerCase(),
        code = id.toUpperCase();
    if (p == 'worldmove') {
      if (code.startsWith('WM-EU-B-')) return 'kpn';
      if (code.startsWith('WM-TR-')) return 'turkey';
      if (code.startsWith('WM-E-J1-WLD-')) return 'orange-world';
      if (code.startsWith('WM-E-J1-VDFES-')) return 'vodafone';
      if (code.startsWith('WM-E-J1-O-')) return 'worldmove';
      return 'worldmove';
    }

    if (p == 'tgt') return 'orange-balkans';
    if (p == 'flexnet') return 'flexnet';
    if (p.contains('airhub')) return 'vodafone';
    if (p == 'manual') return 'manual';

    if (label.contains('movistar')) return 'movistar';
    if (label.contains('kpn')) return 'kpn';
    if (label.contains('orange') && label.contains('europe')) {
      return 'worldmove';
    }
    if (label.contains('orange') && label.contains('world')) {
      return 'orange-world';
    }
    if (label.contains('orange') && label.contains('balkan')) {
      return 'orange-balkans';
    }
    if (label.contains('vodafone')) return 'vodafone';
    if (label.contains('big data')) return 'flexnet';
    if (label.contains('balkan')) return 'orange-balkans';
    return p;
  }

  static String _name(
    Map<String, dynamic> j,
    String identity,
    String wmCode,
    dynamic data,
    dynamic validity,
  ) {
    final p = _text(j, ['provider']).toLowerCase();
    final rawName = _text(j, [
      'name',
      'package_name',
      'productName',
      'product_name',
      'planName',
      'title',
    ]);
    final fallbackName = _simplifyRawName(
      rawName.isEmpty ? 'Package' : rawName,
    );
    final dataText = _displayData(data);
    final validityText = _displayValidity(validity);
    final suffix = [
      dataText,
      validityText,
    ].where((value) => value.isNotEmpty).join(' ');

    if (p == 'worldmove') {
      final code = wmCode.isNotEmpty ? wmCode : identity.toUpperCase();
      final operator = code.startsWith('WM-EU-B-')
          ? 'KPN Europe'
          : code.startsWith('WM-TR-')
          ? 'Turkey'
          : code.startsWith('WM-E-J1-WLD-')
          ? 'Orange World'
          : code.startsWith('WM-E-J1-VDFES-')
          ? 'Vodafone'
          : code.startsWith('WM-E-J1-O-')
          ? 'Orange Europe'
          : 'Worldmove';
      return suffix.isEmpty ? fallbackName : '$operator $suffix';
    }
    if (p == 'tgt') {
      return suffix.isEmpty ? 'Orange Balkans' : 'Orange Balkans $suffix';
    }
    if (p == 'flexnet') {
      return suffix.isEmpty ? 'Orange Big Data' : 'Orange Big Data $suffix';
    }
    if (p.contains('airhub')) {
      return suffix.isEmpty ? fallbackName : 'Vodafone $suffix';
    }
    return fallbackName.isEmpty ? 'Package' : fallbackName;
  }

  static String _display(
    Map<String, dynamic> j,
    String identity,
    String wmCode,
  ) {
    if (_text(j, ['provider']).toLowerCase() == 'worldmove') {
      final c = wmCode.isNotEmpty ? wmCode : identity.toUpperCase();
      if (c.startsWith('WM-EU-B-')) return 'KPN Europe';
      if (c.startsWith('WM-TR-')) return 'T.T Turkey';
      if (c.startsWith('WM-E-J1-WLD-')) return 'Orange World';
      if (c.startsWith('WM-E-J1-VDFES-')) return 'Vodafone';
      if (c.startsWith('WM-E-J1-O-')) return 'Orange Europe';
      return 'Worldmove';
    }
    final value = _text(j, [
      'display_brand',
      'display_provider',
      'provider_label',
      'operator_name',
      'provider',
    ]);
    return value.isEmpty ? 'Roam2World' : value;
  }

  static String _destination(Map<String, dynamic> j, String text) {
    final n = '${j['productRegion'] ?? ''} ${j['destination'] ?? ''} $text'
        .toLowerCase();
    if (n.contains('wm-tr-') || n.contains('turkey') || n.contains('turkiye')) {
      return 'turkey';
    }
    if (n.contains('wm-e-j1-wld-') ||
        n.contains('global') ||
        n.contains('world')) {
      return 'global';
    }
    if (n.contains('wm-eu-b-') ||
        n.contains('wm-e-j1-') ||
        n.contains('europe')) {
      return 'europe';
    }
    return '';
  }

  static String _type(
    Map<String, dynamic> j,
    String identity,
    String provider,
  ) {
    final value = _text(j, [
      'package_type',
      'packageType',
      'product_type',
    ]).toLowerCase();
    final code = identity.toUpperCase();
    if (j['is_esim'] == false ||
        value == 'sim' ||
        value == 'simcard' ||
        value == 'physical_sim' ||
        (provider.toLowerCase() == 'worldmove' &&
            code.startsWith('WM-EU-B-')) ||
        (provider.toLowerCase() == 'tgt' && code.contains('E-185-SC-'))) {
      return 'simcard';
    }
    return 'esim';
  }

  static List<PackageCountry> _countries(Map<String, dynamic> j) {
    final values = <dynamic>[
      j['supported_countries'],
      j['supportedCountries'],
      j['coverage_countries'],
      j['coverageCountries'],
      j['country_list'],
      j['countryList'],
      j['country_codes'],
      j['countryCodes'],
      j['countries'],
      j['coverage'],
      j['country'],
    ];

    final result = <PackageCountry>[];
    final seen = <String>{};
    for (final value in values) {
      for (final item in _flattenCoverage(value)) {
        final country = _countryFromCoverage(item);
        if (country == null) continue;
        final key = country.code.isNotEmpty
            ? country.code
            : country.name.toLowerCase();
        if (seen.add(key)) result.add(country);
      }
    }

    final identity = _identity(j).toUpperCase();
    if (identity.startsWith('WM-TR-') && seen.add('TR')) {
      result.add(const PackageCountry(name: 'Turkey', code: 'TR'));
    }

    if (identity.startsWith('WM-E-J1-VDFES-')) {
      for (final country in const [
        PackageCountry(name: 'Europe', code: 'EU'),
        PackageCountry(name: 'United States', code: 'US'),
        PackageCountry(name: 'United Kingdom', code: 'GB'),
        PackageCountry(name: 'Turkey', code: 'TR'),
      ]) {
        if (seen.add(country.code)) result.add(country);
      }
    }

    return result;
  }

  static String _description(Map<String, dynamic> j) {
    for (final key in const [
      'description',
      'package_description',
      'plan_description',
      'product_description',
      'short_description',
    ]) {
      final text = j[key]?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }
}

class PackageCountry {
  const PackageCountry({required this.name, required this.code});
  final String name, code;
}

String _displayData(dynamic value) {
  if (value == null) return '';
  final text = '$value'.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || RegExp(r'^n\/?a$', caseSensitive: false).hasMatch(text)) {
    return '';
  }
  final numeric = num.tryParse(text);
  return numeric == null ? text : '${_clean(numeric)}GB';
}

String _displayValidity(dynamic value) {
  if (value == null) return '';
  var text = '$value'.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || RegExp(r'^n\/?a$', caseSensitive: false).hasMatch(text)) {
    return '';
  }
  final numeric = num.tryParse(text);
  if (numeric != null) return '${_clean(numeric)} Days';
  text = text.replaceAll(RegExp(r'\bD\b', caseSensitive: false), 'Days');
  return text;
}

String _simplifyRawName(String value) {
  var text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceFirst(
    RegExp(r'^\s*[\[【]?(?:eSIM|Sim|SIM)[\]】]?\s*', caseSensitive: false),
    '',
  );
  text = text.replaceAll(
    RegExp(r'\([^)]*countries?[^)]*\)', caseSensitive: false),
    '',
  );
  text = text.replaceAll(RegExp(r'\(e0?1\)', caseSensitive: false), '');
  text = text.replaceAll(
    RegExp(r'\busage\s+package\b', caseSensitive: false),
    '',
  );
  text = text.replaceAll(RegExp(r'\s*\/\s*'), ' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text;
}

Iterable<dynamic> _flattenCoverage(dynamic value) sync* {
  if (value == null) return;
  if (value is List) {
    for (final item in value) {
      yield* _flattenCoverage(item);
    }
    return;
  }
  if (value is Map) {
    yield value;
    return;
  }
  final text = '$value'.trim();
  if (text.isEmpty) return;
  for (final token in text.split(RegExp(r'[,;/|]'))) {
    final trimmed = token.trim();
    if (trimmed.isNotEmpty) yield trimmed;
  }
}

PackageCountry? _countryFromCoverage(dynamic item) {
  if (item is Map) {
    final m = Map<String, dynamic>.from(item);
    final rawCode =
        '${m['code'] ?? m['country_code'] ?? m['iso2'] ?? m['countryCode'] ?? ''}'
            .trim()
            .toUpperCase();
    final rawName =
        '${m['name'] ?? m['country_name'] ?? m['country'] ?? m['countryName'] ?? rawCode}'
            .trim();
    final code = rawCode.isNotEmpty ? rawCode : _countryCode(rawName);
    if (code.isEmpty && rawName.isEmpty) return null;
    return PackageCountry(
      name: rawName.isEmpty || rawName.length == 2
          ? _countryName(code)
          : rawName,
      code: code,
    );
  }

  final text = '$item'.trim();
  if (text.isEmpty) return null;
  final code = text.length == 2 ? text.toUpperCase() : _countryCode(text);
  if (code.isEmpty) return null;
  return PackageCountry(name: _countryName(code), code: code);
}

String _countryCode(String name) {
  final normalized = name.trim().toLowerCase();
  return const {
        'austria': 'AT',
        'belgium': 'BE',
        'bulgaria': 'BG',
        'switzerland': 'CH',
        'cyprus': 'CY',
        'czechia': 'CZ',
        'czech republic': 'CZ',
        'germany': 'DE',
        'denmark': 'DK',
        'estonia': 'EE',
        'spain': 'ES',
        'finland': 'FI',
        'france': 'FR',
        'united kingdom': 'GB',
        'uk': 'GB',
        'greece': 'GR',
        'croatia': 'HR',
        'hungary': 'HU',
        'ireland': 'IE',
        'iceland': 'IS',
        'italy': 'IT',
        'lithuania': 'LT',
        'luxembourg': 'LU',
        'latvia': 'LV',
        'malta': 'MT',
        'netherlands': 'NL',
        'norway': 'NO',
        'poland': 'PL',
        'portugal': 'PT',
        'romania': 'RO',
        'serbia': 'RS',
        'sweden': 'SE',
        'slovenia': 'SI',
        'slovakia': 'SK',
        'turkey': 'TR',
        'turkiye': 'TR',
        'türkiye': 'TR',
        'ukraine': 'UA',
        'united states': 'US',
        'usa': 'US',
        'canada': 'CA',
        'mexico': 'MX',
        'brazil': 'BR',
        'australia': 'AU',
        'new zealand': 'NZ',
        'japan': 'JP',
        'united arab emirates': 'AE',
        'saudi arabia': 'SA',
        'europe': 'EU',
      }[normalized] ??
      '';
}

String _worldmoveCode(Map<String, dynamic> j) => _text(j, [
  'wmproductId',
  'wmproduct_id',
  'wmProductId',
  'productCode',
  'product_code',
  'code',
  'sku',
  'id',
]).toUpperCase();

String _identity(Map<String, dynamic> j) => [
  j['id'],
  j['wmproductId'],
  j['wmproduct_id'],
  j['wmProductId'],
  j['package_id'],
  j['planCode'],
  j['productCode'],
  j['product_code'],
  j['code'],
  j['sku'],
  j['name'],
  j['package_name'],
  j['productName'],
  j['product_name'],
  j['planName'],
  j['productRegion'],
  j['operator_name'],
  j['operator'],
].where((v) => v != null && '$v'.trim().isNotEmpty).join(' ');

String _text(Map<String, dynamic> j, List<String> keys) {
  for (final key in keys) {
    final v = j[key];
    if (v != null && v.toString().trim().isNotEmpty) return v.toString().trim();
  }
  return '';
}

dynamic _first(List<dynamic> values) {
  for (final v in values) {
    if (v != null && v.toString().trim().isNotEmpty) return v;
  }
  return null;
}

String _clean(dynamic v) {
  final n = num.tryParse('$v');
  if (n == null) return '$v';
  return n == n.roundToDouble() ? '${n.toInt()}' : '$n';
}

num? _dataFromText(String text) {
  final match = RegExp(
    r'(\d+(?:\.\d+)?)\s*GB',
    caseSensitive: false,
  ).firstMatch(text);
  if (match != null) return num.tryParse(match.group(1)!);
  const fallbacks = {
    'WM-E-J1-VDFES-M': 25,
    'WM-E-J1-VDFES-XL': 45,
    'WM-E-J1-VDFES-XXL': 60,
    'WM-E-J1-WLD-O-14D': 20,
    'WM-E-J1-WLD-O-MINI-30D': 3,
  };
  for (final e in fallbacks.entries) {
    if (text.toUpperCase().contains(e.key)) return e.value;
  }
  return null;
}

int? _validityFromText(String text) {
  final match = RegExp(
    r'(\d+)\s*(?:D|DAY|DAYS)(?:\b|/)',
    caseSensitive: false,
  ).firstMatch(text);
  if (match != null) return int.tryParse(match.group(1)!);
  if (text.toUpperCase().contains('WM-E-J1-VDFES-')) return 30;
  return null;
}

String _countryName(String code) =>
    const {
      'AT': 'Austria',
      'BE': 'Belgium',
      'BG': 'Bulgaria',
      'CH': 'Switzerland',
      'CY': 'Cyprus',
      'CZ': 'Czechia',
      'DE': 'Germany',
      'DK': 'Denmark',
      'EE': 'Estonia',
      'ES': 'Spain',
      'FI': 'Finland',
      'FR': 'France',
      'GB': 'United Kingdom',
      'GR': 'Greece',
      'HR': 'Croatia',
      'HU': 'Hungary',
      'IE': 'Ireland',
      'IS': 'Iceland',
      'IT': 'Italy',
      'LT': 'Lithuania',
      'LU': 'Luxembourg',
      'LV': 'Latvia',
      'MT': 'Malta',
      'NL': 'Netherlands',
      'NO': 'Norway',
      'PL': 'Poland',
      'PT': 'Portugal',
      'RO': 'Romania',
      'RS': 'Serbia',
      'SE': 'Sweden',
      'SI': 'Slovenia',
      'SK': 'Slovakia',
      'TR': 'Turkey',
      'UA': 'Ukraine',
      'US': 'United States',
      'CA': 'Canada',
      'MX': 'Mexico',
      'BR': 'Brazil',
      'AU': 'Australia',
      'NZ': 'New Zealand',
      'JP': 'Japan',
      'AE': 'United Arab Emirates',
      'SA': 'Saudi Arabia',
      'EU': 'Europe',
    }[code] ??
    code;
