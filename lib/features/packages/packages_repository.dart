import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/cache/timed_cache.dart';
import '../../core/storage/token_storage.dart';
import 'package_catalog.dart';
import 'masorange_catalog.dart';
import 'airhub_catalog.dart';

class PackagesRepository {
  PackagesRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  static final Map<String, TimedCache<PackageCatalog>> _caches = {};
  static final ValueNotifier<int> catalogRevision = ValueNotifier<int>(0);
  final ApiClient _apiClient;
  bool lastFetchUsedStale = false;
  bool lastFetchIncomplete = false;
  bool lastPricingIncomplete = false;

  Future<PackageCatalog> fetchPackages({
    String? search,
    String? destination,
    String? packageType,
    int limit = 250,
    bool forceRefresh = false,
    bool forCatalogControls = false,
  }) async {
    lastFetchUsedStale = false;
    lastFetchIncomplete = false;
    lastPricingIncomplete = false;
    final profile = await TokenStorage().readProfile();
    final role = (profile?['role']?.toString() ?? '').trim().toLowerCase();
    final account = profile?['id'] ?? profile?['user_id'] ?? profile?['email'];
    final normalizedSearch = search?.trim() ?? '';
    final normalizedDestination = destination?.trim() ?? '';
    final normalizedType = packageType?.trim() ?? '';
    final cacheKey = [
      role,
      account?.toString() ?? '',
      normalizedSearch.toLowerCase(),
      normalizedDestination.toLowerCase(),
      normalizedType.toLowerCase(),
      limit.toString(),
      forCatalogControls.toString(),
    ].join('|');

    final cache = account == null ? TimedCache<PackageCatalog>(ttl: const Duration(minutes: 3)) : _caches.putIfAbsent(
      cacheKey,
      () => TimedCache<PackageCatalog>(ttl: const Duration(minutes: 3)),
    );
    if (!forceRefresh) {
      final cached = cache.value;
      if (cached != null) return cached;
    }

    try {
      final packages = <MobilePackage>[];
      final externalPackages = <MobilePackage>[];
      final seenIds = <String>{};
      var offset = 0;
      var hasMore = true;
      var pageCount = 0;

      final partnerCatalogsFuture = _fetchPartnerCatalogs(role);
      final externalCatalogsFuture = Future.wait<PackageCatalog>([
        _fetchWorldmoveCatalog(),
        _fetchManualCatalog(),
        _fetchFirstProviderSource(
          ApiEndpoints.flexnetCatalogSources,
          provider: 'flexnet',
          displayProvider: 'Orange Big Data',
        ),
        _fetchFirstProviderSource(
          ApiEndpoints.tgtCatalogSources,
          provider: 'tgt',
          displayProvider: 'Orange Balkans',
        ),
      ]);

      while (hasMore && pageCount < 20) {
        final page = await _apiClient.get<PackageCatalog>(
          ApiEndpoints.mobilePackages,
          queryParameters: {'limit': limit, 'offset': offset},
          parser: PackageCatalog.fromResponse,
        );

        for (final package in page.packages) {
          // TGT catalog has a dedicated backend-authoritative endpoint.
          // Ignore stale or duplicated TGT rows from the unified endpoint.
          if (package.provider.toLowerCase() == 'airhub' || _isTgtProvider(package) ||
              _isHiddenProvider(package) ||
              !_providerPackageAllowed(package)) {
            continue;
          }
          final dedupeKey = package.id.isEmpty
              ? '${package.provider}|${package.name}|${package.destination}|${package.price}'
              : _key(package);
          if (seenIds.add(dedupeKey)) {
            packages.add(package);
          }
        }

        hasMore = page.hasMore;
        if (!hasMore || page.packages.isEmpty) break;

        offset += page.packages.length;
        pageCount++;
      }

      final partnerCatalogs = await partnerCatalogsFuture;
      final externalCatalogs = await externalCatalogsFuture;
      if (kDebugMode) {
        for (var i = 0; i < partnerCatalogs.length; i++) {
          final rows = partnerCatalogs[i].packages;
          debugPrint('[catalog] partner source $i: ${rows.length} rows');
          for (final p in rows) {
            debugPrint('[catalog] partner: ${p.provider} | ${p.id} | ${p.operatorKey} | ${p.packageType}');
          }
        }
        for (final p in externalCatalogs.expand((catalog) => catalog.packages)) {
          debugPrint('[catalog] external: ${p.provider} | ${p.id} | ${p.operatorKey}');
        }
      }
      // Prefer account-priced partner DTOs over legacy curated rows.
      for (final catalog in partnerCatalogs) {
        for (final package in catalog.packages) {
          if (!_providerPackageAllowed(package)) continue;
          packages.removeWhere((item) => _key(item) == _key(package));
          seenIds.add(_key(package));
          packages.add(package);
        }
      }
      for (final catalog in externalCatalogs) {
        for (final package in catalog.packages) {
          if (_isHiddenProvider(package) || !_providerPackageAllowed(package)) {
            continue;
          }
          final key = _key(package);
          if (seenIds.add(key)) externalPackages.add(package);
        }
      }

      packages.addAll(await _applyCentralPricing(externalPackages));

      final governance = <String, Map<String, dynamic>>{};
      if (role == 'reseller' || role == 'dealer') {
        final rules = await _apiClient.get<List<dynamic>>(
          '/api/v1/catalog-governance/effective/',
          parser: (raw) {
            if (raw is! Map || raw['success'] != true || raw['rules'] is! List) {
              throw const FormatException('Catalog governance unavailable');
            }
            return raw['rules'] as List;
          },
        );
        for (final row in rules) {
          if (row is! Map || row['package_id'] is! String) {
            throw const FormatException('Invalid catalog governance rule');
          }
          final id = row['package_id'] as String;
          if (governance.containsKey(id)) {
            throw const FormatException('Duplicate catalog governance rule');
          }
          governance[id] = Map<String, dynamic>.from(row);
        }
      }
      final term = normalizedSearch.toLowerCase();
      final filtered =
          packages.where((package) {
            if (_isHiddenProvider(package) ||
                !_providerPackageAllowed(package)) {
              return false;
            }
            final rule = governance[package.id];
            if (!forCatalogControls && (rule?['hidden'] == true || rule?['available'] == false)) return false;
            if (normalizedDestination.isNotEmpty &&
                package.destinationKey.toLowerCase() !=
                    normalizedDestination.toLowerCase()) {
              return false;
            }
            if (normalizedType.isNotEmpty &&
                package.packageType.toLowerCase() !=
                    normalizedType.toLowerCase()) {
              return false;
            }
            if (term.isNotEmpty &&
                ![
                  package.name,
                  package.destination,
                  package.displayProvider,
                  package.provider,
                  package.id,
                  package.dataLabel,
                  package.validityLabel,
                ].any((value) => value.toLowerCase().contains(term))) {
              return false;
            }
            return true;
          }).toList()..sort((a, b) {
            final aTurkey = a.operatorKey == 'turkey';
            final bTurkey = b.operatorKey == 'turkey';
            if (aTurkey != bTurkey) return aTurkey ? -1 : 1;

            final aFeatured = governance[a.id]?['featured'] == true || governance[a.id]?['recommended'] == true;
            final bFeatured = governance[b.id]?['featured'] == true || governance[b.id]?['recommended'] == true;
            if (!forCatalogControls && aFeatured != bFeatured) return aFeatured ? -1 : 1;
            final priceCompare = a.price.compareTo(b.price);
            if (priceCompare != 0) return priceCompare;

            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });

      if (kDebugMode) {
        debugPrint('[catalog] role=$role, merged=${packages.length}, visible=${filtered.length}, incomplete=$lastFetchIncomplete');
        for (final p in packages) {
          final rule = governance[p.id];
          if (rule?['hidden'] == true || rule?['available'] == false) {
            debugPrint('[catalog] governance excluded: ${p.provider} | ${p.id}');
          }
        }
      }
      final catalog = PackageCatalog(packages: filtered, hasMore: hasMore);
      if (!lastFetchIncomplete && !lastPricingIncomplete) cache.set(catalog);
      return catalog;
    } catch (_) {
      final stale = cache.staleValue;
      if (stale != null && role != 'reseller' && role != 'dealer') {
        lastFetchUsedStale = true;
        return stale;
      }
      rethrow;
    }
  }

