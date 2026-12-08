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
    if (const ['balcell-lite', 'balcell_lite', 'pluscell-lite', 'pluscell_lite'].contains(key)) return 'Pluscell Lite';
    if (key == 'tsim' || key == 'pluscell' || key == 'balcell') return 'Pluscell';
    if (key == 'tsim-turkiye') return 'Türk Telekom';
    if (key == 'caucasus') return 'Caucasus Mountains';
    if (key == 'ee') return 'EE';
    if (key == 'activationsim' || key == 'llamaya') return 'Llamaya';
    if (key == 'masorange' || key == 'tiekom') return 'MasOrange';
    if (key == 'movistar') return 'Movistar';
    if (key == 'ctexcel') return 'CTExcel';
    if (label.isNotEmpty &&
        !const ['worldmove', 'tsim', 'cxtravel', 'activationsim', 'airhub', 'tgt']
            .contains(label.toLowerCase())) {
      return label;
    }
    return 'Travel plans';
  }

  String _sort = 'popular';
  Map<String, int> _recentSales = {};
  bool _salesReady = false;
  bool _salesLoading = false;

  String _salesKey(MobilePackage p) => '${p.provider.toLowerCase()}|${p.id}|${p.packageType}';

  Future<void> _loadRecentSales() async {
    if (_salesLoading || _salesReady) return;
    _salesLoading = true;
    try {
      final history = await OrdersRepository().fetchOrders(limit: 100);
      final counts = <String, int>{};
      final seen = <String>{};
      final cutoff = DateTime.now().subtract(const Duration(days: 30));
      for (final order in history.orders) {
        if (order.status.toLowerCase() != 'completed' || order.createdAt == null ||
            order.createdAt!.isBefore(cutoff) || order.provider.isEmpty) continue;
        final identity = '${order.provider}|${order.id}|${order.orderNumber}';
        if (order.id <= 0 || !seen.add(identity)) continue;
        final candidates = _packages.where((p) =>
          p.provider.toLowerCase() == order.provider.toLowerCase() &&
          (p.packageType == 'simcard') == order.isPhysical &&
          simplifyOrderPackageName(p.name).toLowerCase() == order.packageName.toLowerCase()).toList();
        if (candidates.length != 1) continue;
        final key = _salesKey(candidates.single);
        counts[key] = (counts[key] ?? 0) + 1;
      }
      if (mounted) setState(() {
        _recentSales = counts;
        _salesReady = true;
      });
    } catch (_) {
      // Never label an unverified catalog ranking as actual sales.
    } finally {
      _salesLoading = false;
    }
  }
  String _planKind = '';

  static bool _isDaily(MobilePackage p) => p.worldmoveDailyDays != null ||
      RegExp(r'10MAX|(?:/|per\s+)day|daily', caseSensitive: false)
          .hasMatch('${p.id} ${p.name} ${p.dataLabel}');

  AppRole _role = AppRole.unknown;
  Timer? _searchTimer;
  List<MobilePackage> _packages = const [];
  CatalogFilterSelection _filters = const CatalogFilterSelection();
  bool _loading = true;
  bool _showingStaleData = false;
  bool _catalogIncomplete = false;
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
    final result = _packages
        .where((item) {
          if (!ignoreRegionalOperator && _regionalOperator.isNotEmpty &&
              _catalogOperatorKey(item) != _regionalOperator) return false;
          if (_planKind == 'daily' && !_isDaily(item)) return false;
          if (_planKind == 'data' && _isDaily(item)) return false;
          if (_filters.operatorKey.isNotEmpty &&
              item.operatorKey != _filters.operatorKey) {
            return false;
          }
          if (_filters.packageType.isNotEmpty &&
              item.packageType.toLowerCase() != _filters.packageType) {
            return false;
          }
          if (_filters.countryCode.isNotEmpty &&
              !_matchesDestination(item, _filters.countryCode)) return false;
          if (!matchesValidityRange(
            item.validityDays,
            _filters.validityRange,
          )) {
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
        })
        .toList();
    if (_sort == 'popular') {
      if (_recentSales.isNotEmpty) {
        result.sort((a, b) {
          final sales = (_recentSales[_salesKey(b)] ?? 0).compareTo(_recentSales[_salesKey(a)] ?? 0);
          return sales != 0 ? sales : (b.isFeatured ? 1 : 0).compareTo(a.isFeatured ? 1 : 0);
        });
        return result;
      }
      final featured = result.where((p) => p.isFeatured).toList();
      return [...featured, ...result.where((p) => !p.isFeatured)];
    }
    if (_sort == 'data') {
      result.sort((a, b) => (b.dataGb ?? 0).compareTo(a.dataGb ?? 0));
    } else if (_sort == 'duration') {
      result.sort((a, b) => (b.validityDays ?? 0).compareTo(a.validityDays ?? 0));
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
      _planKind = '';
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

  static bool _showCatalogPackage(MobilePackage p) {
    final provider = p.provider.trim().toLowerCase();
    if (provider == 'tgt') return false;
    if (provider != 'cxtravel') return true;
    final operator = p.operatorKey.trim().toLowerCase();
    final label = '${p.displayProvider} ${p.name}'.toLowerCase();
    final orange = operator.startsWith('orange') ||
        RegExp(r'\borange\b').hasMatch(label);
    if (!orange) return true;
    return !_matchesDestination(p, 'REG-EU') &&
        !_matchesDestination(p, 'REG-BALKANS');
  }

  static bool _matchesDestination(MobilePackage p, String code) {
    final key = p.destinationKey.toLowerCase().trim();
    final label = '${p.destination} ${p.name} ${p.displayProvider}'.toLowerCase();
    final country = p.countryCode.toUpperCase();
    final global = key == 'global' || key == 'world' ||
      p.operatorKey == 'orange-world' || RegExp(r'\b(global|worldwide|world)\b').hasMatch(label);
    final balkans = key.contains('balkan') || label.contains('balkan');
    final caucasus = key.contains('caucas') || p.operatorKey == 'caucasus' || label.contains('caucas');
    final asia = key.contains('asia') || RegExp(r'\basia\b').hasMatch(label);
    // Balkan coverage here means the Western Balkans travel-market group.
    // EU member states such as Greece and Croatia remain in Europe.
    const extendedCodes = {'TR', 'AL', 'BA', 'XK', 'ME', 'MK', 'RS', 'KV'};
    final coverage = p.supportedCountries
        .map((c) => c.code.trim().toUpperCase())
        .where((c) => RegExp(r'^[A-Z]{2}$').hasMatch(c))
        .toSet();
    final extended = coverage.any(extendedCodes.contains) ||
        p.supportedCountries.any((c) => RegExp(
          r'\b(turkey|türkiye|turkiye|albania|bosnia|kosovo|montenegro|macedonia|serbia)\b',
          caseSensitive: false,
        ).hasMatch(c.name));
    final european = key == 'europe' || country == 'EU' ||
        RegExp(r'\beurope\b').hasMatch(label);
    final turkeyOnly = key == 'turkey' || key == 'turkiye' ||
        (coverage.length == 1 && coverage.contains('TR')) ||
        p.id.toUpperCase().startsWith('WM-TR-') ||
        p.id.toUpperCase().startsWith('WM-E-TR-');
    final explicitBalkans = balkans ||
        p.id.toUpperCase() == 'MOVISTAR-UNL-EU-BALKANS-28D';
    switch (code) {
      case 'REG-EU':
        if (global || caucasus || asia || turkeyOnly || explicitBalkans || extended) return false;
        // Do not infer coverage from an operator name or an empty country list.
        return european && coverage.isNotEmpty &&
            p.provider.toLowerCase() != 'tsim' &&
            !p.displayProvider.toLowerCase().startsWith('pluscell') &&
            !const {'pluscell', 'pluscell-lite', 'balcell', 'balcell-lite'}.contains(p.operatorKey);
      case 'REG-BALKANS':
        return !global && !caucasus && !asia && !turkeyOnly &&
            (explicitBalkans || (european && extended));
      case 'REG-WORLD': return global;
      case 'REG-TR':
        final provider = p.provider.toLowerCase().trim();
        if (provider != 'tsim' && provider != 'worldmove') return false;
        return !global && !balkans && !caucasus && !asia &&
          (key == 'turkey' || key == 'turkiye' ||
            (country == 'TR' && p.supportedCountries.length <= 1));
      case 'REG-CAUCASUS':
        return caucasus && (p.provider.toLowerCase() == 'tsim' ||
          const ['tsim', 'pluscell', 'balcell', 'caucasus'].contains(p.operatorKey));
      case 'REG-ASIA':
        if (p.operatorKey != 'movistar') return false;
        return p.id.toUpperCase().startsWith('MOVISTAR-UNL-ASIA-') ||
          (!global && !caucasus && asia);
      case 'REG-US':
        if (p.operatorKey != 'movistar') return false;
        final sku = p.id.toUpperCase();
        return sku.startsWith('MOVISTAR-UNL-AMERICA-PLUS-') ||
          key == 'usa' || key == 'united-states' || country == 'US' ||
          p.supportedCountries.any((c) => c.code.toUpperCase() == 'US');
      default:
        return (code == 'EU' && key == 'europe') ||
          (code == 'TR' && key == 'turkey') ||
          country == code.toUpperCase() ||
          p.supportedCountries.any((country) => country.code.toUpperCase() == code.toUpperCase());
    }
  }

  List<PackageCountry> get _countryOptions {
    final countries = <String, PackageCountry>{
      for (final region in _destinationsList) region.$1: PackageCountry(name: region.$2, code: region.$1),
    };

    for (final package in _packages) {
      final code = package.destinationKey == 'europe' ? 'EU' :
          package.destinationKey == 'turkey' ? 'TR' : package.countryCode.toUpperCase();
      if (code.isNotEmpty) {
        countries.putIfAbsent(code, () => PackageCountry(name: package.destination, code: code));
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
      _planKind = '';
    });
    if (_filters.countryCode.isNotEmpty) unawaited(_loadRecentSales());
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visiblePackages;
    final regionPlans = _matchingPackages(ignoreRegionalOperator: true);
    if (_filters.countryCode.isNotEmpty) return _regionScreen(visible, regionPlans);
    return Scaffold(
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 1),
      body: SafeArea(
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 6), child: _brandHeader()),
          Expanded(child: RefreshIndicator(
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            controller: _catalogScroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: WorkspaceLayout.pagePadding(context, top: 12, bottom: 20),
            children: [
              if (_catalogIncomplete) ...[
                const Text('Some catalog sources are temporarily unavailable. Pull to refresh.'),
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
                selection: _filters.copyWith(operatorKey: '', packageType: ''),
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
                const ContentLoadingState(label: 'Loading destinations...')
              else if (_error != null && _packages.isEmpty)
                ContentErrorState(message: _error!, onRetry: () => _load(forceRefresh: true)),
            ],
          ),
        )),
        ]),
      ),
    );
  }

  Widget _regionScreen(List<MobilePackage> visible, List<MobilePackage> regionPlans) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF0C1422) : Colors.white;
    final region = _destinationsList.where((r) => r.$1 == _filters.countryCode).firstOrNull;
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
    final ranked = _sort == 'popular' && visible.any((p) => (_recentSales[_salesKey(p)] ?? 0) > 0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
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
              SizedBox(height: 275 + MediaQuery.paddingOf(context).top,
                child: Stack(fit: StackFit.expand, children: [
                  const ColoredBox(color: Color(0xFF123550)),
                  Image.asset('assets/images/products/destination_$image.png',
                    fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [Color(0x55000000), Colors.transparent, Color(0xE6000814)],
                    stops: [0, .35, 1]))),
                  Positioned(top: MediaQuery.paddingOf(context).top + 8, left: 16,
                    child: Material(color: Colors.white, shape: const CircleBorder(),
                      child: IconButton(tooltip: 'Back to destinations',
                        color: const Color(0xFF101828), icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => _selectDestination('')))),
                  Positioned(left: 20, right: 20, bottom: 30,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 5),
                      Text('SIM & eSIM plans · ${groups.length} operators · ${regionPlans.length} plans',
                        style: const TextStyle(color: Colors.white, fontSize: 14)),
                      if (prices.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7),
                        child: Text('From ${fx.format(prices.first, fromCurrency: fx.selectedCurrency)}',
                          style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800))),
                    ])),
                  Positioned(left: 0, right: 0, bottom: -1, child: Container(height: 19,
                    decoration: BoxDecoration(color: surface,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(24))))),
                ])),
              Padding(padding: WorkspaceLayout.pagePadding(context, top: 4, bottom: 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CatalogFilterToolbar(searchController: _searchController,
                    selection: _filters.copyWith(countryCode: '', operatorKey: '', packageType: ''),
                    operatorLabel: _selectedOperatorLabel, countryLabel: label,
                    onSearchChanged: _onSearchChanged, onFiltersPressed: _showCatalogFilters,
                    onClearAll: () {
                      _searchController.clear();
                      setState(() {
                        _filters = CatalogFilterSelection(countryCode: _filters.countryCode);
                        _regionalOperator = '';
                        _planKind = '';
                      });
                    }),
                  const SizedBox(height: 10),
                  _typeSelector(),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(child: Text('Operators',
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900))),
                    DropdownButton<String>(value: _sort, underline: const SizedBox.shrink(),
                      items: [
                        DropdownMenuItem(value: 'popular', child: Text(ranked ? 'Recent sales' : 'Recommended')),
                        const DropdownMenuItem(value: 'data', child: Text('Most data')),
                        const DropdownMenuItem(value: 'duration', child: Text('Longest validity')),
                      ], onChanged: (value) { if (value != null) setState(() => _sort = value); }),
                  ]),
                  if (_catalogIncomplete || _showingStaleData)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: _StaleDataBanner()),
                  const SizedBox(height: 8),
                  if (_loading) const ContentLoadingState(label: 'Loading plans...')
                  else if (visible.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No matching plans'))
                  else LayoutBuilder(builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 760 ? 4 : constraints.maxWidth >= 300 ? 2 : 1;
                    final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
                    return Wrap(spacing: 10, runSpacing: 12, children: [
                      for (final group in groupedPlans.values)
                        SizedBox(width: width, child: _operatorPackageCard(group)),
                    ]);
                  }),
                ])),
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
    if (name.contains('kpn') || name.contains('pluscell')) return const Color(0xFF237846);
    if (name.contains('movistar')) return const Color(0xFF007EB4);
    return const Color(0xFF14628E);
  }

  Widget _operatorPackageCard(List<MobilePackage> plans) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final label = _catalogOperatorLabel(plans.first);
    final accent = _operatorAccent(label);
    final types = plans.map((p) => p.packageType == 'simcard' ? 'SIM' : 'eSIM').toSet().join(' / ');
    final name = label.toLowerCase();
    final base = name.contains('masorange') ? const Color(0xFF111827) :
        Color.alphaBlend(accent.withValues(alpha: .13), const Color(0xFF071321));
    return Material(
      clipBehavior: Clip.antiAlias,
      color: dark ? const Color(0xFF0C1422) : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .65), width: .7)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 1.65, child: Stack(fit: StackFit.expand, children: [
          DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [base, Color.alphaBlend(accent.withValues(alpha: .30), base), base],
            stops: const [0, .72, 1]))),
          Positioned(right: -24, bottom: -42, child: Container(
            width: 120, height: 120,
            decoration: BoxDecoration(shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: .28), width: 15)))),
          Positioned(right: -39, bottom: -57, child: Container(
            width: 150, height: 150,
            decoration: BoxDecoration(shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: .14), width: 1)))),
          Padding(padding: const EdgeInsets.all(10), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Align(alignment: Alignment.centerLeft,
                child: _CatalogOperatorLogo(operator: label, height: 34, onDarkHeader: true))),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
              const SizedBox(height: 3),
              Text('$_selectedCountryLabel · $types', maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
            ])),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
          child: _OperatorPlanCarousel(
            key: ValueKey('${_filters.countryCode}|${_catalogOperatorKey(plans.first)}'),
            plans: plans,
            accent: accent,
            tileBuilder: (p) => _operatorPlanTile(p, accent),
          )),

      ]),
    );
  }

  Widget _operatorPlanTile(MobilePackage p, Color accent) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final data = p.dataLabel.replaceAll(RegExp(r'(GB)\s+GB\b', caseSensitive: false), 'GB')
        .replaceAllMapped(RegExp(r'(\d)GB', caseSensitive: false), (m) => '${m[1]} GB');
    final unlimited = data.toLowerCase().contains('unlimited');
    final price = p.isPriceAvailable
        ? CurrencyController.instance.format(p.price, fromCurrency: p.currency)
        : 'On request';
    return Material(
      color: dark ? const Color(0xFF111D2C) : Color.alphaBlend(accent.withValues(alpha: .045), Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: accent.withValues(alpha: .20), width: .7)),
      child: InkWell(borderRadius: BorderRadius.circular(10),
        onTap: () => context.push('/packages/detail', extra: p),
        child: Padding(padding: const EdgeInsets.all(3),
          child: FittedBox(fit: BoxFit.scaleDown, child: Column(
            mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(unlimited ? '∞ Unlimited' : '$data${_isDaily(p) ? '/day' : ''}',
                style: theme.textTheme.labelMedium?.copyWith(fontSize: 10, fontWeight: FontWeight.w800)),
              const SizedBox(height: 1),
              Text('${p.validityLabel.replaceAll(RegExp(r'\\s*days?', caseSensitive: false), 'd')} · ${p.packageType == 'simcard' ? 'SIM' : 'eSIM'}',
                style: theme.textTheme.labelSmall?.copyWith(fontSize: 8)),
              const SizedBox(height: 2),
              Container(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: BoxDecoration(color: dark ? scheme.primary.withValues(alpha: .15) : accent,
                  borderRadius: BorderRadius.circular(7)),
                child: Text(price, style: theme.textTheme.labelSmall?.copyWith(
                  color: dark ? scheme.primary : Colors.white, fontSize: 9, fontWeight: FontWeight.w800))),
            ]))),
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
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Catalog', style: theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w900, letterSpacing: -.5)),
        Text('Browse eSIM & SIM plans', style: theme.textTheme.bodySmall),
      ]),
    );
  }

  Widget _typeSelector() {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final type in const [
          ('All', '', Icons.grid_view_rounded),
          ('eSIM', 'esim', Icons.memory_rounded),
          ('SIM', 'simcard', Icons.sim_card_outlined),
          ('Data', 'data', Icons.layers_outlined),
          ('Daily', 'daily', Icons.calendar_today_outlined),
        ]) ...[
          ChoiceChip(
            avatar: Icon(type.$3, size: 16,
                color: (_planKind.isNotEmpty ? _planKind : _filters.packageType) == type.$2
                    ? Colors.white : scheme.onSurfaceVariant),
            label: Text(type.$1),
            selected: (_planKind.isNotEmpty ? _planKind : _filters.packageType) == type.$2,
            selectedColor: const Color(0xFF03A9F4),
            backgroundColor: scheme.surface,
            labelStyle: TextStyle(fontWeight: FontWeight.w700,
                color: (_planKind.isNotEmpty ? _planKind : _filters.packageType) == type.$2
                    ? Colors.white : scheme.onSurface),
            showCheckmark: false,
            shape: const StadiumBorder(),
            onSelected: (_) => setState(() {
              _planKind = const ['data', 'daily'].contains(type.$2) ? type.$2 : '';
              _filters = _filters.copyWith(packageType: _planKind.isEmpty ? type.$2 : '');
            }),
          ),
          const SizedBox(width: 6),
        ],
      ]),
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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Destinations',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
        TextButton(onPressed: _showCatalogFilters, child: const Text('View all')),
      ]),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 850 ? 4 : constraints.maxWidth >= 290 ? 2 : 1;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final item in destinations)
            SizedBox(width: width, child: Builder(builder: (context) {
              final plans = _packages.where((p) =>
                (_filters.packageType.isEmpty || p.packageType == _filters.packageType) &&
                _matchesDestination(p, item.$1)).toList();
              final prices = <double>[];
              for (final p in plans) {
                if (!p.isPriceAvailable) continue;
                final value = fx.conversionOrNull(p.price, fromCurrency: p.currency);
                if (value != null && value.isFinite && value > 0) prices.add(value);
              }
              prices.sort();
              final operators = plans.map(_publicOperator).toSet();
              final selected = _filters.countryCode == item.$1;
              final price = prices.isEmpty ? null : fx.format(prices.first, fromCurrency: fx.selectedCurrency);
              return Material(
                color: dark ? const Color(0xFF030A15) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant)),
                elevation: dark ? 0 : 1,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _selectDestination(item.$1),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _DestinationHero(label: item.$2, code: item.$3, region: item.$4),
                    Padding(padding: const EdgeInsets.fromLTRB(11, 8, 11, 9),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(price == null ? 'Price on request' : 'From $price',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                        const SizedBox(height: 5),
                        Text('${plans.length} plans · ${operators.length} operators',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(child: Text('See plans',
                            style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700))),
                          Icon(Icons.chevron_right_rounded, size: 18, color: theme.colorScheme.primary),
                        ]),
                      ]),
                    ),
                  ]),
                ),
              );
            })),
        ]);
      }),
    ]);
  }

  static String _catalogOperatorKey(MobilePackage p) {
    if (p.provider.toLowerCase() == 'worldmove' &&
        p.packageType == 'simcard' && p.id.toUpperCase().startsWith('WM-TR-')) {
      return 'catalog-turkcell';
    }
    return p.operatorKey.isEmpty ? 'catalog-other' : p.operatorKey;
  }

  String _catalogOperatorLabel(MobilePackage p) {
    if (_catalogOperatorKey(p) == 'catalog-turkcell') return 'Turkcell';
    if (p.operatorKey == 'caucasus') return 'Pluscell Caucasus';
    return _operators.where((item) => item.$2 == p.operatorKey)
        .firstOrNull?.$1 ?? _publicOperator(p);
  }

  String _regionalOperator = '';


}

