import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/currency/currency_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/package_destination_visual.dart';
import '../../design_system/components/b2b_sim_icon.dart';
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
  final _operators = const [
    ('All Operators', ''),
    ('Vodafone', 'vodafone'),
    ('Pluscell Lite', 'worldmove'),
    ('Orange World', 'orange-world'),
    ('KPN', 'kpn'),
    ('Turkcell', 'turkey'),
    ('Orange Big Data', 'flexnet'),
    ('Orange Balkans', 'orange-balkans'),
    ('Pluscell', 'pluscell'),
    ('Llamaya', 'llamaya'),
    ('Movistar', 'movistar'),
    ('MasOrange', 'masorange'),
    ('Manual Fulfillment', 'manual'),
  ];

  final Set<String> _collapsedOperators = {};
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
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
                          'Katalog',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Canlı eSIM ve SIM ürünleri',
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
              const SizedBox(height: 16),
              CatalogFilterToolbar(
                searchController: _searchController,
                selection: _filters,
                operatorLabel: _selectedOperatorLabel,
                countryLabel: _selectedCountryLabel,
                onSearchChanged: _onSearchChanged,
                onFiltersPressed: _showCatalogFilters,
                onClearAll: _clearFilters,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ürünler',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    '${visible.length} plan',
                    style: const TextStyle(
                      color: AppColors.primaryDark,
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

    final keys = [
      for (final operator in _operators)
        if (groups.containsKey(operator.$2)) operator.$2,
      ...groups.keys.where(
        (key) => !_operators.any((operator) => operator.$2 == key),
      ),
    ];

    return Column(
      children: [
        for (final key in keys) ...[
          _buildOperatorGroup(key, groups[key]!),
          const SizedBox(height: 18),
        ],
      ],
    );
  }

  Widget _buildOperatorGroup(String key, List<MobilePackage> packages) {
    final theme = Theme.of(context);
    final collapsed = _collapsedOperators.contains(key);

    final label =
        _operators
            .where((operator) => operator.$2 == key)
            .map((operator) => operator.$1)
            .firstOrNull ??
        packages.first.displayProvider;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              label,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: Text('${packages.length} packages'),
            trailing: Icon(
              collapsed
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_up_rounded,
            ),
            onTap: () => setState(() {
              if (collapsed) {
                _collapsedOperators.remove(key);
              } else {
                _collapsedOperators.add(key);
              }
            }),
          ),
        ),
        if (!collapsed) ...[
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final columns = scale > 1.3 || width < 280
                  ? 1
                  : width >= 1100
                  ? 4
                  : width >= 720
                  ? 3
                  : 2;

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: packages.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 292 * scale.clamp(1.0, 2.0).toDouble(),
                ),
                itemBuilder: (context, index) {
                  final package = packages[index];
                  return CatalogPlanCard(
                    key: ValueKey('${package.provider}-${package.id}'),
                    package: package,
                    onTap: () =>
                        context.push('/packages/detail', extra: package),
                  );
                },
              );
            },
          ),
        ],
      ],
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

class CatalogPlanCard extends StatelessWidget {
  const CatalogPlanCard({
    super.key,
    required this.package,
    required this.onTap,
  });

  final MobilePackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final physical = package.packageType == 'simcard';
    final available = package.isPriceAvailable && package.price.isFinite;
    final manual = package.provider.toLowerCase() == 'manual';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 180;
        final inset = compact ? 8.0 : 12.0;
        final gap = compact ? 4.0 : 8.0;

        return B2BSurface(
          padding: EdgeInsets.all(inset),
          radius: 18,
          onTap: available ? onTap : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  B2BSimIcon(physical: physical, size: compact ? 26 : 30),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      physical ? 'SIM Card' : 'eSIM',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
              SizedBox(height: gap),
              Text(
                package.dataLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                package.destination,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
              SizedBox(height: compact ? 4 : 6),
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      package.validityLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              SizedBox(height: gap),
              SizedBox(
                height: compact ? 24 : 26,
                child: package.supportedCountries.isNotEmpty
                    ? _CoveragePreview(countries: package.supportedCountries)
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: PackageDestinationVisual(
                          code: package.countryCode,
                          destinationKey: package.destinationKey,
                          size: 24,
                        ),
                      ),
              ),
              if (manual)
                Text(
                  'Manual delivery',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall,
                ),
              const Spacer(),
              Divider(height: compact ? 8 : 12),
              Text(
                available
                    ? CurrencyController.instance.format(
                        package.price,
                        fromCurrency: package.currency,
                      )
                    : 'Contact Admin',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: available ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w900,
                ),
              ),
              SizedBox(height: gap),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: available ? onTap : null,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: compact ? 6 : 10,
                    ),
                  ),
                  child: Text(
                    available ? 'View Package' : 'Unavailable',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CoveragePreview extends StatelessWidget {
  const _CoveragePreview({required this.countries});
  final List<PackageCountry> countries;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const flagSize = 22.0;
        final capacity = ((constraints.maxWidth - 32) / 25)
            .floor()
            .clamp(0, 8)
            .toInt();

        final visible = countries.take(capacity).toList();
        final remaining = countries.length - visible.length;

        return Row(
          children: [
            for (final country in visible) ...[
              PackageDestinationVisual(
                code: country.code,
                destinationKey: country.code == 'EU' ? 'europe' : '',
                size: flagSize,
              ),
              const SizedBox(width: 3),
            ],
            if (remaining > 0)
              Flexible(
                child: Text(
                  '+$remaining',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
          ],
        );
      },
    );
  }
}
