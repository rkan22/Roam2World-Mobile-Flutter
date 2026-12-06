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
              if (_catalogIncomplete) ...[
                const Text('Some catalog sources are temporarily unavailable. Pull to refresh.'),
                const SizedBox(height: 8),
              ],
              if (_showingStaleData) ...[
                const _StaleDataBanner(),
                const SizedBox(height: 14),
              ],
              _brandHeader(),
              const SizedBox(height: 12),
              _catalogTitle(),
              const SizedBox(height: 12),
              _typeSelector(),
              const SizedBox(height: 10),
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
                    '${visible.length} plans',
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 620 ||
                MediaQuery.textScalerOf(context).scale(12) > 16
            ? 1 : constraints.maxWidth >= 1050 ? 3 : 2;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final package in visible)
              SizedBox(
                width: width,
                child: _OperatorPlanCard(
                  key: ValueKey('${package.provider}-${package.id}-${package.packageType}'),
                  package: package,
                  operator: _operators.where((item) => item.$2 == package.operatorKey)
                      .firstOrNull?.$1 ?? _publicOperator(package),
                  onTap: () => context.push('/packages/detail', extra: package),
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
          right: 0, top: 0, bottom: 0,
          child: IgnorePointer(child: Opacity(
            opacity: theme.brightness == Brightness.dark ? .35 : .45,
            child: Image.asset('assets/images/dashboard/world_map.png',
                width: 145, fit: BoxFit.contain),
          )),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Catalog', style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900, letterSpacing: -.5)),
              Text('Browse eSIM & SIM plans', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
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
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _operators.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final item = _operators[index];
          return ChoiceChip(
            label: Text(item.$1),
            selected: _filters.operatorKey == item.$2,
            showCheckmark: false,
            labelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
              color: _filters.operatorKey == item.$2
                  ? theme.colorScheme.primary : theme.colorScheme.onSurface),
            onSelected: (_) => setState(() =>
                _filters = _filters.copyWith(operatorKey: item.$2)),
          );
        },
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
  const _OperatorPlanCard({super.key, required this.package,
      required this.operator, required this.onTap});
  final MobilePackage package;
  final String operator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final physical = package.packageType == 'simcard';
    final region = package.destinationKey.toLowerCase();
    final code = region == 'europe' ? 'EU' : region == 'turkey' ? 'TR' :
        region == 'global' || package.supportedCountries.length > 1
            ? '' : package.countryCode;
    final price = package.isPriceAvailable
        ? CurrencyController.instance.format(package.price, fromCurrency: package.currency)
        : 'Contact Admin';
    final data = package.dataLabel.replaceAllMapped(
        RegExp(r'(GB|MB)\s+\1\b', caseSensitive: false), (m) => m[1]!);
    final cleanData = data.replaceAllMapped(
        RegExp(r'(\d)(GB|MB)\b', caseSensitive: false),
        (m) => '${m[1]} ${m[2]}');
    final countries = package.supportedCountries.where((c) => c.code.isNotEmpty).toList();
    final accent = const Color(0xFF03A9F4);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: dark ? null : [
          BoxShadow(color: Colors.black.withValues(alpha: .07),
            blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipPath(
          clipper: _CatalogWaveClipper(),
          child: Container(
            height: 72,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
            decoration: const BoxDecoration(gradient: LinearGradient(
              colors: [Color(0xFF00588E), Color(0xFF08A4C9), Color(0xFF00688E)],
              begin: Alignment.topLeft, end: Alignment.bottomRight,
            )),
            child: Row(children: [
              Expanded(child: Align(alignment: Alignment.centerLeft,
                child: _CatalogOperatorLogo(operator: operator, onHeader: true))),
              const SizedBox(width: 8),
              Flexible(child: Text(operator, maxLines: 2, overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15))),
            ]),
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(height: 49, child: FittedBox(
                  fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                  child: Text(cleanData, style: TextStyle(fontSize: 42,
                    fontWeight: FontWeight.w900, letterSpacing: -1.6, color: scheme.onSurface)),
                )),
                const SizedBox(height: 5),
                Row(children: [
                  _CatalogFlag(code: code, region: region),
                  const SizedBox(width: 7),
                  Expanded(child: Text(package.destination, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                ]),
              ])),
              Image.asset(physical ? 'assets/images/dashboard/buy_sim.png'
                  : 'assets/images/dashboard/buy_esim.png',
                width: 76, height: 76, fit: BoxFit.contain,
                semanticLabel: physical ? 'Physical SIM' : 'eSIM'),
            ]),
            const SizedBox(height: 13),
            Container(
              height: 78,
              decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                _metric(context, Icons.storage_rounded, 'DATA', cleanData, const Color(0xFFF08A22)),
                _metricDivider(scheme),
                _metric(context, Icons.cell_tower_rounded, 'NETWORK', '—', const Color(0xFF963DDF)),
                _metricDivider(scheme),
                _metric(context, Icons.calendar_month_outlined, 'VALIDITY', package.validityLabel, accent),
                _metricDivider(scheme),
                _metric(context, Icons.sim_card_outlined, 'TYPE', physical ? 'SIM' : 'eSIM', const Color(0xFF42A95A)),
              ]),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(colors: dark
                  ? [const Color(0xFF26364B), const Color(0xFF173D55)]
                  : [const Color(0xFFFFEED8), const Color(0xFFE2E9FF)])),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(height: 30, child: FittedBox(fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(price, style: TextStyle(fontSize: 27,
                      fontWeight: FontWeight.w900, color: scheme.onSurface)))),
                  Text('Your price', style: theme.textTheme.bodySmall),
                ])),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: onTap,
                  style: FilledButton.styleFrom(backgroundColor: accent,
                    foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                  icon: Icon(package.canPurchase ? Icons.shopping_cart_outlined : Icons.info_outline, size: 18),
                  label: Text(package.canPurchase ? 'Order' : 'Details',
                    style: const TextStyle(fontWeight: FontWeight.w800))),
              ]),
            ),
            const SizedBox(height: 12),
            Text('COVERAGE', style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SizedBox(height: 32, child: Row(children: [
              if (countries.isEmpty)
                Text('See details', style: theme.textTheme.bodySmall),
              for (final c in countries.take(4)) ...[
                _CatalogFlag(code: c.code, region: ''), const SizedBox(width: 5),
              ],
              if (countries.length > 4)
                Text('+${countries.length - 4}', style: theme.textTheme.labelMedium),
            ])),
          ]),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        Align(alignment: Alignment.centerRight,
          child: TextButton(onPressed: onTap,
            child: const Text('Network details ›', style: TextStyle(fontWeight: FontWeight.w800)))),
      ]),
    );
  }

  Widget _metric(BuildContext context, IconData icon, String label, String value, Color color) {
    final theme = Theme.of(context);
    return Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: color, size: 23),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, child: Text(label,
          style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700))),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, child: Text(value,
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
      ])));
  }

  Widget _metricDivider(ColorScheme scheme) =>
      Container(width: 1, height: 54, color: scheme.outlineVariant);
}

