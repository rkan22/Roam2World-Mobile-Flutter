import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/widgets/package_coverage.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

void main() {
  test('parses mobile package catalog response', () {
    final catalog = PackageCatalog.fromResponse({
      'success': true,
      'data': {
        'packages': [
          {
            'id': 'turkey-10gb',
            'name': 'Turkey 10GB 30 Days',
            'provider': 'tgt',
            'display_provider': 'Orange Turkey',
            'destination_label': 'Turkey',
            'destination_key': 'turkey',
            'data_quantity': 10,
            'data_unit': 'GB',
            'package_validity': 30,
            'package_validity_unit': 'Days',
            'final_price': '15.50',
            'is_price_visible': true,
            'currency': 'USD',
            'countries': [
              {'name': 'Turkey', 'code': 'TR'},
            ],
          },
        ],
        'pagination': {'has_more': true},
      },
    });

    expect(catalog.hasMore, isTrue);
    expect(catalog.packages, hasLength(1));
    expect(catalog.packages.first.id, 'turkey-10gb');
    expect(catalog.packages.first.displayProvider, 'Orange Turkey');
    expect(catalog.packages.first.dataLabel, '10 GB');
    expect(catalog.packages.first.formattedPrice, r'$15.50');
    expect(catalog.packages.first.countryCode, 'TR');
  });

  test('hides package price unless backend explicitly allows it', () {
    final package = MobilePackage.fromJson({
      'id': 'unpriced-package',
      'name': 'Unpriced Package',
      'provider': 'flexnet',
      'price': '39.99',
      'is_price_visible': false,
    });

    expect(package.isPriceAvailable, isFalse);
    expect(package.formattedPrice, 'Contact Admin');
  });

  test('parses and classifies Worldmove unified catalog packages', () {
    final catalog = PackageCatalog.fromWorldmoveResponse({
      'success': true,
      'packages': [
        {
          'id': 'WM-E-J1-VDFES-XL',
          'provider': 'worldmove',
          'productName': 'Vodafone Travel XL',
          'productRegion': 'Europe',
          'package_type': 'ESIM',
          'is_esim': true,
          'price': '42.50',
        },
        {
          'id': 'WM-TR-10GB-30D',
          'provider': 'worldmove',
          'name': 'Turkey 10GB 30 Days',
          'productRegion': 'Turkey',
          'package_type': 'SIMCARD',
          'is_esim': false,
          'price': '12.00',
        },
      ],
    });

    expect(catalog.packages, hasLength(2));
    expect(catalog.packages.first.displayProvider, 'Vodafone');
    expect(catalog.packages.first.operatorKey, 'vodafone');
    expect(catalog.packages.first.destinationKey, 'europe');
    expect(catalog.packages.first.dataLabel, '45 GB');
    expect(catalog.packages.first.validityLabel, '30 Days');
    expect(catalog.packages.first.packageType, 'esim');
    expect(catalog.packages.last.displayProvider, 'T.T Turkey');
    expect(catalog.packages.last.operatorKey, 'turkey');
    expect(catalog.packages.last.destinationKey, 'turkey');
    expect(catalog.packages.last.packageType, 'simcard');
  });

  test('accepts a nested Worldmove package list', () {
    final catalog = PackageCatalog.fromWorldmoveResponse({
      'data': {
        'packages': [
          {
            'id': 'WM-E-J1-O-T20',
            'provider': 'worldmove',
            'name': 'Orange Europe 20GB',
            'price': '12.00',
          },
        ],
      },
    });

    expect(catalog.packages.single.id, 'WM-E-J1-O-T20');
  });

  test('normalizes manual fulfillment catalog products', () {
    final catalog = PackageCatalog.fromManualResponse({
      'success': true,
      'data': [
        {
          'id': 'database-row-id',
          'package_id': 'MANUAL-VDF-600',
          'operator_name': 'Vodafone',
          'product_name': 'Vodafone 600GB',
          'product_type': 'sim',
          'data_gb': '600',
          'validity_days': 30,
          'coverage_countries': ['Europe'],
          'base_price': '25.00',
          'currency': 'USD',
        },
      ],
    });

    final package = catalog.packages.single;
    expect(package.id, 'MANUAL-VDF-600');
    expect(package.provider, 'manual');
    expect(package.displayProvider, 'Vodafone');
    expect(package.destinationKey, 'europe');
    expect(package.packageType, 'simcard');
    expect(package.dataLabel, '600 GB');
  });

  test('classifies Worldmove physical SIM and exposes filter values', () {
    final catalog = PackageCatalog.fromWorldmoveResponse({
      'packages': [
        {
          'id': 'WM-EU-B-30D-20GB',
          'provider': 'worldmove',
          'productName': 'KPN Europe 20GB',
          'productRegion': 'Europe',
          'price': '18.00',
        },
      ],
    });

    final package = catalog.packages.single;
    expect(package.packageType, 'simcard');
    expect(package.dataGb, 20);
    expect(package.validityDays, 30);
  });

  test('normalizes a direct provider catalog response', () {
    final catalog = PackageCatalog.fromProviderResponse(
      {
        'data': {
          'packages': [
            {
              'planCode': 'AIR-EU-200',
              'planName': 'Europe 200GB',
              'dataAmount': 200,
              'validityDays': 30,
              'destination': 'Europe',
              'price': '20.00',
            },
          ],
        },
      },
      provider: 'airhub',
      displayProvider: 'Vodafone',
    );

    final package = catalog.packages.single;
    expect(package.id, 'AIR-EU-200');
    expect(package.name, 'Vodafone 200GB 30 Days');
    expect(package.displayProvider, 'Vodafone');
    expect(package.dataLabel, '200 GB');
    expect(package.validityLabel, '30 Days');
    expect(package.destinationKey, 'europe');
  });

  test('simplifies TGT names and preserves supported countries', () {
    final catalog = PackageCatalog.fromProviderResponse(
      {
        'data': [
          {
            'productCode': 'E-185-ES-AU-EO1-T-30D-10GB',
            'planName': 'E-185-ES-AU-EO1-T-30D-10GB',
            'dataAmount': 10,
            'validityDays': 30,
            'supportedCountries': [
              {'name': 'Germany', 'code': 'DE'},
              {'name': 'France', 'code': 'FR'},
            ],
            'price': '9.00',
          },
        ],
      },
      provider: 'tgt',
      displayProvider: 'Orange Balkans',
    );

    final package = catalog.packages.single;
    expect(package.name, 'Orange Balkans 10GB 30 Days');
    expect(package.supportedCountries, hasLength(2));
    expect(package.supportedCountries.first.code, 'DE');
  });

  test('keeps destination label consistent with Europe coverage', () {
    final package = MobilePackage.fromJson({
      'id': 'orange-balkans-1gb',
      'name': 'Orange Balkans 1GB 3 Days',
      'provider': 'tgt',
      'destination_label': 'Global',
      'destination_key': 'europe',
      'data_quantity': 1,
      'package_validity': 3,
      'countries': [
        {'name': 'Europe', 'code': 'EU'},
      ],
    });

    expect(package.destinationKey, 'europe');
    expect(package.destination, 'Europe');
    expect(package.countryCode, 'EU');
  });

  test('parses nested supplier country lists without expanding regional codes', () {
    final package = MobilePackage.fromJson({
      'id': 'coverage-test',
      'provider': 'airhub',
      'destination_key': 'europe',
      'raw': {
        'network_details': {
          'countries': ['UK', {'countryCode': 'DE', 'countryName': 'Germany'}],
        },
        'countryList': ['France'],
      },
    });
    expect(package.supportedCountries.map((item) => item.code), containsAll(['GB', 'DE', 'FR']));
    expect(package.supportedCountries.map((item) => item.code), isNot(contains('ES')));
  });

  test('retains all reviewed Llamaya countries and territories', () {
    final package = MobilePackage.fromJson({
      'id': 'Pe_6a351b0d2b962',
      'provider': 'cxtravel',
      'destination_key': 'europe',
      'network_details': {'countries': ["Germany", "Austria", "Belgium", "Bulgaria", "Cyprus", "Croatia", "Denmark", "Vatican City", "Slovakia", "Slovenia", "Spain", "Estonia", "Finland", "France", "Gibraltar", "Greece", "Guadeloupe", "French Guiana", "Hungary", "Canary Islands", "Ireland", "Iceland", "Åland Islands", "Channel Islands", "Italy", "Azores", "Latvia", "Liechtenstein", "Lithuania", "Luxembourg", "Madeira", "Malta", "Martinique", "Mayotte", "Moldova", "Norway", "Netherlands", "Poland", "Portugal", "Czech Republic", "United Kingdom", "Réunion", "Romania", "Saint Martin", "Sweden", "Switzerland", "Ukraine"]},
    });
    expect(package.supportedCountries, hasLength(47));
    expect(package.supportedCountries.map((c) => c.code), containsAll(['IC', 'AZORES', 'MADEIRA', 'CHANNEL-ISLANDS', 'AX', 'CH']));
    expect(package.supportedCountries.map((c) => c.code), isNot(contains('TR')));
  });

  test('retains all reviewed Vodafone countries and territories', () {
    final package = MobilePackage.fromJson({
      'id': 'Pe_698ad269e7883',
      'provider': 'cxtravel',
      'destination_key': 'europe',
      'network_details': {'countries': ["Spain", "Belgium", "France", "Germany", "Italy", "Luxembourg", "Netherlands", "Denmark", "Ireland", "Greece", "Portugal", "Austria", "Finland", "Sweden", "Cyprus", "Czech Republic", "Estonia", "Hungary", "Latvia", "Lithuania", "Malta", "Poland", "Slovakia", "Slovenia", "Bulgaria", "Romania", "Croatia", "Iceland", "Liechtenstein", "Norway", "Switzerland", "Turkey", "Kosovo", "Vatican City", "Monaco", "United Kingdom", "Isle of Man", "Saint Martin", "Gibraltar"]},
    });
    expect(package.supportedCountries, hasLength(39));
    expect(package.supportedCountries.map((c) => c.code), containsAll(['XK', 'IM', 'TR', 'CH', 'GI']));
  });

  test('AirHub retains all 43 supplier destinations in Coverage', () {
    final package = MobilePackage.fromJson({
      'id': '220110', 'provider': 'airhub', 'destination_key': 'europe',
      'supported_countries': ['Austria', 'Belgium', 'Bulgaria', 'Croatia', 'Cyprus', 'Czech Republic', 'Denmark', 'Estonia', 'Faroe Islands', 'Finland', 'France', 'French Caribbean', 'French Guiana', 'Germany', 'Gibraltar', 'Greece', 'Guernsey', 'Hungary', 'Iceland', 'Ireland', 'Isle of Man', 'Italy', 'Jersey', 'Latvia', 'Liechtenstein', 'Lithuania', 'Luxembourg', 'Malta', 'Moldova', 'Monaco', 'Netherlands', 'Norway', 'Poland', 'Portugal', 'Reunion', 'Romania', 'Slovak Republic', 'Slovenia', 'Spain', 'Sweden', 'Switzerland', 'Ukraine', 'United Kingdom'],
    });
    final coverage = packageCoverageCountries(package);
    expect(coverage, hasLength(43));
    expect(coverage.keys, containsAll(['FO', 'GG', 'JE', 'SK', 'FRENCH-CARIBBEAN']));
    expect(coverage.keys, isNot(contains('TR')));
    expect(coverage.keys, isNot(contains('GP')));
  });

  test('CTExcel preserves 36 and 37 destinations without adding Switzerland', () {
    final names = ['Austria', 'Belgium', 'Bulgaria', 'Croatia', 'Cyprus', 'Czech Republic', 'Denmark', 'Estonia', 'Finland', 'France', 'Germany', 'Gibraltar', 'Greece', 'Hungary', 'Iceland', 'Isle of Man', 'Italy', 'Jersey', 'Latvia', 'Liechtenstein', 'Lithuania', 'Luxembourg', 'Malta', 'the Netherlands', 'Norway', 'Poland', 'Portugal', 'Republic of Ireland', 'Romania', 'San Marino', 'Slovakia', 'Slovenia', 'Spain', 'Sweden', 'United Kingdom', 'Türkiye'];
    for (final withSwiss in [false, true]) {
      final package = MobilePackage.fromJson({
        'id': 'ctexcel-test', 'provider': 'cxtravel', 'destination_key': 'europe',
        'supported_countries': [...names, if (withSwiss) 'Switzerland'],
      });
      final coverage = packageCoverageCountries(package);
      expect(coverage, hasLength(withSwiss ? 37 : 36));
      expect(coverage.keys, containsAll(['NL', 'IE', 'SM', 'JE', 'TR']));
      expect(coverage.containsKey('CH'), withSwiss);
    }
  });

  test('Orange Spain shows exactly EU27', () {
    final package = MobilePackage.fromJson({
      'id': 'Pe_6939307749127', 'provider': 'cxtravel', 'destination_key': 'europe',
      'network_details': {'countries': 'Austria Belgium Bulgaria Cyprus Croatia Czechia Denmark Estonia Finland France Germany Greece Hungary Ireland Italy Latvia Lithuania Luxembourg Malta Netherlands Poland Portugal Romania Slovakia Slovenia Spain Sweden'.split(' ')},
    });
    final coverage = packageCoverageCountries(package);
    expect(coverage, hasLength(27));
    for (final code in ['TR', 'GB', 'CH']) { expect(coverage.containsKey(code), isFalse); }
  });

  test('Orange Spain names are readable without changing product identity or price', () {
    const rows = {
      'Pe_6939307749127': ['Orange-15GbEU80GbES', 'Orange Spain 80 GB + 15 GB EU'],
      'Pe_693930774c083': ['Orange-22GbEU260GbES', 'Orange Spain 260 GB + 22 GB EU'],
      'Pe_693930774d206': ['Orange-30GbEU350GbES', 'Orange Spain 350 GB + 30 GB EU'],
    };
    for (final e in rows.entries) {
      final package = MobilePackage.fromJson({
        'id': e.key, 'name': e.value.first, 'provider': 'cxtravel',
        'price': 19.5, 'currency': 'EUR', 'data_gb': 15,
        'validity_days': 27, 'supported_countries': ['Spain', 'France'],
      });
      expect(package.name, e.value.last);
      expect(package.id, e.key);
      expect(package.price, 19.5);
      expect(package.currency, 'EUR');
      expect(package.dataGb, 15);
      expect(package.validityDays, 27);
      expect(package.supportedCountries, hasLength(2));
    }
  });

  test('Llamaya regional plan uses Europe rather than first coverage country', () {
    final package = MobilePackage.fromJson({
      'id': 'LYCA-ESIM-50', 'provider': 'activationsim',
      'operator_id': 'llamaya', 'name': 'Travel 30',
      'data_gb': 50, 'validity_days': 28, 'price': 12.30,
      'supported_countries': ['Austria', 'Belgium', 'Spain'],
      'description': 'Includes minutes to GB nac, RLAH+UK+Suiza y 50Gb',
    });
    expect(package.destination, 'Europe');
    expect(package.destinationKey, 'europe');
    expect(package.countryCode, 'EU');
    expect(package.supportedCountries.map((c) => c.code), ['AT', 'BE', 'ES']);
    expect(package.price, 12.30);
    expect(package.description, contains('50 GB'));
  });

  test('KPN eSIM and SIM use KPN Europe, Europe C uses Pluscell Lite', () {
    for (final sku in ['WM-e-EU-B-T5-30D', 'WM-EU-B-10GB-7D']) {
      final p = MobilePackage.fromJson({'provider':'worldmove','id':sku,'operator_id':'worldmove'});
      expect(p.operatorKey, 'kpn');
      expect(p.destinationKey, 'europe');
    }
    final lite = MobilePackage.fromJson({'provider':'worldmove','id':'WM-e-EU-C-T5-30D','operator_id':'caucasus','destination_key':'caucasus','catalog_preview':true,'price':5});
    expect(lite.operatorKey, 'pluscell-lite');
    expect(lite.destinationKey, 'balkans');
    expect(lite.canPurchase, isFalse);
    expect(isMobileCaucasusSku('594d53549960404f9d4b7731fed8785f'), isTrue);
    expect(isMobileCaucasusSku('WM-e-EU-C-T5-30D'), isFalse);
  });

}