class _OperatorPlanCarousel extends StatefulWidget {
  const _OperatorPlanCarousel({
    super.key, required this.plans, required this.accent, required this.tileBuilder,
  });
  final List<MobilePackage> plans;
  final Color accent;
  final Widget Function(MobilePackage) tileBuilder;

  @override
  State<_OperatorPlanCarousel> createState() => _OperatorPlanCarouselState();
}

class _OperatorPlanCarouselState extends State<_OperatorPlanCarousel> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _OperatorPlanCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.plans.map((p) => '${p.provider}|${p.id}|${p.packageType}').join(',');
    final newIds = widget.plans.map((p) => '${p.provider}|${p.id}|${p.packageType}').join(',');
    if (oldIds != newIds) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _move(double delta) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + delta).clamp(0.0, _scroll.position.maxScrollExtent).toDouble();
    _scroll.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const tile = 48.0;
    const gap = 4.0;
    return LayoutBuilder(builder: (context, constraints) {
      final total = widget.plans.length * (tile + gap) - gap;
      final overflow = total > constraints.maxWidth;
      final viewport = (constraints.maxWidth - (overflow ? 32 : 0)).clamp(0.0, constraints.maxWidth).toDouble();
      final maxExtent = (total - viewport).clamp(0.0, double.infinity).toDouble();
      final offset = _scroll.hasClients ? _scroll.offset.clamp(0.0, maxExtent).toDouble() : 0.0;
      final canBack = overflow && offset > 1;
      final canNext = overflow && offset < maxExtent - 1;
      Widget arrow(bool enabled, IconData icon, double delta, String tooltip) => SizedBox(
        width: 16, height: tile, child: Semantics(button: true, enabled: enabled, label: tooltip,
          child: InkWell(onTap: enabled ? () => _move(delta) : null,
            child: Icon(icon, size: 16, color: enabled ? scheme.onSurface : scheme.outlineVariant))));
      return Column(children: [
        Row(children: [
          if (overflow) arrow(canBack, Icons.chevron_left_rounded, -viewport, 'Previous plans'),
          Expanded(child: SizedBox(height: tile, child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            primary: false,
            padding: EdgeInsets.zero,
            itemCount: widget.plans.length,
            separatorBuilder: (_, _) => const SizedBox(width: gap),
            itemBuilder: (_, i) => SizedBox(width: tile, child: widget.tileBuilder(widget.plans[i])),
          ))),
          if (overflow) arrow(canNext, Icons.chevron_right_rounded, viewport, 'Next plans'),
        ]),
        const SizedBox(height: 6),
        SizedBox(height: 5, child: overflow ? Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 5; i++)
              Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(shape: BoxShape.circle,
                  color: i == (maxExtent <= 0 ? 0 : (offset / maxExtent * 4).round())
                    ? widget.accent : scheme.outlineVariant)),
          ],
        ) : const SizedBox.shrink()),
        const SizedBox(height: 5),
        Text('${widget.plans.length} plans', style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant)),
      ]);
    });
  }
}

