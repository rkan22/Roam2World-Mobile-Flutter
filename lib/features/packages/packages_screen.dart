import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/routing/app_role.dart';
import '../auth/auth_repository.dart';
import '../../core/notifications/push_notification_service.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/currency/currency_controller.dart';
import '../../core/theme/app_colors.dart';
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
  String _planKind = '';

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

  List<MobilePackage> get _visiblePackages {
    final term = _searchController.text.trim().toLowerCase();
    final result = _packages.where((item) {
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
          !(_filters.countryCode == 'EU' && item.destinationKey == 'europe') &&
          !(_filters.countryCode == 'TR' && item.destinationKey == 'turkey') &&
          item.countryCode.toUpperCase() !=
              _filters.countryCode.toUpperCase() &&
          !item.supportedCountries.any(
            (country) =>
                country.code.toUpperCase() ==
                _filters.countryCode.toUpperCase(),
          )) {
        return false;
      }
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
      return [
        ...result.where((p) => p.canPurchase && p.isFeatured),
        ...result.where((p) => p.canPurchase && !p.isFeatured),
        ...result.where((p) => !p.canPurchase && p.isFeatured),
        ...result.where((p) => !p.canPurchase && !p.isFeatured),
      ];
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
    FocusScope.of(context).unfocus();
    _searchController.clear();
    setState(() {
      _filters = const CatalogFilterSelection();
      _planKind = '';
      _sort = 'popular';
    });
  }

  List<PackageCountry> get _countryOptions {
    final countries = <String, PackageCountry>{};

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

  Future<void> _showCatalogFilters() async {
    FocusScope.of(context).unfocus();
    final selected = await showCatalogFilterSheet(
      context,
      initialSelection: _filters,
      operators: _operators,
      countries: _countryOptions,
    );

    if (!mounted || selected == null) return;
    setState(() {
      _filters = selected;
      _planKind = '';
    });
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
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
            children: [
              if (_pricingIncomplete) ...[
                Row(
                  children: [
                    const Expanded(
                      child: Text('Some prices could not be verified.'),
                    ),
                    TextButton(
                      onPressed: () => _load(forceRefresh: true),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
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
              _brandHeader(),
              const SizedBox(height: 7),
              _catalogTitle(),
              const SizedBox(height: 7),
              _compactSearch(),
              const SizedBox(height: 8),
              _typeSelector(),
              const SizedBox(height: 8),
              _destinations(),
              const SizedBox(height: 7),
              _operatorSelector(),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Packages',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Sort packages',
                    padding: EdgeInsets.zero,
                    onSelected: (value) => setState(() => _sort = value),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'popular', child: Text('Popular')),
                      PopupMenuItem(value: 'data', child: Text('Most data')),
                      PopupMenuItem(
                        value: 'duration',
                        child: Text('Longest validity'),
                      ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(switch (_sort) {
                          'data' => 'Most data',
                          'duration' => 'Longest validity',
                          _ => 'Sort: Popular',
                        }, style: Theme.of(context).textTheme.labelMedium),
                        const Icon(Icons.arrow_drop_down, size: 18),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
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
                    '${_searchController.text}_${visible.length}_${_planKind}_${_sort}',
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth < 620 ||
                MediaQuery.textScalerOf(context).scale(12) > 16
            ? 1
            : constraints.maxWidth >= 1050
            ? 3
            : 2;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 7,
          children: [
            for (final package in visible)
              SizedBox(
                width: width,
                child: _OperatorPlanCard(
                  key: ValueKey(
                    '${package.provider}-${package.id}-${package.packageType}',
                  ),
                  package: package,
                  operator:
                      _operators
                          .where((item) => item.$2 == package.operatorKey)
                          .firstOrNull
                          ?.$1 ??
                      _publicOperator(package),
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    context.push('/packages/detail', extra: package);
                  },
                ),
              ),
          ],
        );
      },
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
    return Stack(
      children: [
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: IgnorePointer(
            child: Opacity(
              opacity: theme.brightness == Brightness.dark ? .35 : .45,
              child: Image.asset(
                'assets/images/dashboard/world_map.png',
                width: 145,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
        Padding(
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
        ),
      ],
    );
  }

  Widget _compactSearch() {
    final scheme = Theme.of(context).colorScheme;
    final count = _filters.activeCount + (_planKind.isEmpty ? 0 : 1);
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            contextMenuBuilder: (context, editableTextState) =>
                AdaptiveTextSelectionToolbar.buttonItems(
                  anchors: editableTextState.contextMenuAnchors,
                  buttonItems: editableTextState.contextMenuButtonItems,
                ),
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
            onChanged: _onSearchChanged,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search plans',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 36,
              ),
              isDense: true,
              filled: true,
              fillColor: scheme.surface,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 10,
                horizontal: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: 'Filters',
          child: OutlinedButton(
            onPressed: _showCatalogFilters,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              minimumSize: const Size(38, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.tune_rounded, size: 18),
                if (count > 0) Text(' $count'),
              ],
            ),
          ),
        ),
        if (count > 0 || _searchController.text.isNotEmpty)
          IconButton(
            tooltip: 'Clear all',
            onPressed: _clearFilters,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
      ],
    );
  }

  Widget _typeSelector() {
    final scheme = Theme.of(context).colorScheme;
    final selected = _planKind.isNotEmpty ? _planKind : _filters.packageType;
    return Row(
      children: [
        for (final type in const [
          ('All', '', Icons.grid_view_rounded),
          ('eSIM', 'esim', Icons.memory_rounded),
          ('SIM', 'simcard', Icons.sim_card_outlined),
          ('Data', 'data', Icons.layers_outlined),
          ('Daily', 'daily', Icons.calendar_today_outlined),
        ]) ...[
          if (type.$2.isNotEmpty) const SizedBox(width: 4),
          Expanded(
            child: Material(
              color: selected == type.$2
                  ? const Color(0xFF03A9F4)
                  : scheme.surface,
              shape: StadiumBorder(
                side: BorderSide(
                  color: selected == type.$2
                      ? const Color(0xFF03A9F4)
                      : scheme.outlineVariant,
                ),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => setState(() {
                  _planKind = const ['data', 'daily'].contains(type.$2)
                      ? type.$2
                      : '';
                  _filters = _filters.copyWith(
                    packageType: _planKind.isEmpty ? type.$2 : '',
                  );
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 3,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          type.$3,
                          size: 13,
                          color: selected == type.$2
                              ? Colors.white
                              : scheme.onSurface,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          type.$1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected == type.$2
                                ? Colors.white
                                : scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _destinations() {
    final theme = Theme.of(context);
    final available = _countryOptions.map((c) => c.code).toSet();
    final destinations = const [
      ('EU', 'Europe'),
      ('TR', 'Türkiye'),
      ('ES', 'Spain'),
      ('GB', 'UK'),
      ('US', 'USA'),
    ].where((item) => available.contains(item.$1)).toList();
    if (destinations.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Popular Destinations',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            TextButton(
              onPressed: _showCatalogFilters,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('View all', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final item in destinations) ...[
              if (item != destinations.first) const SizedBox(width: 5),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(
                    () => _filters = _filters.copyWith(
                      countryCode: _filters.countryCode == item.$1
                          ? ''
                          : item.$1,
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 5,
                      horizontal: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _filters.countryCode == item.$1
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Column(
                      children: [
                        _CatalogFlag(code: item.$1, region: '', size: 27),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.$2,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _operatorSelector() {
    final theme = Theme.of(context);
    final operators = _operators;
    final selected = operators
        .where((item) => item.$2 == _filters.operatorKey)
        .firstOrNull;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          isDense: true,
          padding: const EdgeInsets.symmetric(vertical: 9),
          value: selected?.$2 ?? '',
          style: theme.textTheme.labelMedium,
          items: [
            for (final item in operators)
              DropdownMenuItem(
                value: item.$2,
                child: Text(
                  item.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null)
              setState(() => _filters = _filters.copyWith(operatorKey: value));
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

class _OperatorPlanCard extends StatelessWidget {
  const _OperatorPlanCard({
    super.key,
    required this.package,
    required this.operator,
    required this.onTap,
  });
  final MobilePackage package;
  final String operator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final physical = package.packageType == 'simcard';
    final region = package.destinationKey.toLowerCase();
    final code = region == 'europe'
        ? 'EU'
        : region == 'turkey'
        ? 'TR'
        : region == 'global' || package.supportedCountries.length > 1
        ? ''
        : package.countryCode;
    final price = package.isPriceAvailable
        ? CurrencyController.instance.format(
            package.price,
            fromCurrency: package.currency,
          )
        : 'Contact Admin';
    final data = package.dataLabel
        .replaceAllMapped(
          RegExp(r'(GB|MB)\s+\1\b', caseSensitive: false),
          (m) => m[1]!,
        )
        .replaceAllMapped(
          RegExp(r'(\d)(GB|MB)\b', caseSensitive: false),
          (m) => '${m[1]} ${m[2]}',
        );
    final daily = _PackagesScreenState._isDaily(package);
    final premium = package.id.toUpperCase().contains('10MAX');
    final title = package.destination;
    final allowance = premium
        ? '1 GB / Day'
        : daily && !data.toLowerCase().contains('day')
        ? '$data / Day'
        : data;
    const accent = Color(0xFF03A9F4);
    final dark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          if (!dark)
            BoxShadow(
              color: const Color(0xFF124B79).withValues(alpha: .12),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 102,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const CustomPaint(painter: _CatalogBluePanelPainter()),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(7, 7, 15, 5),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _CatalogOperatorLogo(
                              operator: operator,
                              height: 27,
                            ),
                            const SizedBox(height: 3),
                            Image.asset(
                              physical
                                  ? 'assets/images/dashboard/buy_sim.png'
                                  : 'assets/images/dashboard/buy_esim.png',
                              width: 48,
                              height: 48,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Icon(
                                physical
                                    ? Icons.sim_card_rounded
                                    : Icons.memory_rounded,
                                size: 37,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 5, 8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            allowance,
                            style: TextStyle(
                              fontSize: 29,
                              height: 1.05,
                              letterSpacing: -.9,
                              fontWeight: FontWeight.w900,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            _CatalogFlag(code: code, region: region, size: 17),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                package.validityLabel,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                          ],
                        ),
                        if (premium) ...[
                          const SizedBox(height: 3),
                          Text(
                            '10 Mbps · Daily Unlimited',
                            maxLines: 2,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: scheme.outlineVariant,
                  ),
                ),
                SizedBox(
                  width: 91,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(5, 7, 7, 7),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _tag(
                          context,
                          physical ? 'SIM' : 'eSIM',
                          icon: physical
                              ? Icons.sim_card_outlined
                              : Icons.memory_rounded,
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            price,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: onTap,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 34),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    package.canPurchase
                                        ? Icons.shopping_cart_outlined
                                        : Icons.info_outline,
                                    size: 15,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    package.canPurchase ? 'Order' : 'Details',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tag(BuildContext context, String text, {IconData? icon}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: scheme.primary),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogBluePanelPainter extends CustomPainter {
  const _CatalogBluePanelPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..cubicTo(w * .64, h * .18, w * .92, h * .77, w * .59, h)
      ..lineTo(0, h)
      ..close();
    final rect = Offset.zero & size;
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFFB5F2FF), Color(0xFF23B9F0), Color(0xFF00549C)],
          stops: [0, .44, 1],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipPath(path);
    for (var i = 0; i < 3; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * .43, h * .79),
          width: w * (.52 + i * .14),
          height: h * (.12 + i * .05),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0xFF9BF9FF).withValues(alpha: .45 - i * .1),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CatalogBluePanelPainter oldDelegate) => false;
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
    final normalized = code.toLowerCase();
    final local = const {'eu', 'tr', 'us', 'de', 'es', 'fr', 'gb', 'it'};
    if (!local.contains(normalized)) {
      return PackageDestinationVisual(
        code: code,
        destinationKey: region,
        size: size,
      );
    }
    return ClipOval(
      child: Image.asset(
        'assets/images/dashboard/flag_$normalized.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => PackageDestinationVisual(
          code: code,
          destinationKey: region,
          size: size,
        ),
      ),
    );
  }
}

class _CatalogOperatorLogo extends StatelessWidget {
  const _CatalogOperatorLogo({required this.operator, this.height = 18});
  final double height;
  final String operator;
  @override
  Widget build(BuildContext context) {
    final name = operator.toLowerCase();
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
    if (asset == null)
      return Text(
        operator,
        maxLines: 2,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11,
          color: Color(0xFF073254),
          fontWeight: FontWeight.w800,
        ),
      );
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
      ),
      child: SvgPicture.asset(
        'assets/branding/operator_$asset.svg',
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        semanticsLabel: operator,
      ),
    );
  }
}
