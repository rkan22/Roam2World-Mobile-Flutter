import '../../core/currency/display_currency_controller.dart';


// Exact commercial families used by the web catalog; not inferred from a region label.
bool isMobileKpnSku(String id) => RegExp(r'^WM-(?:E-)?EU-B-', caseSensitive: false).hasMatch(id.trim());
bool isMobilePluscellLiteSku(String id) => RegExp(r'^WM-(?:E-)?EU-C-', caseSensitive: false).hasMatch(id.trim());
bool isMobileCaucasusSku(String id) => const {
  '594d53549960404f9d4b7731fed8785f', '0eccb6ea7fbc43b3a2e120372c52cfa3',
  'f80cc03e90f24fe09b9cbf60937c03c3', 'eaa25a42bc464b71835dd2a4649353f2',
  '7aba2dee9d7d4fb087f6b7d3aaf7d531', '84d2e94c9a5f475e988b90bb78641bf0',
}.contains(id.trim().toLowerCase());

// Web checkout uses exact supplier-confirmed eSIM identities, not UUID shape.
bool isMobileVerifiedTsimEsimSku(String id) =>
    isMobileCaucasusSku(id) || const {
      'a62ddde30d4048579db9c247e1374125', '8888ec51d0b541d792487f85670fb601',
      'c48dd57a94df432aaf95ea1aec8e7bd7', '9b752b7278ae4e65a04011f1deb0714d',
      '75c79862611e4281b37863fcb9de7bb3',
      '675fd0a921034d19b3b9110ac97f77e1', '48785bcf20fa4edf8c8e7417e4e0ac20',
      '388fa094057f45d78d938e4a3fa4675c', 'aac176aee32e49fc946e62d11285bf73',
      '4683e0dff9354c3d8ecd342458e09384', 'd1d95a0c62d04120854d08212962cfe5',
      'a33b46b283294c1d94b25b67328652f2', '7355e704a33c43989a9484f8fe133bd0',
      '0e2fd26eed3d479dab6fd06ab89ac819', 'b7e3f7e7bc9945b384df3fb99a6d3a66',
    }.contains(id.trim().toLowerCase());