class _DestinationHero extends StatelessWidget {
  const _DestinationHero({required this.label, required this.code, required this.region});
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
      ? const Center(child: Icon(Icons.public_rounded, size: 72, color: Colors.white38))
      : Image.asset('assets/images/products/$fallbackAsset.png', fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink());
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
      child: AspectRatio(aspectRatio: 1.25, child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xFF123550)),
        Image.asset('assets/images/products/destination_$region.png',
          fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback()),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.transparent, Color(0xEB000814)],
          stops: [0, .5, 1]))),
        Positioned(left: 10, right: 10, bottom: 10, child: Row(children: [
          if (const ['balkans', 'global', 'caucasus', 'asia'].contains(region))
            Container(
              width: 28, height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle, color: const Color(0xFF07558C),
                border: Border.all(color: Colors.white70),
              ),
              child: Icon(switch (region) {
                'balkans' => Icons.terrain_rounded,
                'caucasus' => Icons.landscape_rounded,
                'asia' => Icons.temple_buddhist_rounded,
                _ => Icons.language_rounded,
              }, color: Colors.white, size: 17),
            )
          else
            _CatalogFlag(code: code, region: region, size: 28),
          const SizedBox(width: 7),
          Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800))),
        ])),
      ])),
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
  const _CatalogFlag({required this.code, required this.region, this.size = 32});
  final double size;
  final String code, region;

  @override
  Widget build(BuildContext context) {
    final normalized = code.toLowerCase();
    final local = const {'eu', 'tr', 'us', 'de', 'es', 'fr', 'gb', 'it'};
    if (!local.contains(normalized)) {
      return PackageDestinationVisual(code: code, destinationKey: region, size: size);
    }
    return ClipOval(
      child: Image.asset('assets/images/dashboard/flag_$normalized.png',
        width: size, height: size, fit: BoxFit.cover,
        errorBuilder: (_, _, _) => PackageDestinationVisual(
          code: code, destinationKey: region, size: size),
      ),
    );
  }
}

