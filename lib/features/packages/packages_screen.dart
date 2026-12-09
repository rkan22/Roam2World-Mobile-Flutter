import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../orders/orders_repository.dart';
import '../../shared/formatters/order_package_name_formatter.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/routing/app_role.dart';
import '../auth/auth_repository.dart';
import '../../core/notifications/push_notification_service.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/currency/currency_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/package_destination_visual.dart';
import '../../shared/widgets/content_state.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';
import '../../shared/widgets/currency_switcher_button.dart';
import 'package_catalog.dart';
import 'operator_cover_assets.dart';
import 'packages_repository.dart';
import 'widgets/catalog_filter_sheet.dart';

class PackagesScreen extends StatefulWidget {
  const PackagesScreen({super.key});

  @override
  State<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends State<PackagesScreen> {
  final _repository = PackagesRepository();
  final _searchController = TextEditingController();
  static const _knownOperators = [
    ('All Operators', ''),
    ('Vodafone', 'vodafone'),
    ('Orange Europe', 'worldmove'),
    ('Orange World', 'orange-world'),
    ('KPN Europe', 'kpn'),
    ('T.T Turkey', 'turkey'),
    ('Orange Big Data', 'flexnet'),
    ('Orange Balkans', 'orange-balkans'),
    ('Manual Fulfillment', 'manual'),
  ];

  List<(String, String)> get _operators {
    final labels = <String, String>{
      for (final entry in _knownOperators) entry.$2: entry.$1,
    };
    for (final package in _packages) {
      if (package.operatorKey.isNotEmpty) {
        labels.putIfAbsent(package.operatorKey, () => _publicOperator(package));
      }
    }
    return [
      ('All Operators', ''),
      for (final entry in labels.entries)
        if (entry.key.isNotEmpty &&
            (_packages.any((p) => p.operatorKey == entry.key) ||
                entry.key == _filters.operatorKey))
          (entry.value, entry.key),
    ];
  }

  static String _publicOperator(MobilePackage package) {
    final key = package.operatorKey;
    final label = package.displayProvider.trim();
    if (const [
      'balcell-lite',
      'balcell_lite',
      'pluscell-lite',
      'pluscell_lite',
    ].contains(key))
      return 'Pluscell Lite';
    if (key == 'tsim' || key == 'pluscell' || key == 'balcell')
      return 'Pluscell';
    if (key == 'tsim-turkiye') return 'Türk Telekom';
    if (key == 'caucasus') return 'Caucasus Mountains';
    if (key == 'ee') return 'EE';
    if (key == 'activationsim' || key == 'llamaya') return 'Llamaya';
    if (key == 'masorange' || key == 'tiekom') return 'MasOrange';
    if (key == 'movistar') return 'Movistar';
    if (key == 'ctexcel') return 'CTExcel';
    if (label.isNotEmpty &&
        !const [
          'worldmove',
          'tsim',
          'cxtravel',
          'activationsim',
          'airhub',
          'tgt',
        ].contains(label.toLowerCase())) {
      return label;
    }
    return 'Travel plans';
  }

  String _sort = 'popular';
  Map<String, int> _recentSales = {};
  bool _salesReady = false;
  bool _salesLoading = false;

  String _salesKey(MobilePackage p) =>
      '${p.provider.toLowerCase()}|${p.id}|${p.packageType}';

  Future<void> _loadRecentSales() async {
    if (_salesLoading || _salesReady) return;
    _salesLoading = true;
    try {
      final history = await OrdersRepository().fetchOrders();
      final counts = <String, int>{};
      final seen = <String>{};
      final cutoff = DateTime.now().subtract(const Duration(days: 30));
      for (final order in history.orders) {
        if (order.status.toLowerCase() != 'completed' ||
            order.createdAt == null ||
            order.createdAt!.isBefore(cutoff) ||
            order.provider.isEmpty)
          continue;
        final identity = '${order.provider}|${order.id}|${order.orderNumber}';
        if (order.id <= 0 || !seen.add(identity)) continue;
        final candidates = _packages
            .where(
              (p) =>
                  p.provider.toLowerCase() == order.provider.toLowerCase() &&
                  (p.packageType == 'simcard') == order.isPhysical &&
                  simplifyOrderPackageName(p.name).toLowerCase() ==
                      order.packageName.toLowerCase(),
            )
            .toList();
        if (candidates.length != 1) continue;
        final key = _salesKey(candidates.single);
        counts[key] = (counts[key] ?? 0) + 1;
      }
      if (mounted)
        setState(() {
          _recentSales = counts;
          _salesReady = true;
        });
    } catch (_) {
      // Never label an unverified catalog ranking as actual sales.
    } finally {
      _salesLoading = false;
    }
  }

  static bool _isDaily(MobilePackage p) =>
      p.worldmoveDailyDays != null ||
      RegExp(
        r'10MAX|(?:/|per\s+)day|daily',
        caseSensitive: false,
      ).hasMatch('${p.id} ${p.name} ${p.dataLabel}');

  AppRole _role = AppRole.unknown;
  Timer? _searchTimer;
  List<MobilePackage> _packages = const [];
  CatalogFilterSelection _filters = const CatalogFilterSelection();
  bool _loading = true;
  bool _showingStaleData = false;
  bool _catalogIncomplete = false;
  bool _pricingIncomplete = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRole();
    PushNotificationService.instance.refreshUnreadCount();
    PackagesRepository.catalogRevision.addListener(_onCatalogInvalidated);
    CurrencyController.instance.addListener(_onCurrencyChanged);
    CurrencyController.instance.initialize();
    _load();
  }

  Future<void> _loadRole() async {
    try {
      final profile = await AuthRepository().readStoredProfile();
      if (mounted) setState(() => _role = parseAppRole(profile?.role));
    } catch (_) {}
  }