// Commercial authorization is supplied by the account-scoped catalog.
int? cxtravelCommercialActivation(Map<String, dynamic> row, String id) {
  const approved = <String, int>{
    'Pe_698ad269e7883': 2, 'Pe_698ad269eac19': 2, 'Pe_698ad269ebe8c': 2,
    'Pe_691ae327c3ed8': 1, 'Pe_691ae327c316d': 1, 'Pe_691ae327c23a9': 1,
    'Pe_693930774d206': 1, 'Pe_693930774c083': 1, 'Pe_6939307749127': 1,
    'Pe_6a351b0d2ccd3': 2, 'Pe_6a351b0d2b962': 2, 'Pe_6a351b0d286a4': 2,
    'Pe_6b0e88f3224ee': 2, 'Pe_6b0e88f326f12': 2, 'Pe_6b0e88f328edf': 2,
  };
  if (row['kind'] != 'esim' || row['test_order'] == true ||
      row['sales_status'] != 'available') return null;
  final offer = row['commercial_offer'];
  if (offer is! Map || offer['sku'] != id || offer['purchase_enabled'] != true) return null;
  if (row['ctexcel_partner_preview'] == true) {
    if (!const {'Pe_6b0e43594dca2', 'Pe_6b0e43594fe46', 'Pe_6b0e435946de6',
      'Pe_6b0e43594bc7c', 'Pe_6b0e435951e3c'}.contains(id) ||
        row['owner_catalog_terms_confirmed'] != true ||
        row['catalog_visible'] != true || row['checkout_enabled'] != true ||
        row['purchase_enabled'] != true || offer['activation_type'] != 0) return null;
    return 0;
  }
  final activation = approved[id];
  final network = row['network_details'];
  if (activation == null || network is! Map ||
      network['activation_type'] != activation || offer['activation_type'] != activation) return null;
  if ((id.startsWith('Pe_6a351b') || id.startsWith('Pe_6b0e88')) &&
      row['duration_days'] != 27) return null;
  return activation;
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
      // Both priced previews and released commercial DTOs are valid catalog
      // entries. Checkout remains independently guarded below.
      if (cxtravel && (!visible || row['kind'] != 'esim' ||
          row['test_order'] == true)) {
        continue;
      }
      if (cxtravel && key.isEmpty) {
        final operator = (row['operator'] ?? brand).toString().toLowerCase();
        if (operator == 'orange-es') key = 'orange-spain';
        if (operator == 'llamaya-es') key = 'llamaya';
        if (operator == 'ctexcel-uk') key = 'ctexcel';
        if (operator.startsWith('vodafone')) key = 'vodafone';
      }
      final cxActivation = cxtravel && visible ? cxtravelCommercialActivation(row, id) : null;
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
        if (cxtravel && const {'orange-spain', 'llamaya', 'ctexcel', 'vodafone'}.contains(key))
          'destination_key': 'europe',
        if (cxtravel && const {'orange-spain', 'llamaya', 'ctexcel', 'vodafone'}.contains(key))
          'destination': 'Europe',
        if (cxtravel && row['supported_countries'] == null && row['network_details'] is Map)
          'supported_countries': (row['network_details'] as Map)['countries'],
        'data_gb': row['data_gb'] ?? row['dataGb'],
        'data_unlimited': movistar || row['data_unlimited'] == true,
        'currency': cxtravel || movistar ? 'EUR' : row['currency'] ?? 'USD',
        'price': visible ? amount : 0,
        'final_price': visible ? amount : 0,
        'is_price_visible': visible,
        'isPriceVisible': visible,
        if (cxtravel) 'cxtravel_activation_type': cxActivation,
        if (cxtravel && cxActivation != null) ...{
          'checkout_enabled': true, 'is_available': true, 'stock': true,
          'catalogPreview': false, 'catalog_preview': false,
        },
        // Dedicated mobile checkout adapters must be verified before release.
        'purchase_enabled': (cxtravel && cxActivation != null) || (provider == 'activationsim' && !movistar && key == 'llamaya' &&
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
    this.cxtravelActivationType,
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
  final int? cxtravelActivationType;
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

    final operator = _text(json, ['operator_id', 'operatorId', 'display_brand', 'display_provider']).toLowerCase();
    final llamayaEurope = provider.toLowerCase() == 'activationsim' &&
        (const {'llamaya', 'lyca', 'lycamobile'}.contains(operator) ||
         identity.toUpperCase().startsWith('LYCA-'));
    if (llamayaEurope) destinationKey = 'europe';
    if (provider.toLowerCase() == 'worldmove') {
      if (isMobileKpnSku(wmCode)) destinationKey = 'europe';
      if (isMobilePluscellLiteSku(wmCode)) destinationKey = 'balkans';
    }
    if (provider.toLowerCase() == 'tsim' && isMobileCaucasusSku(_text(json, ['id', 'package_id', 'channel_dataplan_id']))) destinationKey = 'caucasus';
    final countryCode = destinationKey == 'europe' ? 'EU' : first.code.toUpperCase();

    var destination = rawDestination.isNotEmpty
        ? rawDestination
        : (first.name.isNotEmpty ? first.name : 'Global');

    if (destinationKey == 'europe' || countryCode == 'EU') {
      destination = 'Europe';
    } else if (destinationKey == 'turkey' || countryCode == 'TR') {
      destination = 'Turkey';
    } else if (destinationKey == 'balkans') {
      destination = 'Europe & Balkans';
    } else if (destinationKey == 'caucasus') {
      destination = 'Caucasus';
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
          json['stock'] != false && json['catalogPreview'] != true && json['catalog_preview'] != true &&
          !const ['hidden', 'out_of_stock', 'coming_soon'].contains(json['sales_status']),
      cxtravelActivationType: json['cxtravel_activation_type'] is int ? json['cxtravel_activation_type'] as int : null,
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
      description: llamayaEurope ? _llamayaDescription(json) : _description(json),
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
    cxtravelActivationType: cxtravelActivationType,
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
      (provider.toLowerCase() != 'cxtravel' || packageType != 'esim' ||
        (const [0, 1, 2, 3].contains(cxtravelActivationType) && RegExp(r'^Pe_[A-Za-z0-9_-]{3,96}$').hasMatch(id))) &&
      (provider.toLowerCase() != 'tsim' || packageType != 'esim' || isMobileVerifiedTsimEsimSku(id)) &&
      (worldmoveDailyDays == null ||
        (dailyReleased && dailyQuoteUsd != null && dailyQuoteUsd!.isFinite &&
         dailyQuoteUsd! > 0 && currency == 'USD' &&
         (price - dailyQuoteUsd!).abs() < .005));

  String get operatorKey {
    if (provider.toLowerCase() == 'worldmove' && isMobileKpnSku(id)) return 'kpn';
    if (provider.toLowerCase() == 'worldmove' && isMobilePluscellLiteSku(id)) return 'pluscell-lite';
    if (provider.toLowerCase() == 'tsim' && isMobileCaucasusSku(id)) return 'caucasus';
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
    // Presentation only: preserve the exact catalog SKU and commercial data.
    if (p == 'cxtravel') {
      final sku = _text(j, ['id', 'package_id', 'sku']).toUpperCase();
      const orangeSpainNames = {
        'PE_6939307749127': 'Orange Spain 80 GB + 15 GB EU',
        'PE_693930774C083': 'Orange Spain 260 GB + 22 GB EU',
        'PE_693930774D206': 'Orange Spain 350 GB + 30 GB EU',
      };
      final label = orangeSpainNames[sku];
      if (label != null) return label;
    }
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
      final operator = isMobileKpnSku(code)
          ? 'KPN Europe'
          : isMobilePluscellLiteSku(code)
          ? 'Pluscell Lite'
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
      if (isMobileKpnSku(c)) return 'KPN Europe';
      if (isMobilePluscellLiteSku(c)) return 'Pluscell Lite';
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
            (code.startsWith('WM-EU-B-') || code.startsWith('WM-EU-C-'))) ||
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
      j['country_code'],
      j['countryCode'],
      j['country_names'],
      j['countryNames'],
      j['coveredCountries'],
      j['covered_countries'],
      j['coverageCountriesList'],
      j['network_details'],
      j['networkDetails'],
      if (j['raw'] is Map) ...[
        for (final key in const [
          'supported_countries', 'supportedCountries', 'countries',
          'countryList', 'countryCodes', 'country_codes', 'coverage_countries',
          'coverageCountries', 'coverage', 'country', 'network_details',
          'networkDetails',
        ]) (j['raw'] as Map)[key],
      ],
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

  static String _llamayaDescription(Map<String, dynamic> j) {
    final original = _description(j);
    return original.replaceAllMapped(
      RegExp(r'Includes minutes to GB nac, RLAH\+UK\+Suiza y\s*(\d+)\s*Gb', caseSensitive: false),
      (m) => 'Includes minutes and ${m[1]} GB of data. Roaming coverage: EU, UK and Switzerland.',
    );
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
    const nestedKeys = [
      'countries', 'supported_countries', 'supportedCountries',
      'coverage_countries', 'coverageCountries', 'country_list',
      'countryList', 'country_codes', 'countryCodes', 'coverage',
      'coveredCountries', 'covered_countries',
    ];
    if (nestedKeys.any(value.containsKey)) {
      for (final key in nestedKeys) {
        yield* _flattenCoverage(value[key]);
      }
    } else if (const ['code', 'country_code', 'iso2', 'countryCode',
        'country', 'country_name', 'countryName', 'iso', 'isoCode', 'name']
        .any(value.containsKey)) {
      yield value;
    }
    return;
  }
  final text = '$value'.trim();
  if (text.isEmpty) return;
  for (final token in text.split(RegExp(r'[,、;/|\n]'))) {
    final trimmed = token.trim();
    if (trimmed.isNotEmpty) yield trimmed;
  }
}

PackageCountry? _countryFromCoverage(dynamic item) {
  if (item is Map) {
    final m = Map<String, dynamic>.from(item);
    final rawCode =
        '${m['code'] ?? m['country_code'] ?? m['iso2'] ?? m['countryCode'] ?? m['iso'] ?? m['isoCode'] ?? ''}'
            .trim()
            .toUpperCase();
    final rawName =
        '${m['name'] ?? m['country_name'] ?? m['country'] ?? m['countryName'] ?? rawCode}'
            .trim();
    final normalized = rawCode == 'UK' ? 'GB' : rawCode;
    final code = RegExp(r'^[A-Z]{2}$').hasMatch(normalized) || const {'CHANNEL-ISLANDS', 'AZORES', 'MADEIRA', 'FRENCH-CARIBBEAN'}.contains(normalized) ? normalized : _countryCode(rawName);
    if (code.isEmpty && rawName.isEmpty) return null;
    return PackageCountry(
      name: rawName.isEmpty || rawName.length == 2
          ? _countryName(code)
          : rawName,
      code: code,
    );
  }

  final text = '$item'.trim().replaceFirst(RegExp(r'^and\s+', caseSensitive: false), '');
  if (text.isEmpty) return null;
  final raw = RegExp(r'^[a-zA-Z]{2}$').hasMatch(text) ? text.toUpperCase() : _countryCode(text);
  final code = raw == 'UK' ? 'GB' : raw;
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
        'slovak republic': 'SK',
        'the netherlands': 'NL',
        'republic of ireland': 'IE',
        'san marino': 'SM',
        'faroe islands': 'FO',
        'guernsey': 'GG',
        'jersey': 'JE',
        'french caribbean': 'FRENCH-CARIBBEAN',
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
        'albania': 'AL',
        'bosnia and herzegovina': 'BA',
        'montenegro': 'ME',
        'north macedonia': 'MK',
        'moldova': 'MD',
        'georgia': 'GE',
        'armenia': 'AM',
        'azerbaijan': 'AZ',
        'liechtenstein': 'LI',
        'andorra': 'AD',
        'monaco': 'MC',
        'vatican city': 'VA',
        'gibraltar': 'GI',
        'guadeloupe': 'GP',
        'french guiana': 'GF',
        'canary islands': 'IC',
        'åland islands': 'AX',
        'channel islands': 'CHANNEL-ISLANDS',
        'azores': 'AZORES',
        'madeira': 'MADEIRA',
        'martinique': 'MQ',
        'mayotte': 'YT',
        'réunion': 'RE',
        'saint martin': 'MF',
        'isle of man': 'IM',
        'kosovo': 'XK',
        'aland islands': 'AX',
        'reunion': 'RE',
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
      'VA': 'Vatican City',
      'GI': 'Gibraltar',
      'GP': 'Guadeloupe',
      'GF': 'French Guiana',
      'IC': 'Canary Islands',
      'AX': 'Åland Islands',
      'CHANNEL-ISLANDS': 'Channel Islands',
      'AZORES': 'Azores',
      'LI': 'Liechtenstein',
      'MADEIRA': 'Madeira',
      'MQ': 'Martinique',
      'YT': 'Mayotte',
      'MD': 'Moldova',
      'RE': 'Réunion',
      'MF': 'Saint Martin',
      'MC': 'Monaco',
      'IM': 'Isle of Man',
      'SM': 'San Marino',
      'FO': 'Faroe Islands',
      'GG': 'Guernsey',
      'JE': 'Jersey',
      'FRENCH-CARIBBEAN': 'French Caribbean',
      'XK': 'Kosovo',
      'AL': 'Albania',
      'BA': 'Bosnia and Herzegovina',
      'ME': 'Montenegro',
      'MK': 'North Macedonia',
      'GE': 'Georgia',
      'AM': 'Armenia',
      'AZ': 'Azerbaijan',
      'AD': 'Andorra',
    }[code] ??
    code;