  void invalidateCache() {
    for (final cache in _caches.values) {
      cache.clear();
    }
    _caches.clear();
    catalogRevision.value++;
  }

  Future<PackageCatalog> _fetchWorldmoveCatalog() async {
    try {
      return await _apiClient.get<PackageCatalog>(
        ApiEndpoints.mobileWorldmovePackages,
        queryParameters: const {'scope': 'all', 'daily_topup_preview': '1', 'turkey_premium_preview': '1'},
        parser: PackageCatalog.fromWorldmoveResponse,
      );
    } catch (_) {
      return const PackageCatalog(packages: [], hasMore: false);
    }
  }

  Future<PackageCatalog> _fetchManualCatalog() async {
    try {
      return await _apiClient.get<PackageCatalog>(
        ApiEndpoints.manualCatalogProducts,
        parser: PackageCatalog.fromManualResponse,
      );
    } catch (_) {
      return const PackageCatalog(packages: [], hasMore: false);
    }
  }

  Future<List<MobilePackage>> _applyCentralPricing(
    List<MobilePackage> packages,
  ) async {
    if (packages.isEmpty) return const [];
    const batchSize = 250;
    final batches = <List<MobilePackage>>[];
    for (var start = 0; start < packages.length; start += batchSize) {
      final end = start + batchSize < packages.length
          ? start + batchSize
          : packages.length;
      batches.add(packages.sublist(start, end));
    }

    final pricedBatches = await Future.wait(batches.map(_priceBatch));
    return pricedBatches.expand((batch) => batch).toList(growable: false);
  }