class _CatalogWaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height - 9)
    ..cubicTo(size.width * .28, size.height - 27,
      size.width * .38, size.height + 10, size.width * .66, size.height - 8)
    ..quadraticBezierTo(size.width * .90, size.height - 24, size.width, size.height - 8)
    ..lineTo(size.width, 0)
    ..close();

  @override
  bool shouldReclip(covariant _CatalogWaveClipper oldClipper) => false;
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
  const _CatalogFlag({required this.code, required this.region});
  final String code, region;

  @override
  Widget build(BuildContext context) {
    final normalized = code.toLowerCase();
    final local = const {'eu', 'tr', 'us', 'de', 'es', 'fr', 'gb', 'it'};
    if (!local.contains(normalized)) {
      return PackageDestinationVisual(code: code, destinationKey: region, size: 32);
    }
    return ClipOval(
      child: Image.asset('assets/images/dashboard/flag_$normalized.png',
        width: 32, height: 32, fit: BoxFit.cover,
        errorBuilder: (_, _, _) => PackageDestinationVisual(
          code: code, destinationKey: region, size: 32),
      ),
    );
  }
}

class _CatalogOperatorLogo extends StatelessWidget {
  const _CatalogOperatorLogo({required this.operator, this.onHeader = false});
  final String operator;
  final bool onHeader;
  @override
  Widget build(BuildContext context) {
    final name = operator.toLowerCase();
    final asset = name.contains('vodafone') ? 'vodafone'
        : name.contains('orange') && !name.contains('masorange') ? 'orange'
        : name.contains('kpn') ? 'kpn'
        : name.contains('movistar') ? 'movistar'
        : name.contains('pluscell') ? 'pluscell'
        : name.contains('ctexcel') ? 'ctexcel'
        : name.contains('masorange') ? 'masorange'
        : name.contains('telekom') || name == 't.t turkey' ? 'turktelekom'
        : name == 'ee' || name == 'e.e' ? 'ee' : null;
    if (asset == null) return Text(operator, maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10, color: onHeader ? Colors.white : null));
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(color: Colors.white,
          borderRadius: BorderRadius.circular(4)),
      child: SvgPicture.asset('assets/branding/operator_$asset.svg',
        fit: BoxFit.contain, alignment: Alignment.centerLeft,
        semanticsLabel: operator),
    );
  }
}
