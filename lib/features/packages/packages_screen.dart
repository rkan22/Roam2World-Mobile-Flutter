import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/currency/currency_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';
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
    if (key == 'tsim' || key == 'pluscell') return 'Pluscell';
    if (key == 'activationsim' || key == 'llamaya') return 'Llamaya';
    if (key == 'masorange') return 'MasOrange';
    if (key == 'movistar') return 'Movistar';
    if (key == 'ctexcel') return 'CTExcel';
    if (label.isNotEmpty &&
        !const ['worldmove', 'tsim', 'cxtravel', 'activationsim', 'airhub', 'tgt']
            .contains(label.toLowerCase())) {
      return label;
    }
    return 'Travel plans';
  }

  Timer? _searchTimer;
  List<MobilePackage> _packages = const [];
  CatalogFilterSelection _filters = const CatalogFilterSelection();
  bool _loading = true;
  bool _showingStaleData = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    PackagesRepository.catalogRevision.addListener(_onCatalogInvalidated);
    CurrencyController.instance.addListener(_onCurrencyChanged);
    CurrencyController.instance.initialize();
    _load();
  }

  void _onCatalogInvalidated() {
    if (mounted) _load(forceRefresh: true);
  }

  void _onCurrencyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
        _packages = catalog.packages;
        _showingStaleData = _repository.lastFetchUsedStale;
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

  List<MobilePackage> get _visiblePackages {
    final term = _searchController.text.trim().toLowerCase();
    return _packages
        .where((item) {
          if (_filters.operatorKey.isNotEmpty &&
              item.operatorKey != _filters.operatorKey) {
            return false;
          }
          if (_filters.packageType.isNotEmpty &&
              item.packageType.toLowerCase() != _filters.packageType) {
            return false;
          }
          if (_filters.countryCode.isNotEmpty &&
              item.countryCode.toUpperCase() !=
                  _filters.countryCode.toUpperCase() &&
              !item.supportedCountries.any(
                (country) =>
                    country.code.toUpperCase() ==
                    _filters.countryCode.toUpperCase(),
              )) {
            return false;
          }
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
        .toList(growable: false);
  }

  void _onSearchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() {});
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() => _filters = const CatalogFilterSelection());
  }

  List<PackageCountry> get _countryOptions {
    final countries = <String, PackageCountry>{};

    for (final package in _packages) {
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
    setState(() => _filters = selected);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visiblePackages;
    return Scaffold(
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 1),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            children: [
              if (_showingStaleData) ...[
                const _StaleDataBanner(),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Catalog',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Browse eSIM & SIM plans',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const CurrencySwitcherButton(),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Bildirimler',
                    onPressed: () => context.push('/notifications'),
                    icon: const Icon(Icons.notifications_none_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _typeSelector(),
              const SizedBox(height: 10),
              CatalogFilterToolbar(
                searchController: _searchController,
                selection: _filters,
                operatorLabel: _selectedOperatorLabel,
                countryLabel: _selectedCountryLabel,
                onSearchChanged: _onSearchChanged,
                onFiltersPressed: _showCatalogFilters,
                onClearAll: _clearFilters,
              ),
              const SizedBox(height: 12),
              _operatorSelector(),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Available plans',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    '${visible.length} plan',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: B2BMotion.standard,
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final offset = Tween<Offset>(
                    begin: const Offset(0, .025),
                    end: Offset.zero,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: offset, child: child),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(
                    '${_loading}_${_filters.operatorKey}_'
                    '${_filters.packageType}_${_filters.countryCode}_'
                    '${_filters.validityRange}_${_filters.dataRange}_'
                    '${_searchController.text}_${visible.length}',
                  ),
                  child: _buildCatalogContent(visible),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogContent(List<MobilePackage> visible) {
    if (_loading) {
      return const ContentLoadingState(label: 'Loading packages...');
    }
    if (_error != null && _packages.isEmpty) {
      return ContentErrorState(
        message: _error!,
        onRetry: () => _load(forceRefresh: true),
      );
    }
    if (visible.isEmpty) {
      return ContentEmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'No packages found',
        message: 'Try changing or clearing the catalog filters.',
        actionLabel: 'Clear filters',
        onAction: _clearFilters,
      );
    }
    final groups = <String, List<MobilePackage>>{};
    for (final package in visible) {
      groups.putIfAbsent(package.operatorKey, () => []).add(package);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
            child: Row(
              children: [
                Expanded(child: Text(
                  _operators.where((item) => item.$2 == group.key)
                      .firstOrNull?.$1 ?? _publicOperator(group.value.first),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                )),
                Text('${group.value.length} plans',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          for (final package in group.value) ...[
            _OperatorPlanCard(
              key: ValueKey('${package.provider}-${package.id}'),
              package: package,
              onTap: () => context.push('/packages/detail', extra: package),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _typeSelector() {
    return Row(
      children: [
        for (final type in const [('All plans', '', 'wallet'),
            ('eSIM', 'esim', 'buy_esim'), ('SIM', 'simcard', 'buy_sim')]) ...[
          if (type.$2.isNotEmpty) const SizedBox(width: 8),
          Expanded(
            child: _CatalogTypeTile(
              title: type.$1,
              asset: type.$3,
              selected: _filters.packageType == type.$2,
              onTap: () => setState(() =>
                  _filters = _filters.copyWith(packageType: type.$2)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _operatorSelector() {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(13),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: _operators.any((item) => item.$2 == _filters.operatorKey)
              ? _filters.operatorKey : '',
          items: [
            for (final item in _operators)
              DropdownMenuItem(value: item.$2, child: Text(item.$1,
                  overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() => _filters = _filters.copyWith(operatorKey: value));
            }
          },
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

class _CatalogTypeTile extends StatelessWidget {
  const _CatalogTypeTile({required this.title, required this.asset,
      required this.selected, required this.onTap});
  final String title, asset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primary.withValues(alpha: .09) : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          child: Column(
            children: [
              Image.asset('assets/images/dashboard/$asset.png',
                  width: 38, height: 38, fit: BoxFit.contain),
              const SizedBox(height: 3),
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                      color: selected ? scheme.primary : scheme.onSurface)),
            ],
          ),
        ),
      ),
    );
  }
}

class _OperatorPlanCard extends StatelessWidget {
  const _OperatorPlanCard({super.key, required this.package, required this.onTap});
  final MobilePackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final physical = package.packageType == 'simcard';
    final region = package.destinationKey.toLowerCase();
    final code = region == 'europe' ? 'EU' : region == 'turkey' ? 'TR' :
        region == 'global' || package.supportedCountries.length > 1
            ? '' : package.countryCode;
    final price = package.isPriceAvailable
        ? CurrencyController.instance.format(package.price, fromCurrency: package.currency)
        : 'Contact Admin';

    return B2BSurface(
      onTap: package.isPriceAvailable ? onTap : null,
      padding: const EdgeInsets.all(12),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PackageDestinationVisual(code: code, destinationKey: region, size: 36),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(package.destination, maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                            color: scheme.onSurface, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(package.validityLabel, maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Image.asset(
                physical ? 'assets/images/dashboard/buy_sim.png'
                    : 'assets/images/dashboard/buy_esim.png',
                width: 36, height: 36, fit: BoxFit.contain,
                semanticLabel: physical ? 'Physical SIM' : 'eSIM',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(package.dataLabel, maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 22, letterSpacing: -.5,
                        color: scheme.onSurface, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(price, textAlign: TextAlign.end,
                    style: theme.textTheme.titleMedium?.copyWith(
                        color: package.isPriceAvailable
                            ? scheme.primary : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (package.supportedCountries.isNotEmpty)
                Expanded(child: Text(
                  '${package.supportedCountries.length} coverage destinations',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant),
                ))
              else const Spacer(),
              if (package.isPriceAvailable)
                TextButton(
                  onPressed: onTap,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('View plan'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