  Future<List<MobilePackage>> _priceBatch(List<MobilePackage> batch) async {
    try {
      final pricedBatch = await _apiClient.post<List<MobilePackage>>(
        ApiEndpoints.pricingBatchPreview,
        data: {
          'items': batch
              .map(
                (package) => {
                  'provider': package.provider,
                  'package_id': package.id,
                  'provider_price': package.price,
                  'country': package.destination,
                  'region': package.destinationKey,
                  'currency': package.currency,
                  'sim_type': package.packageType,
                },
              )
              .toList(),
        },
        parser: (response) {
          final root = Map<String, dynamic>.from(response as Map);
          final rows = root['data'];
          if (rows is! List || rows.length != batch.length) {
            throw const FormatException('Incomplete central pricing response');
          }
          final priced = <MobilePackage>[];
          for (
            var index = 0;
            index < rows.length && index < batch.length;
            index++
          ) {
            final row = rows[index];
            final item = batch[index];
            if (row is! Map ||
                row['package_id']?.toString() != item.id ||
                row['provider']?.toString() != item.provider ||
                row['sim_type']?.toString() != item.packageType) {
              lastPricingIncomplete = true;
              continue;
            }
            final pricing = row['pricing'];
            if (pricing is! Map || pricing['is_price_visible'] is! bool) {
              lastPricingIncomplete = true;
              continue;
            }
            if (pricing['is_price_visible'] != true) continue;
            final price = double.tryParse('${pricing['charge_amount']}');
            final currency = pricing['currency']?.toString().trim().toUpperCase();
            if (price == null || !price.isFinite || price <= 0 ||
                currency != item.currency.toUpperCase()) {
              lastPricingIncomplete = true;
              continue;
            }
            priced.add(item.withPrice(price));
          }
          return priced;
        },
      );
      final pricedById = <String, MobilePackage>{
        for (final item in pricedBatch) _key(item): item,
      };
      // Keep unpriced packages visible, but zero their customer price so the
      // UI renders Contact Admin instead of leaking provider cost.
      return batch
          .map((item) => pricedById[_key(item)] ?? item.withPrice(0))
          .toList(growable: false);
    } catch (_) {
      lastPricingIncomplete = true;
      return batch.map((item) => item.withPrice(0)).toList(growable: false);
    }
  }

  Future<PackageCatalog> _fetchFirstProviderSource(
    List<String> paths, {
    required String provider,
    required String displayProvider,
  }) async {
    for (final path in paths) {
      try {
        final catalog = await _apiClient.get<PackageCatalog>(
          path,
          parser: (response) => PackageCatalog.fromProviderResponse(
            response,
            provider: provider,
            displayProvider: displayProvider,
          ),
        );
        if (catalog.packages.isNotEmpty) return catalog;
      } catch (_) {}
    }
    return const PackageCatalog(packages: [], hasMore: false);
  }

  String _key(MobilePackage package) =>
      '${package.provider}|${package.id}|${package.packageType}';

  Future<List<PackageCatalog>> _fetchPartnerCatalogs(String role) async {
    if (role != 'reseller' && role != 'dealer') return const [];
    return Future.wait([
      _fetchMasOrangePreviews(),
      _fetchAirhubCatalog(),
      _fetchCxtravelPhysical(),
      _fetchPartner('/api/v1/tsim/combined-catalog/', 'tsim', 'Pluscell'),
      _fetchPartner('/api/v1/tsim/physical-ota-catalog/', 'tsim', 'Pluscell',
          physicalOta: true),
      _fetchPartner('/api/v1/activationsim/sales/packages/', 'activationsim', 'Llamaya'),
      _fetchPartner('/api/v1/activationsim/sales/movistar/catalog-preview/',
          'activationsim', 'Movistar', movistar: true),
      _fetchPartner(role == 'dealer'
          ? '/api/v1/cxtravel/dealer-catalog-preview/'
          : '/api/v1/cxtravel/reseller-pricing-catalog/',
          'cxtravel', 'Travel plans', cxtravel: true),
    ]);
  }