  void _onCatalogInvalidated() {
    if (mounted) _load(forceRefresh: true);
  }

  void _onCurrencyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _catalogScroll.dispose();
    PackagesRepository.catalogRevision.removeListener(_onCatalogInvalidated);
    CurrencyController.instance.removeListener(_onCurrencyChanged);
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = _packages.isEmpty;
      _error = null;
    });
    try {
      final catalog = await _repository.fetchPackages(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _packages = catalog.packages.where(_showCatalogPackage).toList();
        _showingStaleData = _repository.lastFetchUsedStale;
        _catalogIncomplete = _repository.lastFetchIncomplete;
        _pricingIncomplete = _repository.lastPricingIncomplete;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Packages could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<MobilePackage> get _visiblePackages => _matchingPackages();

  List<MobilePackage> _matchingPackages({bool ignoreRegionalOperator = false}) {
    final term = _searchController.text.trim().toLowerCase();
    final result = _packages.where((item) {
      if (!ignoreRegionalOperator &&
          _regionalOperator.isNotEmpty &&
          _catalogOperatorKey(item) != _regionalOperator)
        return false;
      if (_filters.planKind == 'daily' && !_isDaily(item)) return false;
      if (_filters.planKind == 'data' && _isDaily(item)) return false;
      if (_filters.operatorKey.isNotEmpty &&
          item.operatorKey != _filters.operatorKey) {
        return false;
      }
      if (_filters.packageType.isNotEmpty &&
          item.packageType.toLowerCase() != _filters.packageType) {
        return false;
      }
      if (_filters.countryCode.isNotEmpty &&
          !_matchesDestination(item, _filters.countryCode))
        return false;
      if (!matchesValidityRange(item.validityDays, _filters.validityRange)) {
        return false;
      }
      if (!matchesDataRange(item.dataGb, _filters.dataRange)) {
        return false;
      }
      if (term.isNotEmpty &&
          ![
            item.name,
            item.destination,
            item.displayProvider,
            item.provider,
            item.id,
            item.dataLabel,
            item.validityLabel,
          ].any((value) => value.toLowerCase().contains(term))) {
        return false;
      }
      return true;
    }).toList();
    if (_sort == 'popular') {
      if (_recentSales.isNotEmpty) {
        result.sort((a, b) {
          final sales = (_recentSales[_salesKey(b)] ?? 0).compareTo(
            _recentSales[_salesKey(a)] ?? 0,
          );
          return sales != 0
              ? sales
              : (b.isFeatured ? 1 : 0).compareTo(a.isFeatured ? 1 : 0);
        });
        return result;
      }
      final featured = result.where((p) => p.isFeatured).toList();
      return [...featured, ...result.where((p) => !p.isFeatured)];
    }
    if (_sort == 'data') {
      result.sort((a, b) => (b.dataGb ?? 0).compareTo(a.dataGb ?? 0));
    } else if (_sort == 'duration') {
      result.sort(
        (a, b) => (b.validityDays ?? 0).compareTo(a.validityDays ?? 0),
      );
    }
    return result;
  }

  void _onSearchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() {});
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _regionalOperator = '';
      _filters = const CatalogFilterSelection();
      _sort = 'popular';
    });
  }

  static const _destinationsList = [
    ('REG-EU', 'Europe', 'EU', 'europe'),
    ('REG-BALKANS', 'Europe & Balkans', 'EU', 'balkans'),
    ('REG-WORLD', 'World', '', 'global'),
    ('REG-TR', 'Türkiye', 'TR', 'turkey'),
    ('REG-CAUCASUS', 'Caucasus', '', 'caucasus'),
    ('REG-ASIA', 'Asia', '', 'asia'),
    ('REG-US', 'USA', 'US', 'usa'),
  ];

  static const _orangeSpainSkus = {
    'PE_693930774D206',
    'PE_693930774C083',
    'PE_6939307749127',
  };

  static bool _showCatalogPackage(MobilePackage p) {
    final provider = p.provider.trim().toLowerCase();
    if (provider == 'tgt') return false;
    if (provider != 'cxtravel') return true;
    final text = '${p.operatorKey} ${p.displayProvider} ${p.name}'
        .toLowerCase();
    return !text.contains('orange') ||
        _orangeSpainSkus.contains(p.id.toUpperCase()) ||
        text.contains('orange-es') ||
        text.contains('orange spain');
  }

  static bool _matchesDestination(MobilePackage p, String code) {
    final key = p.destinationKey.toLowerCase().trim();
    final label = '${p.destination} ${p.name} ${p.displayProvider}'
        .toLowerCase();
    final country = p.countryCode.toUpperCase();
    final operator = _catalogOperatorKey(p);
    final sku = p.id.toUpperCase();
    final provider = p.provider.toLowerCase();
    final global =
        key == 'global' ||
        key == 'world' ||
        RegExp(r'\b(global|worldwide|world)\b').hasMatch(label);
    final caucasus =
        key.contains('caucas') ||
        operator == 'caucasus' ||
        label.contains('caucas');
    final turkey =
        key == 'turkey' ||
        key == 'turkiye' ||
        sku.startsWith('WM-TR-') ||
        sku.startsWith('WM-E-TR-') ||
        (country == 'TR' && p.supportedCountries.length <= 1);
    switch (code) {
      case 'REG-EU':
        // Explicit commercial catalog groups, independent of fallback region labels.
        return const {
              'llamaya',
              'worldmove',
              'orange-spain',
              'vodafone',
              'masorange',
              'ctexcel',
              'o2',
              'lebara',
            }.contains(operator) &&
            (operator != 'worldmove' ||
                (provider == 'worldmove' && sku.startsWith('WM-E-J1-O-')));
      case 'REG-WORLD':
        return provider == 'worldmove' && sku.startsWith('WM-E-J1-WLD-O-');
      case 'REG-TR':
        return turkey &&
            const {'catalog-turkcell', 'tsim-turkiye'}.contains(operator);
      case 'REG-BALKANS':
        return !global &&
            !turkey &&
            !caucasus &&
            const {'pluscell', 'pluscell-lite'}.contains(operator);
      case 'REG-CAUCASUS':
        return caucasus && (provider == 'tsim' || operator == 'caucasus');
      case 'REG-ASIA':
        return operator == 'movistar' && sku.startsWith('MOVISTAR-UNL-ASIA-');
      case 'REG-US':
        return operator == 'movistar' &&
            sku.startsWith('MOVISTAR-UNL-AMERICA-PLUS-');
      default:
        return (code == 'EU' && _matchesDestination(p, 'REG-EU')) ||
            (code == 'TR' && _matchesDestination(p, 'REG-TR')) ||
            country == code.toUpperCase() ||
            p.supportedCountries.any(
              (c) => c.code.toUpperCase() == code.toUpperCase(),
            );
    }
  }

  List<PackageCountry> get _countryOptions {
    final countries = <String, PackageCountry>{
      for (final region in _destinationsList)
        region.$1: PackageCountry(name: region.$2, code: region.$1),
    };

    for (final package in _packages) {
      final code = package.destinationKey == 'europe'
          ? 'EU'
          : package.destinationKey == 'turkey'
          ? 'TR'
          : package.countryCode.toUpperCase();
      if (code.isNotEmpty) {
        countries.putIfAbsent(
          code,
          () => PackageCountry(name: package.destination, code: code),
        );
      }
      for (final country in package.supportedCountries) {
        final code = country.code.trim().toUpperCase();
        if (code.isEmpty) continue;
        countries.putIfAbsent(
          code,
          () => PackageCountry(
            name: country.name.trim().isEmpty ? code : country.name,
            code: code,
          ),
        );
      }
    }

    final result = countries.values.toList();
    result.sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  String get _selectedOperatorLabel {
    for (final item in _operators) {
      if (item.$2 == _filters.operatorKey) return item.$1;
    }
    return _filters.operatorKey;
  }

  String get _selectedCountryLabel {
    for (final country in _countryOptions) {
      if (country.code == _filters.countryCode) return country.name;
    }
    return _filters.countryCode;
  }

  Future<void> _showCatalogFilters() async {
    final selected = await showCatalogFilterSheet(
      context,
      initialSelection: _filters,
      operators: _operators,
      countries: _countryOptions,
    );

    if (!mounted || selected == null) return;
    setState(() {
      _regionalOperator = '';
      _filters = selected;
    });
    if (_filters.countryCode.isNotEmpty) unawaited(_loadRecentSales());
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visiblePackages;
    final regionPlans = _matchingPackages(ignoreRegionalOperator: true);
    if (_filters.countryCode.isNotEmpty)
      return _regionScreen(visible, regionPlans);
    return Scaffold(
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 1),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
              child: _brandHeader(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _load(forceRefresh: true),
                child: ListView(
                  controller: _catalogScroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: WorkspaceLayout.pagePadding(
                    context,
                    top: 12,
                    bottom: 20,
                  ),
                  children: [
                    if (_pricingIncomplete) _pricingWarning(),
                    if (_catalogIncomplete) ...[
                      const Text(
                        'Some catalog sources are temporarily unavailable. Pull to refresh.',
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_showingStaleData) ...[
                      const _StaleDataBanner(),
                      const SizedBox(height: 14),
                    ],
                    _catalogTitle(),
                    const SizedBox(height: 12),
                    CatalogFilterToolbar(
                      searchController: _searchController,
                      selection: _filters.copyWith(packageType: ''),
                      operatorLabel: _selectedOperatorLabel,
                      countryLabel: _selectedCountryLabel,
                      onSearchChanged: _onSearchChanged,
                      onFiltersPressed: _showCatalogFilters,
                      onClearAll: _clearFilters,
                    ),
                    const SizedBox(height: 12),
                    _typeSelector(),
                    const SizedBox(height: 16),
                    _destinations(),
                    if (_loading)
                      const ContentLoadingState(
                        label: 'Loading destinations...',
                      )
                    else if (_error != null && _packages.isEmpty)
                      ContentErrorState(
                        message: _error!,
                        onRetry: () => _load(forceRefresh: true),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pricingWarning() => Row(
    children: [
      const Expanded(child: Text('Some prices could not be verified.')),
      TextButton(
        onPressed: () => _load(forceRefresh: true),
        child: const Text('Retry'),
      ),
    ],
  );

  Widget _regionScreen(
    List<MobilePackage> visible,
    List<MobilePackage> regionPlans,
  ) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF0C1422) : Colors.white;
    final region = _destinationsList
        .where((r) => r.$1 == _filters.countryCode)
        .firstOrNull;
    final image = region?.$4 ?? 'global';
    final label = _selectedCountryLabel;
    final fx = CurrencyController.instance;
    final prices = <double>[];
    for (final p in regionPlans) {
      if (!p.isPriceAvailable) continue;
      final price = fx.conversionOrNull(p.price, fromCurrency: p.currency);
      if (price != null && price.isFinite && price > 0) prices.add(price);
    }
    prices.sort();
    final groups = <String, MobilePackage>{};
    for (final p in regionPlans) {
      groups.putIfAbsent(_catalogOperatorKey(p), () => p);
    }
    final groupedPlans = <String, List<MobilePackage>>{};
    for (final p in visible) {
      groupedPlans.putIfAbsent(_catalogOperatorKey(p), () => []).add(p);
    }
    final ranked =
        _sort == 'popular' &&
        visible.any((p) => (_recentSales[_salesKey(p)] ?? 0) > 0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: surface,
        bottomNavigationBar: const R2WBottomNav(selectedIndex: 1),
        body: RefreshIndicator(
          onRefresh: () async {
            await _load(forceRefresh: true);
            _salesReady = false;
            await _loadRecentSales();
          },
          child: ListView(
            controller: _catalogScroll,
            padding: EdgeInsets.zero,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(
                height: 190 + MediaQuery.paddingOf(context).top,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xFF123550)),
                    Image.asset(
                      'assets/images/products/destination_$image.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x22000000),
                            Colors.transparent,
                            Color(0xB8000814),
                          ],
                          stops: [0, .52, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 4,
                      left: 16,
                      child: Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Back to destinations',
                          color: const Color(0xFF101828),
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => _selectDestination(''),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 25,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'SIM & eSIM plans · ${groups.length} operators · ${regionPlans.length} plans',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                          ),
                          if (prices.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'From ${fx.format(prices.first, fromCurrency: fx.selectedCurrency)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: -1,
                      child: Container(
                        height: 19,
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: WorkspaceLayout.pagePadding(
                  context,
                  top: 4,
                  bottom: 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CatalogFilterToolbar(
                      searchController: _searchController,
                      selection: _filters.copyWith(
                        countryCode: '',
                        packageType: '',
                      ),
                      operatorLabel: _selectedOperatorLabel,
                      countryLabel: label,
                      onSearchChanged: _onSearchChanged,
                      onFiltersPressed: _showCatalogFilters,
                      onClearAll: () {
                        _searchController.clear();
                        setState(() {
                          _filters = CatalogFilterSelection(
                            countryCode: _filters.countryCode,
                          );
                          _regionalOperator = '';
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    _typeSelector(),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Operators',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                '${groupedPlans.length} operators · ${visible.length} plans',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Material(
                          color: theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: .55),
                          borderRadius: BorderRadius.circular(10),
                          child: PopupMenuButton<String>(
                            tooltip: 'Sort plans',
                            initialValue: _sort,
                            onSelected: (value) =>
                                setState(() => _sort = value),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'popular',
                                child: Text(
                                  ranked ? 'Recent sales' : 'Recommended',
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'data',
                                child: Text('Most data'),
                              ),
                              const PopupMenuItem(
                                value: 'duration',
                                child: Text('Longest validity'),
                              ),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.swap_vert_rounded,
                                    size: 17,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    switch (_sort) {
                                      'data' => 'Most data',
                                      'duration' => 'Validity',
                                      _ =>
                                        ranked ? 'Recent sales' : 'Recommended',
                                    },
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_pricingIncomplete) _pricingWarning(),
                    if (_catalogIncomplete || _showingStaleData)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: _StaleDataBanner(),
                      ),
                    const SizedBox(height: 4),
                    if (_loading)
                      const ContentLoadingState(label: 'Loading plans...')
                    else if (visible.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No matching plans'),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 760
                              ? 4
                              : constraints.maxWidth >= 300
                              ? 2
                              : 1;
                          final width =
                              (constraints.maxWidth - (columns - 1) * 10) /
                              columns;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 12,
                            children: [
                              for (final group in groupedPlans.values)
                                SizedBox(
                                  width: width,
                                  child: _operatorPackageCard(group),
                                ),
                            ],
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _operatorAccent(String label) {
    final name = label.toLowerCase();
    if (name.contains('vodafone')) return const Color(0xFFC40016);
    if (name.contains('masorange')) return const Color(0xFFEF7900);
    if (name.contains('orange')) return const Color(0xFFC65300);
    if (name.contains('llamaya')) return const Color(0xFF65308C);
    if (name.contains('kpn') || name.contains('pluscell'))
      return const Color(0xFF237846);
    if (name.contains('movistar')) return const Color(0xFF007EB4);
    return const Color(0xFF14628E);
  }

  Widget _operatorPackageCard(List<MobilePackage> plans) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final label = _catalogOperatorLabel(plans.first);
    final accent = _operatorAccent(label);
    final operatorKey = _catalogOperatorKey(plans.first);
    final coverCode = _filters.countryCode.trim().toUpperCase();
    final coverRegion = switch (coverCode) {
      'REG-EU' || 'EU' => 'europe',
      'REG-BALKANS' || 'BALKANS' || 'EUROPE & BALKANS' => 'balkans',
      'REG-TR' || 'TR' => 'turkey',
      'REG-US' || 'US' || 'USA' => 'usa',
      'REG-ASIA' || 'ASIA' => 'asia',
      'REG-WORLD' => 'global',
      'REG-CAUCASUS' => 'caucasus',
      _ => null,
    };
    final photoCover = coverRegion != null;
    final types = plans
        .map((p) => p.packageType == 'simcard' ? 'SIM' : 'eSIM')
        .toSet()
        .join(' / ');
    final name = label.toLowerCase();
    final countries = <String, String>{};
    for (final p in plans) {
      for (final country in p.supportedCountries) {
        final code = country.code.trim().toUpperCase();
        if (RegExp(r'^[A-Z]{2}$').hasMatch(code))
          countries.putIfAbsent(code, () => country.name);
      }
    }
    // Orange Spain coverage is verified for these three supplier SKUs.
    if (_catalogOperatorKey(plans.first) == 'orange-spain' &&
        plans.every((p) => _orangeSpainSkus.contains(p.id.toUpperCase()))) {
      const verified = {
        'AT': 'Austria',
        'BE': 'Belgium',
        'BG': 'Bulgaria',
        'CY': 'Cyprus',
        'HR': 'Croatia',
        'CZ': 'Czechia',
        'DK': 'Denmark',
        'EE': 'Estonia',
        'FI': 'Finland',
        'FR': 'France',
        'DE': 'Germany',
        'GR': 'Greece',
        'HU': 'Hungary',
        'IE': 'Ireland',
        'IT': 'Italy',
        'LV': 'Latvia',
        'LT': 'Lithuania',
        'LU': 'Luxembourg',
        'MT': 'Malta',
        'NL': 'Netherlands',
        'PL': 'Poland',
        'PT': 'Portugal',
        'RO': 'Romania',
        'SK': 'Slovakia',
        'SI': 'Slovenia',
        'ES': 'Spain',
        'SE': 'Sweden',
      };
      if (countries.isEmpty) countries.addAll(verified);
    }
    const preferred = ['DE', 'FR', 'ES', 'IT', 'GB', 'TR', 'NL', 'CH', 'US'];
    final sortedCodes = countries.keys.toList()
      ..sort((a, b) {
        final ai = preferred.indexOf(a);
        final bi = preferred.indexOf(b);
        final rank = (ai < 0 ? preferred.length : ai).compareTo(
          bi < 0 ? preferred.length : bi,
        );
        return rank != 0 ? rank : a.compareTo(b);
      });
    if (name == 'orange spain' && sortedCodes.remove('ES')) {
      sortedCodes.insert(0, 'ES');
    }
    // Operator cover badges are commercial region markers, not package coverage.
    // Keep the API country list unchanged for the coverage details.
    final coverFlags = switch (operatorKey) {
      'pluscell-lite' => const ['EU', 'TR', 'RS'],
      'pluscell' => const ['EU', 'TR', 'RS', 'BA', 'MK', 'AL'],
      _ => null,
    };
    final flags = coverFlags ?? sortedCodes.take(4).toList();
    const coverFlagNames = {
      'EU': 'Europe',
      'TR': 'Türkiye',
      'RS': 'Serbia',
      'BA': 'Bosnia and Herzegovina',
      'MK': 'North Macedonia',
      'AL': 'Albania',
    };
    final base = name.contains('masorange')
        ? const Color(0xFFF5F5F6)
        : Color.alphaBlend(accent.withValues(alpha: .09), Colors.white);
    final cardBorder = dark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
    return Material(
      clipBehavior: Clip.antiAlias,
      color: dark ? const Color(0xFF142131) : Colors.white,
      elevation: dark ? 2 : 3,
      shadowColor: dark
          ? Colors.black.withValues(alpha: .45)
          : const Color(0xFF64748B).withValues(alpha: .20),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cardBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 96,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        base,
                        base,
                        Color.alphaBlend(accent.withValues(alpha: .23), base),
                      ],
                      stops: const [0, .72, 1],
                    ),
                  ),
                ),
                if (photoCover) ...[
                  Positioned.fill(
                    child: Image.asset(
                      operatorCoverAsset(plans.first, coverRegion!),
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Color(0xFFFDFDFD),
                            Color(0xEFFFFFFF),
                            Color(0x00FFFFFF),
                            Color(0x00FFFFFF),
                          ],
                          stops: [0, .30, .62, 1],
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  Positioned(
                    right: -24,
                    bottom: -42,
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accent.withValues(alpha: .17),
                          width: name.contains('masorange') ? 22 : 13,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -39,
                    bottom: -57,
                    child: Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accent.withValues(alpha: .14),
                          width: 1,
                        ),
                      ),
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.all(7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _CatalogOperatorLogo(
                            operator: label,
                            height: 26,
                          ),
                        ),
                      ),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF18283D),
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '$_selectedCountryLabel · $types',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SizedBox(
                        height: 19,
                        child: Row(
                          children: [
                            for (final code in flags)
                              if (coverFlags != null)
                                Flexible(
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 2),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Tooltip(
                                        message: coverFlagNames[code] ?? code,
                                        child: _CatalogFlag(
                                          code: code,
                                          region: '',
                                          size: 17,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.only(right: 3),
                                  child: Tooltip(
                                    message: countries[code] ?? code,
                                    child: _CatalogFlag(
                                      code: code,
                                      region: '',
                                      size: 18,
                                    ),
                                  ),
                                ),
                            if (coverFlags == null &&
                                countries.length > flags.length)
                              Flexible(
                                child: InkWell(
                                  onTap: () => showModalBottomSheet<void>(
                                    context: context,
                                    isScrollControlled: true,
                                    showDragHandle: true,
                                    builder: (sheetContext) => SafeArea(
                                      child: SizedBox(
                                        height:
                                            MediaQuery.sizeOf(
                                              sheetContext,
                                            ).height *
                                            .60,
                                        child: Column(
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.all(16),
                                              child: Text(
                                                '$label · ${countries.length} countries',
                                                style: Theme.of(
                                                  sheetContext,
                                                ).textTheme.titleMedium,
                                              ),
                                            ),
                                            Expanded(
                                              child: ListView.builder(
                                                itemCount: sortedCodes.length,
                                                itemBuilder: (_, index) {
                                                  final code =
                                                      sortedCodes[index];
                                                  return ListTile(
                                                    dense: true,
                                                    leading: _CatalogFlag(
                                                      code: code,
                                                      region: '',
                                                      size: 28,
                                                    ),
                                                    title: Text(
                                                      countries[code] ?? code,
                                                    ),
                                                    trailing: Text(code),
                                                  );
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    '+${countries.length - flags.length}',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 9,
                                      color: Color(0xFF475569),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: cardBorder),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 3, 6, 5),
            child: _OperatorPlanWheel(
              key: ValueKey(
                '${_filters.countryCode}|${_catalogOperatorKey(plans.first)}',
              ),
              plans: plans,
              accent: const Color(0xFF03A9F4),
              onOpen: (p) => context.push('/packages/detail', extra: p),
              isDaily: _isDaily,
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandHeader() {
    return Row(
      children: [
        _SquareIconButton(
          icon: Icons.menu_rounded,
          onTap: () => showR2WWorkspaceMenu(context, _role),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                SvgPicture.asset(
                  Theme.of(context).brightness == Brightness.dark
                      ? 'assets/branding/logo-dark-outlined.svg'
                      : 'assets/branding/logo-light-outlined.svg',
                  width: 140,
                  height: 36,
                  fit: BoxFit.contain,
                  semanticsLabel: 'Roam2World B2B',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        const CurrencySwitcherButton(compact: true),
        const SizedBox(width: 6),
        ValueListenableBuilder<int>(
          valueListenable: mobileNotificationUnreadCount,
          builder: (context, unreadCount, _) => _SquareIconButton(
            icon: Icons.notifications_none_rounded,
            badgeCount: unreadCount,
            onTap: () async {
              await context.push('/notifications');
              if (mounted) {
                PushNotificationService.instance.refreshUnreadCount();
              }
            },
          ),
        ),
        const SizedBox(width: 6),
        _SquareIconButton(
          icon: Icons.person_outline_rounded,
          onTap: () => context.push('/profile'),
        ),
      ],
    );
  }

  Widget _catalogTitle() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Catalog',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: -.5,
            ),
          ),
          Text('Browse eSIM & SIM plans', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _typeSelector() {
    final scheme = Theme.of(context).colorScheme;
    const blue = Color(0xFF03A9F4);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final type in const [
              ('', 'All plans'),
              ('esim', 'eSIM'),
              ('simcard', 'SIM'),
            ])
              Expanded(
                child: Semantics(
                  selected: _filters.packageType == type.$1,
                  button: true,
                  child: Material(
                    color: _filters.packageType == type.$1
                        ? blue
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() {
                        _filters = _filters.copyWith(packageType: type.$1);
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 11,
                          horizontal: 4,
                        ),
                        child: Text(
                          type.$2,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _filters.packageType == type.$1
                                ? Colors.white
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  final ScrollController _catalogScroll = ScrollController();

  void _selectDestination(String code) {
    setState(() {
      _regionalOperator = '';
      _filters = _filters.copyWith(countryCode: code, operatorKey: '');
    });
    if (_catalogScroll.hasClients) _catalogScroll.jumpTo(0);
    if (code.isNotEmpty) unawaited(_loadRecentSales());
  }

  Widget _destinations() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    const destinations = _destinationsList;
    final fx = CurrencyController.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Destinations',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            TextButton(
              onPressed: _showCatalogFilters,
              child: const Text('View all'),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 850
                ? 4
                : constraints.maxWidth >= 290
                ? 2
                : 1;
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final item in destinations)
                  SizedBox(
                    width: width,
                    child: Builder(
                      builder: (context) {
                        final plans = _packages
                            .where(
                              (p) =>
                                  (_filters.packageType.isEmpty ||
                                      p.packageType == _filters.packageType) &&
                                  _matchesDestination(p, item.$1),
                            )
                            .toList();
                        final prices = <double>[];
                        for (final p in plans) {
                          if (!p.isPriceAvailable) continue;
                          final value = fx.conversionOrNull(
                            p.price,
                            fromCurrency: p.currency,
                          );
                          if (value != null && value.isFinite && value > 0)
                            prices.add(value);
                        }
                        prices.sort();
                        final operators = plans
                            .map(_catalogOperatorKey)
                            .toSet();
                        final selected = _filters.countryCode == item.$1;
                        final price = prices.isEmpty
                            ? null
                            : fx.format(
                                prices.first,
                                fromCurrency: fx.selectedCurrency,
                              );
                        return Material(
                          color: dark ? const Color(0xFF030A15) : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(
                              color: selected
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.outlineVariant,
                            ),
                          ),
                          elevation: dark ? 0 : 1,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _selectDestination(item.$1),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _DestinationHero(
                                  label: item.$2,
                                  code: item.$3,
                                  region: item.$4,
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    11,
                                    8,
                                    11,
                                    9,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        price == null
                                            ? 'Price on request'
                                            : 'From $price',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        '${plans.length} plans · ${operators.length} operators',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'See plans',
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .primary,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 18,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  static String _catalogOperatorKey(MobilePackage p) {
    final provider = p.provider.toLowerCase();
    final sku = p.id.toUpperCase();
    final key = p.operatorKey.toLowerCase().replaceAll('_', '-');
    final text = '${p.displayProvider} ${p.name}'.toLowerCase();
    if (provider == 'cxtravel' &&
        (_orangeSpainSkus.contains(sku) ||
            key == 'orange-es' ||
            text.contains('orange-es') ||
            text.contains('orange spain')))
      return 'orange-spain';
    if (provider == 'tiekom' || provider == 'masorange') return 'masorange';
    if (provider == 'activationsim' && sku.startsWith('LYCA-'))
      return 'llamaya';
    if (provider == 'cxtravel' &&
        const {
          'PE_6B0E435946DE6',
          'PE_6B0E43594BC7C',
          'PE_6B0E43594DCA2',
          'PE_6B0E43594FE46',
          'PE_6B0E435951E3C',
        }.contains(sku))
      return 'ctexcel';
    if (provider == 'worldmove') {
      if (sku.startsWith('WM-E-J1-WLD-O-')) return 'orange-world';
      if (sku.startsWith('WM-E-J1-O-')) return 'worldmove';
      if (sku.startsWith('WM-E-J1-O2EU-')) return 'o2';
      if (sku.startsWith('WM-E-J1-LBES-')) return 'lebara';
      if (sku.startsWith('WM-TR-') || sku.startsWith('WM-E-TR-'))
        return 'catalog-turkcell';
    }
    if (provider == 'tsim' &&
        (key == 'tsim-turkiye' ||
            key == 'turkey' ||
            key == 'turktelekom' ||
            p.destinationKey == 'turkey' ||
            p.destinationKey == 'turkiye'))
      return 'tsim-turkiye';
    if (key == 'caucasus' || p.destinationKey.toLowerCase().contains('caucas'))
      return 'caucasus';
    if (const {'balcell-lite', 'pluscell-lite'}.contains(key) ||
        text.contains('pluscell lite'))
      return 'pluscell-lite';
    if (const {'balcell', 'pluscell', 'tsim'}.contains(key)) return 'pluscell';
    if (key == 'llamaya' || text.contains('llamaya') || text.contains('llamya'))
      return 'llamaya';
    if (const {'masorange', 'tiekom', 'mas-orange'}.contains(key) ||
        text.contains('masorange'))
      return 'masorange';
    if (key == 'ctexcel' || text.contains('ctexcel')) return 'ctexcel';
    if (key == 'o2' ||
        key.startsWith('o2-') ||
        RegExp(r'\bo2\b').hasMatch(text))
      return 'o2';
    if (key.startsWith('lebara') || text.contains('lebara')) return 'lebara';
    if (key == 'vodafone' ||
        key.startsWith('vodafone-') ||
        text.contains('vodafone'))
      return 'vodafone';
    return key.isEmpty ? 'catalog-other' : key;
  }

  String _catalogOperatorLabel(MobilePackage p) {
    final key = _catalogOperatorKey(p);
    return switch (key) {
      'catalog-turkcell' => 'Turkcell',
      'tsim-turkiye' => 'Türk Telekom',
      'orange-spain' => 'Orange Spain',
      'worldmove' => 'Orange Europe',
      'orange-world' => 'Orange World',
      'pluscell' => 'Pluscell',
      'pluscell-lite' => 'Pluscell Lite',
      'caucasus' => 'Pluscell Caucasus',
      'llamaya' => 'Llamaya',
      'vodafone' => 'Vodafone',
      'masorange' => 'MasOrange',
      'ctexcel' => 'CTExcel',
      'o2' => 'O2',
      'lebara' => 'Lebara',
      _ =>
        _operators.where((item) => item.$2 == p.operatorKey).firstOrNull?.$1 ??
            _publicOperator(p),
    };
  }

  String _regionalOperator = '';
}

class _OperatorPlanWheel extends StatefulWidget {
  const _OperatorPlanWheel({
    super.key,
    required this.plans,
    required this.accent,
    required this.onOpen,
    required this.isDaily,
  });
  final List<MobilePackage> plans;
  final Color accent;
  final void Function(MobilePackage) onOpen;
  final bool Function(MobilePackage) isDaily;

  @override
  State<_OperatorPlanWheel> createState() => _OperatorPlanWheelState();
}

class _OperatorPlanWheelState extends State<_OperatorPlanWheel> {
  int _selected = 0;

  @override
  void didUpdateWidget(covariant _OperatorPlanWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.plans
        .map((p) => '${p.provider}|${p.id}|${p.packageType}')
        .join(',');
    final newIds = widget.plans
        .map((p) => '${p.provider}|${p.id}|${p.packageType}')
        .join(',');
    if (oldIds != newIds) {
      _selected = 0;
    } else if (_selected >= widget.plans.length) {
      _selected = 0;
    }
  }

  void _move(int delta) {
    final next = _selected + delta;
    if (next >= 0 && next < widget.plans.length) {
      setState(() => _selected = next);
    }
  }

  Widget _planRow(MobilePackage p, int index) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = index == _selected;
    final dark = theme.brightness == Brightness.dark;
    final accent = widget.accent;
    final data = p.dataLabel
        .replaceAll(RegExp(r'(GB)\s+GB\b', caseSensitive: false), 'GB')
        .replaceAllMapped(
          RegExp(r'(\d)GB', caseSensitive: false),
          (m) => '${m[1]} GB',
        );
    final shortData = data.toLowerCase().contains('unlimited')
        ? '∞ Unlimited'
        : '$data${widget.isDaily(p) ? '/day' : ''}';
    final validity = p.validityLabel.replaceAll(
      RegExp(r'\s*days?', caseSensitive: false),
      'd',
    );
    final type = p.packageType == 'simcard' ? 'SIM' : 'eSIM';
    final price = p.isPriceAvailable
        ? CurrencyController.instance.format(p.price, fromCurrency: p.currency)
        : 'Quote';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(
        button: true,
        selected: active,
        label: '$shortData, ${p.validityLabel}, $type, $price',
        child: Material(
          color: active
              ? Color.alphaBlend(
                  accent.withValues(alpha: dark ? .16 : .11),
                  scheme.surface,
                )
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(
              color: active ? accent : Colors.transparent,
              width: active ? 1.3 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () {
              if (active) {
                widget.onOpen(p);
              } else {
                setState(() => _selected = index);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Row(
                children: [
                  Icon(
                    active
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 12,
                    color: active ? accent : scheme.outline,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shortData,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '$validity · $type',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    price,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: active
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (widget.plans.isEmpty) return const SizedBox.shrink();
    final count = widget.plans.length;
    final next = _selected + 1 < count ? _selected + 1 : _selected - 1;
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            final speed = details.primaryVelocity ?? 0;
            if (speed.abs() > 45) _move(speed < 0 ? 1 : -1);
          },
          onHorizontalDragEnd: (details) {
            final speed = details.primaryVelocity ?? 0;
            if (speed.abs() > 45) _move(speed < 0 ? 1 : -1);
          },
          child: Column(
            children: [
              SizedBox(
                height: 36,
                child: _planRow(widget.plans[_selected], _selected),
              ),
              if (count > 1)
                SizedBox(height: 32, child: _planRow(widget.plans[next], next))
              else
                const SizedBox(height: 32),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 30,
              height: 24,
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: 'Previous plan',
                iconSize: 17,
                onPressed: _selected > 0 ? () => _move(-1) : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
            ),
            Flexible(
              child: Text(
                '${_selected + 1} / $count plans',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            SizedBox(
              width: 30,
              height: 24,
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: 'Next plan',
                iconSize: 17,
                onPressed: _selected + 1 < count ? () => _move(1) : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ),
          ],
        ),
        SizedBox(
          width: double.infinity,
          height: 29,
          child: FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              backgroundColor: const Color(0xFF03A9F4),
              foregroundColor: Colors.white,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => widget.onOpen(widget.plans[_selected]),
            child: Text(
              widget.plans[_selected].canPurchase ? 'Order' : 'Details',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}

class _DestinationHero extends StatelessWidget {
  const _DestinationHero({
    required this.label,
    required this.code,
    required this.region,
  });
  final String label, code, region;

  @override
  Widget build(BuildContext context) {
    final fallbackAsset = switch (region) {
      'europe' => 'europe_plan',
      'balkans' => 'balkans_plan',
      'turkey' => 'turkiye_plan',
      'global' => 'global_plan',
      _ => null,
    };
    Widget fallback() => fallbackAsset == null
        ? const Center(
            child: Icon(Icons.public_rounded, size: 72, color: Colors.white38),
          )
        : Image.asset(
            'assets/images/products/$fallbackAsset.png',
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
      child: AspectRatio(
        aspectRatio: 1.25,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF123550)),
            Image.asset(
              'assets/images/products/destination_$region.png',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback(),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.transparent,
                    Color(0xB8000814),
                  ],
                  stops: [0, .62, 1],
                ),
              ),
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Row(
                children: [
                  if (const [
                    'balkans',
                    'global',
                    'caucasus',
                    'asia',
                  ].contains(region))
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF07558C),
                        border: Border.all(color: Colors.white70),
                      ),
                      child: Icon(
                        switch (region) {
                          'balkans' => Icons.terrain_rounded,
                          'caucasus' => Icons.landscape_rounded,
                          'asia' => Icons.temple_buddhist_rounded,
                          _ => Icons.language_rounded,
                        },
                        color: Colors.white,
                        size: 17,
                      ),
                    )
                  else
                    _CatalogFlag(code: code, region: region, size: 28),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaleDataBanner extends StatelessWidget {
  const _StaleDataBanner();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.warning.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.warning.withValues(alpha: .4)),
    ),
    child: const Row(
      children: [
        Icon(Icons.cloud_off_rounded, size: 19, color: AppColors.warning),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Could not refresh. Showing the last available packages.',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({
    required this.icon,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(13),
    child: Container(
      width: 34,
      height: 36,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurface),
          if (badgeCount > 0)
            Positioned(
              right: -7,
              top: -7,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.danger,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  badgeCount > 99 ? '99+' : '$badgeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _CatalogFlag extends StatelessWidget {
  const _CatalogFlag({
    required this.code,
    required this.region,
    this.size = 32,
  });
  final double size;
  final String code, region;

  @override
  Widget build(BuildContext context) {
    final normalized = code.trim().toLowerCase();
    const local = {'eu', 'tr', 'us', 'de', 'es', 'fr', 'gb', 'it'};
    Widget placeholder() => SizedBox(
      width: size,
      height: size,
      child: Icon(
        Icons.public,
        size: size,
        color: Theme.of(context).colorScheme.outline,
      ),
    );
    Widget png() => Image.asset(
      'icons/flags/png100px/$normalized.png',
      package: 'country_icons',
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder(),
    );
    if (!RegExp(r'^[a-z]{2}$').hasMatch(normalized)) return placeholder();
    return ClipOval(
      child: local.contains(normalized)
          ? Image.asset(
              'assets/images/dashboard/flag_$normalized.png',
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => png(),
            )
          : png(),
    );
  }
}

class _CatalogOperatorLogo extends StatelessWidget {
  const _CatalogOperatorLogo({
    required this.operator,
    this.height = 22,
    this.onDarkHeader = false,
  });
  final bool onDarkHeader;
  final double height;
  final String operator;
  @override
  Widget build(BuildContext context) {
    final name = operator.toLowerCase();
    final raster = name.contains('llamaya') || name.contains('lyca')
        ? 'operator_llamaya.webp'
        : name.contains('turkcell')
        ? 'operator_turkcell.png'
        : name == 'o2'
        ? 'operator_o2.png'
        : name == 'lebara'
        ? 'operator_lebara.png'
        : null;
    if (raster != null) {
      return Container(
        height: name == 'lebara' ? 24 : height,
        constraints: BoxConstraints(
          maxWidth: name == 'lebara' ? 90 : height * 4.8,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Image.asset(
          'assets/branding/$raster',
          fit: BoxFit.contain,
          semanticLabel: operator,
          errorBuilder: (_, _, _) =>
              Text(operator, style: Theme.of(context).textTheme.labelSmall),
        ),
      );
    }
    final asset = name.contains('vodafone')
        ? 'vodafone'
        : name.contains('orange') && !name.contains('masorange')
        ? 'orange'
        : name.contains('kpn')
        ? 'kpn'
        : name.contains('movistar')
        ? 'movistar'
        : name.contains('pluscell')
        ? 'pluscell'
        : name.contains('ctexcel')
        ? 'ctexcel'
        : name.contains('masorange')
        ? 'masorange'
        : name.contains('telekom') || name == 't.t turkey'
        ? 'turktelekom'
        : name == 'ee' || name == 'e.e'
        ? 'ee'
        : null;
    if (asset == null) {
      return Text(
        operator,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10),
      );
    }
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: SvgPicture.asset(
        'assets/branding/operator_$asset.svg',
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        colorFilter: onDarkHeader
            ? const ColorFilter.mode(Colors.white, BlendMode.srcIn)
            : null,
        semanticsLabel: operator,
      ),
    );
  }
}