class _CatalogOperatorLogo extends StatelessWidget {
  const _CatalogOperatorLogo({required this.operator, this.height = 22, this.onDarkHeader = false});
  final bool onDarkHeader;
  final double height;
  final String operator;
  @override
  Widget build(BuildContext context) {
    final name = operator.toLowerCase();
    final raster = name.contains('llamaya') || name.contains('lyca')
        ? 'operator_llamaya.webp'
        : name.contains('turkcell') ? 'operator_turkcell.png' : null;
    if (raster != null) {
      return Container(
        height: height,
        constraints: BoxConstraints(maxWidth: height * 4.8),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Image.asset('assets/branding/$raster',
          fit: BoxFit.contain, semanticLabel: operator,
          errorBuilder: (_, _, _) => Text(operator,
            style: Theme.of(context).textTheme.labelSmall)),
      );
    }
    final asset = name.contains('vodafone') ? 'vodafone'
        : name.contains('orange') && !name.contains('masorange') ? 'orange'
        : name.contains('kpn') ? 'kpn'
        : name.contains('movistar') ? 'movistar'
        : name.contains('pluscell') ? 'pluscell'
        : name.contains('ctexcel') ? 'ctexcel'
        : name.contains('masorange') ? 'masorange'
        : name.contains('telekom') || name == 't.t turkey' ? 'turktelekom'
        : name == 'ee' || name == 'e.e' ? 'ee' : null;
    if (asset == null) {
      return Text(operator, maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10));
    }
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: SvgPicture.asset('assets/branding/operator_$asset.svg',
        fit: BoxFit.contain, alignment: Alignment.centerLeft,
        colorFilter: onDarkHeader ? const ColorFilter.mode(Colors.white, BlendMode.srcIn) : null,
        semanticsLabel: operator),
    );
  }
}