  Future<PackageCatalog> _fetchCxtravelPhysical() async {
    try {
      return await _apiClient.get<PackageCatalog>(
        '/api/v1/cxtravel/physical-sim/readiness/',
        queryParameters: const {'catalog_preview': '1'},
        parser: (response) {
          final root = response as Map;
          final rows = root['packages'];
          if (rows is! List) throw const FormatException('Invalid physical catalog');
          const skus = {'Ps_6afbfc0892b9a': 25, 'Ps_6afbfc089461c': 50, 'Ps_6afbfc089611c': 80};
          final plans = <MobilePackage>[];
          for (final row in rows.whereType<Map>()) {
            final id = row['package_id'];
            if (!skus.containsKey(id) || row['allowance_gb'] != skus[id] ||
                row['duration_days'] != 27) {
              continue;
            }
            final price = double.tryParse('${row['price_eur']}');
            final visible = row['pricing_configured'] == true &&
                price != null && price.isFinite && price > 0;
            plans.add(MobilePackage.fromJson({
              'id': id, 'provider': 'cxtravel', 'operator_id': 'llamaya',
              'display_brand': 'Llamaya', 'name': 'Llamaya ${skus[id]} GB 27 Days',
              'package_type': 'simcard', 'data_gb': skus[id], 'validity_days': 27,
              'destination_key': 'europe', 'destination': 'Europe',
              'supported_countries': row['supported_countries'],
              'countries': row['countries'],
              'coverage_countries': row['coverage_countries'],
              'coverage': row['coverage'],
              'network_details': row['network_details'],
              'raw': row['raw'],
              'currency': 'EUR', 'price': visible ? price : 0,
              'is_price_visible': visible,
              // Allows entry to verification screen, not authorization to charge.
              'purchase_enabled': visible,
            }));
          }
          return PackageCatalog(packages: plans, hasMore: false);
        },
      );
    } catch (_) {
      lastFetchIncomplete = true;
      return const PackageCatalog(packages: [], hasMore: false);
    }
  }

  Future<PackageCatalog> _fetchAirhubCatalog() async {
    try {
      return await _apiClient.get<PackageCatalog>(
        '/api/v1/mobile/b2b/airhub/vodafone-europe/packages/',
        parser: parseAirhubCatalog,
      );
    } catch (_) {
      lastFetchIncomplete = true;
      return const PackageCatalog(packages: [], hasMore: false);
    }
  }

  Future<PackageCatalog> _fetchMasOrangePreviews() async {
    const offers = MasOrangeOffer.offers;
    try {
      return await _apiClient.post<PackageCatalog>(
        ApiEndpoints.pricingBatchPreview,
        data: {'items': offers.map((offer) => offer.quoteItem).toList()},
        parser: (response) {
          final root = response as Map;
          final rows = root['data'];
          if (rows is! List || rows.length != offers.length) {
            throw const FormatException('Incomplete MasOrange quote');
          }
          final packages = <MobilePackage>[];
          for (var i = 0; i < offers.length; i++) {
            final row = rows[i];
            final pricing = row is Map ? row['pricing'] : null;
            if (pricing is! Map) {
              throw const FormatException('Invalid MasOrange quote');
            }
            final package = offers[i].fromPricing(pricing);
            if (package != null) packages.add(package);
          }
          return PackageCatalog(packages: packages, hasMore: false);
        },
      );
    } catch (_) {
      // No quote means visibility and price are unknown; do not invent cards
      // or surface supplier costs.
      lastFetchIncomplete = true;
      return const PackageCatalog(packages: [], hasMore: false);
    }
  }

  Future<PackageCatalog> _fetchPartner(String path, String provider, String label,
      {bool physicalOta = false, bool movistar = false, bool cxtravel = false}) async {
    try {
      return await _apiClient.get<PackageCatalog>(path,
        parser: (response) => PackageCatalog.fromPartnerResponse(response,
          provider: provider, displayProvider: label,
          physicalOta: physicalOta, movistar: movistar, cxtravel: cxtravel));
    } catch (error) {
      if (kDebugMode) debugPrint('[catalog] partner failure: $provider $path (${error.runtimeType})');
      lastFetchIncomplete = true;
      return const PackageCatalog(packages: [], hasMore: false);
    }
  }

  bool _isTgtProvider(MobilePackage package) {
    final provider = package.provider.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return provider == 'tgt';
  }

  bool _isHiddenProvider(MobilePackage package) {
    final provider = package.provider.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    final display = package.displayProvider.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return provider == 'esimcard' || display == 'esimcard';
  }

  bool _providerPackageAllowed(MobilePackage package) {
    // Provider-specific allow/block rules are enforced by the backend.
    // Keeping a second hard-coded TGT list here made valid live products
    // disappear whenever the provider catalog changed.
    return package.id.isNotEmpty;
  }
}
