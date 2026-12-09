import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/routing/app_role.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../shared/widgets/package_destination_visual.dart';
import '../auth/auth_repository.dart';
import '../../shared/widgets/currency_switcher_button.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/content_state.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';
import '../../shared/widgets/r2w_toast.dart';
import 'esim_catalog.dart';
import 'esims_repository.dart';
import 'widgets/esim_display_helpers.dart';

class EsimsScreen extends StatefulWidget {
  const EsimsScreen({super.key});

  @override
  State<EsimsScreen> createState() => _EsimsScreenState();
}

class _EsimsScreenState extends State<EsimsScreen> {
  final _repository = EsimsRepository();
  final _searchController = TextEditingController();
  final tabs = const ['All', 'Active', 'Expired', 'Installed'];

  Timer? _searchTimer;
  AppRole _role = AppRole.unknown;
  int _requestId = 0;
  List<MobileEsim> _summaryEsims = const [];
  bool _summaryLoaded = false;
  int? _stockTotal;
  int selectedTab = 0;
  int _page = 0;
  static const _pageSize = 10;
  String _operator = '';
  String _kind = '';
  bool _loading = true;
  String? _error;
  List<MobileEsim> _esims = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadRole();
    PushNotificationService.instance.refreshUnreadCount();
  }

  Future<void> _loadRole() async {
    try {
      final profile = await AuthRepository().readStoredProfile();
      if (mounted) setState(() => _role = parseAppRole(profile?.role));
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 450), _load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _repository.fetchOwnedInventory();
      if (!mounted || requestId != _requestId) return;
      final term = _searchController.text.trim().toLowerCase();
      final visible = result.esims.where((e) {
        if (_operator.isNotEmpty && _publicOperator(e) != _operator)
          return false;
        if (_kind == 'sim' && !e.isPhysical) return false;
        if (_kind == 'esim' && !e.isExplicitEsim) return false;
        final status = e.status.toLowerCase();
        if (selectedTab == 1 && status != 'active' && status != 'activated')
          return false;
        if (selectedTab == 2 && status != 'expired') return false;
        if (selectedTab == 3 &&
            status != 'installed' &&
            e.installStatus.toLowerCase() != 'installed')
          return false;
        return term.isEmpty ||
            [
              e.iccid,
              e.mobileNumber,
              e.customerName,
              e.packageName,
            ].any((v) => v.toLowerCase().contains(term));
      }).toList();
      setState(() {
        _summaryEsims = result.esims;
        _stockTotal = result.stockTotal;
        _summaryLoaded = true;
        _esims = visible;
        _page = 0;
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() => _error = 'Inventory could not be loaded.');
    } finally {
      if (mounted && requestId == _requestId) setState(() => _loading = false);
    }
  }

  int get _activeCount => _summaryEsims.where((e) {
    final value = e.status.toLowerCase();
    return value == 'active' || value == 'activated';
  }).length;

  int get _readyCount => _summaryEsims.where((e) => e.hasQr).length;

  String _publicOperator(MobileEsim esim) {
    final name = '${esim.packageName} ${esim.provider}'.toLowerCase();
    for (final entry in const [
      ('masorange', 'MasOrange'),
      ('llamaya', 'Llamaya'),
      ('ctexcel', 'CTExcel'),
      ('movistar', 'Movistar'),
      ('vodafone', 'Vodafone'),
      ('kpn', 'KPN'),
      ('telekom', 'Türk Telekom'),
      ('pluscell', 'Pluscell'),
      ('orange', 'Orange'),
    ]) {
      if (name.contains(entry.$1)) return entry.$2;
    }
    return 'Other';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final operators = _summaryEsims.map(_publicOperator).toSet().toList()
      ..sort();
    final pageCount = (_esims.length / _pageSize).ceil();
    final pageRows = _esims.skip(_page * _pageSize).take(_pageSize).toList();
    return Scaffold(
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 2),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
            children: [
              _header(context),
              const SizedBox(height: 10),
              Text(
                'CONNECTIVITY INVENTORY',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.primary,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'My SIMs & eSIMs',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                'Manage purchased lines, usage and validity.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in [
                      ('Loaded', _summaryEsims.length, AppColors.primary),
                      if (_stockTotal != null)
                        ('SIM stock', _stockTotal!, AppColors.primary),
                      ('In use', _activeCount, AppColors.success),
                      ('QR Ready', _readyCount, AppColors.sky),
                      (
                        'Expired',
                        _summaryEsims
                            .where((e) => e.status.toLowerCase() == 'expired')
                            .length,
                        AppColors.warning,
                      ),
                      (
                        'No name',
                        _summaryEsims
                            .where((e) => e.customerName.trim().isEmpty)
                            .length,
                        scheme.onSurfaceVariant,
                      ),
                    ])
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: item.$3.withValues(alpha: .09),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          '${item.$1}  ${_summaryLoaded ? item.$2 : '—'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: item.$3,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Material(
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  onChanged: _onSearchChanged,
                                  onTapOutside: (_) =>
                                      FocusScope.of(context).unfocus(),
                                  contextMenuBuilder: (context, state) =>
                                      AdaptiveTextSelectionToolbar.buttonItems(
                                        anchors: state.contextMenuAnchors,
                                        buttonItems:
                                            state.contextMenuButtonItems,
                                      ),
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                    hintText:
                                        'Search ICCID, MSISDN or customer',
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      size: 18,
                                    ),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      vertical: 10,
                                      horizontal: 8,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'eSIM history',
                                onPressed: () {
                                  FocusScope.of(context).unfocus();
                                  context.push('/esims/history');
                                },
                                icon: const Icon(Icons.history_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (final kind in const [
                                ('', 'All'),
                                ('esim', 'eSIM'),
                                ('sim', 'SIM'),
                              ]) ...[
                                if (kind.$1.isNotEmpty)
                                  const SizedBox(width: 5),
                                Expanded(
                                  child: ChoiceChip(
                                    label: Center(child: Text(kind.$2)),
                                    selected: _kind == kind.$1,
                                    showCheckmark: false,
                                    labelPadding: EdgeInsets.zero,
                                    onSelected: (_) {
                                      setState(() => _kind = kind.$1);
                                      _load();
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _inventoryFilter<int>(
                                  value: selectedTab,
                                  items: [
                                    for (var i = 0; i < tabs.length; i++)
                                      DropdownMenuItem(
                                        value: i,
                                        child: Text(
                                          i == 0 ? 'All Status' : tabs[i],
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() => selectedTab = value);
                                    _load();
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _inventoryFilter<String>(
                                  value: operators.contains(_operator)
                                      ? _operator
                                      : '',
                                  items: [
                                    const DropdownMenuItem(
                                      value: '',
                                      child: Text('All Operators'),
                                    ),
                                    for (final operator in operators)
                                      DropdownMenuItem(
                                        value: operator,
                                        child: Text(operator),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() => _operator = value);
                                    _load();
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: scheme.outlineVariant),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: ContentLoadingState(
                          label: 'Loading inventory...',
                        ),
                      )
                    else if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: ContentErrorState(
                          message: _error!,
                          onRetry: _load,
                        ),
                      )
                    else if (_esims.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: ContentEmptyState(
                          icon: Icons.sim_card_outlined,
                          title: 'No SIMs found',
                          message: _kind.isEmpty
                              ? 'Try another search or status filter.'
                              : 'No records with this verified line type in the loaded inventory.',
                          actionLabel: 'Clear filters',
                          onAction: () {
                            _searchController.clear();
                            setState(() {
                              selectedTab = 0;
                              _operator = '';
                              _kind = '';
                            });
                            _load();
                          },
                        ),
                      )
                    else ...[
                      for (var index = 0; index < pageRows.length; index++) ...[
                        _EsimCard(
                          esim: pageRows[index],
                          onTap: () {
                            FocusScope.of(context).unfocus();
                            final line = pageRows[index];
                            if (line.isSupplemental) {
                              _showPhysicalDetails(line);
                            } else {
                              context.push('/esims/detail', extra: line);
                            }
                          },
                        ),
                        Divider(
                          height: 1,
                          indent: 10,
                          endIndent: 10,
                          color: scheme.outlineVariant,
                        ),
                      ],
                      if (pageCount > 1)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              OutlinedButton(
                                onPressed: _page == 0
                                    ? null
                                    : () => setState(() => _page--),
                                child: const Text('Prev'),
                              ),
                              Text(
                                '${_page + 1} / $pageCount',
                                style: theme.textTheme.labelMedium,
                              ),
                              OutlinedButton(
                                onPressed: _page + 1 >= pageCount
                                    ? null
                                    : () => setState(() => _page++),
                                child: const Text('Next'),
                              ),
                            ],
                          ),
                        ),
                    ],
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _role == AppRole.dealer
                                  ? 'Dealer inventory'
                                  : _role == AppRole.reseller
                                  ? 'Reseller inventory'
                                  : 'eSIM inventory',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            '${_esims.length} of ${_summaryEsims.length} loaded',
                            style: theme.textTheme.labelSmall,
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
      ),
    );
  }

  Future<void> _showPhysicalDetails(MobileEsim line) async {
    Map<String, dynamic>? tracking;
    bool busy = false;
    String? error;
    final canTrack = line.capabilities['tracking_workspace_request'] is Map;
    final canReadLlamaya =
        line.source == 'activationsim_physical' &&
        line.capabilities['live_usage_request'] is Map;
    String usage(dynamic value) {
      final number = double.tryParse('$value');
      return number != null && number.isFinite && number >= 0
          ? '${number.toStringAsFixed(2)} GB'
          : 'Not available';
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          Future<void> read({required bool refresh}) async {
            if (busy) return;
            update(() {
              busy = true;
              error = null;
            });
            try {
              final result = canReadLlamaya
                  ? await _repository.fetchLlamayaOwnedUsage(line)
                  : await _repository.fetchPhysicalTracking(
                      line,
                      refresh: refresh,
                    );
              if (context.mounted) update(() => tracking = result);
            } catch (_) {
              if (context.mounted)
                update(() => error = 'Verified tracking is unavailable.');
            } finally {
              if (context.mounted) update(() => busy = false);
            }
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Physical SIM',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    ListTile(
                      title: Text(esimDisplayPackageName(line.packageName)),
                      subtitle: Text(esimDisplayStatus(line.status)),
                    ),
                    ListTile(
                      title: const Text('ICCID'),
                      subtitle: SelectableText(line.iccid),
                    ),
                    ListTile(
                      title: const Text('Customer'),
                      subtitle: Text(
                        line.customerName.isEmpty
                            ? 'Not reported'
                            : line.customerName,
                      ),
                    ),
                    if (line.mobileNumber.isNotEmpty ||
                        tracking?['phone_number'] != null)
                      ListTile(
                        title: const Text('Mobile number'),
                        subtitle: SelectableText(
                          line.mobileNumber.isNotEmpty
                              ? line.mobileNumber
                              : '${tracking?['phone_number']}',
                        ),
                      ),
                    if (line.validityDays != null)
                      ListTile(
                        title: const Text('Validity'),
                        subtitle: Text('${line.validityDays} days'),
                      ),
                    if (canReadLlamaya) ...[
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => read(refresh: false),
                        icon: const Icon(Icons.sync_rounded),
                        label: const Text('Check operator status'),
                      ),
                      if (busy) const LinearProgressIndicator(),
                      if (error != null) Text(error!),
                      if (tracking != null) ...[
                        ListTile(
                          title: const Text('Verified operator status'),
                          trailing: Text(
                            '${tracking!['line_status'] ?? 'Not available'}',
                          ),
                        ),
                        const Text(
                          'Verified package usage is not available for this record.',
                        ),
                      ],
                    ],
                    if (canTrack) ...[
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => read(refresh: false),
                        icon: const Icon(Icons.history_rounded),
                        label: const Text('Check tracking status'),
                      ),
                      if (tracking?['usage_query_enabled'] == true)
                        FilledButton.icon(
                          onPressed: busy ? null : () => read(refresh: true),
                          icon: const Icon(Icons.sync_rounded),
                          label: const Text('Refresh verified usage'),
                        ),
                      if (busy) const LinearProgressIndicator(),
                      if (error != null) Text(error!),
                      if (tracking != null) ...[
                        if (tracking!['usage_verified'] == true) ...[
                          for (final entry in const [
                            ('Total', 'total_gb'),
                            ('Used', 'used_gb'),
                            ('Remaining', 'remaining_gb'),
                          ])
                            ListTile(
                              title: Text(entry.$1),
                              trailing: Text(usage(tracking![entry.$2])),
                            ),
                          Text(
                            tracking!['usage_source'] == 'live'
                                ? 'Live verified reading'
                                : 'Stored verified reading',
                          ),
                          if (tracking!['usage_checked_at'] != null)
                            Text('Checked: ${tracking!['usage_checked_at']}'),
                        ] else
                          const Text(
                            'No verified usage measurement available.',
                          ),
                        if (tracking!['usage_query_enabled'] != true)
                          const Text(
                            'Live tracking is not approved for this line.',
                          ),
                      ],
                    ],
                    const Text('No purchase is submitted from this screen.'),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _inventoryFilter<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          style: theme.textTheme.labelMedium,
          isDense: true,
          padding: const EdgeInsets.symmetric(vertical: 9),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: [
        _SquareIconButton(
          icon: Icons.menu_rounded,
          onTap: () {
            FocusScope.of(context).unfocus();
            showR2WWorkspaceMenu(context, _role);
          },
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
              FocusScope.of(context).unfocus();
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
          onTap: () {
            FocusScope.of(context).unfocus();
            context.push('/profile');
          },
        ),
      ],
    );
  }
}

class _EsimCard extends StatelessWidget {
  const _EsimCard({required this.esim, required this.onTap});
  final MobileEsim esim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = esim.status.toLowerCase();
    final active = status == 'active' || status == 'activated';
    final expired = status == 'expired';
    final installed =
        status == 'installed' ||
        esim.installStatus.toLowerCase() == 'installed';
    final statusLabel = esimDisplayStatus(
      active || expired
          ? status
          : installed
          ? 'installed'
          : esim.hasQr &&
                const [
                  'ready',
                  'ready_to_install',
                  'qr_ready',
                  'provisioned',
                ].contains(status)
          ? 'ready_to_install'
          : status,
    );
    final color = active
        ? AppColors.success
        : expired
        ? AppColors.warning
        : AppColors.primary;
    final name = esimDisplayPackageName(esim.packageName);
    final nameData = RegExp(
      r'\b\d+(?:\.\d+)?\s*(?:GB|MB|TB)\b',
      caseSensitive: false,
    ).firstMatch(name)?.group(0);
    final nameDuration = RegExp(
      r'\b\d+\s*(?:days?|d)\b',
      caseSensitive: false,
    ).firstMatch(name)?.group(0);
    final data = esim.dataGb != null
        ? '${esim.dataGb!.toStringAsFixed(esim.dataGb! % 1 == 0 ? 0 : 2)} GB'
        : nameData;
    final duration = esim.validityDays != null
        ? '${esim.validityDays} days'
        : nameDuration;
    final firstMetric = [
      if (nameData != null) name.indexOf(nameData),
      if (nameDuration != null) name.indexOf(nameDuration),
    ].fold<int>(name.length, (a, b) => a < b ? a : b);
    final prefix = name
        .substring(0, firstMetric)
        .replaceFirst(RegExp(r'[\s,·|:/–—-]+$'), '')
        .trim();
    final title = prefix.isNotEmpty
        ? prefix
        : esimDisplayPackageName(esim.provider);
    final destination = esim.packageName.toLowerCase();
    final flagCode = RegExp(r'\b(europe|eu)\b').hasMatch(destination)
        ? 'EU'
        : RegExp(r'\b(turkey|türkiye|turkiye)\b').hasMatch(destination)
        ? 'TR'
        : RegExp(r'\b(spain|españa)\b').hasMatch(destination)
        ? 'ES'
        : RegExp(r'\b(uk|united kingdom)\b').hasMatch(destination)
        ? 'GB'
        : RegExp(r'\b(usa|united states)\b').hasMatch(destination)
        ? 'US'
        : '';
    final usage = esim.hasUsageSnapshot;
    final remaining = usage ? esim.remainingMb! / 1024 : 0.0;
    final total = usage ? (esim.remainingMb! + esim.usedMb!) / 1024 : 0.0;
    final fraction = usage
        ? (remaining / total).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final logo = _EsimOperatorLogo(
      packageName: esim.packageName,
      provider: esim.provider,
    );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            if (flagCode.isNotEmpty) ...[
              PackageDestinationVisual(
                code: flagCode,
                destinationKey: flagCode == 'EU' ? 'europe' : '',
                size: 15,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                [if (data != null) data, if (duration != null) duration].isEmpty
                    ? 'Details unavailable'
                    : [
                        if (data != null) data,
                        if (duration != null) duration,
                      ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
    final customer = Text(
      esim.customerName.isEmpty
          ? 'Customer: Not reported'
          : 'Customer: ${esim.customerName}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall,
    );
    final iccidRow = Row(
      children: [
        Expanded(
          child: Text(
            esim.iccid.isEmpty ? 'ICCID pending' : esim.iccid,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (esim.iccid.isNotEmpty)
          Tooltip(
            message: 'Copy ICCID',
            child: InkWell(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: esim.iccid));
                if (context.mounted) R2WToast.info(context, 'ICCID copied.');
              },
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(
                  Icons.copy_rounded,
                  size: 14,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
      ],
    );
    final iccid = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [iccidRow, if (esim.mobileNumber.isNotEmpty)
        Text('MSISDN: ${esim.mobileNumber}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall)],
    );
    final usageView = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (usage) ...[
          Text(
            '${remaining.toStringAsFixed(2)} / ${total.toStringAsFixed(2)} GB left',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 5,
              color: scheme.primary,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 2),
          Text('Stored usage', style: theme.textTheme.labelSmall),
        ] else
          Text('Usage in details', style: theme.textTheme.labelSmall),
      ],
    );
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        statusLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (esim.hasQr)
          IconButton(
            tooltip: 'Installation details',
            onPressed: onTap,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            icon: Icon(
              Icons.qr_code_2_rounded,
              size: 19,
              color: scheme.primary,
            ),
          ),
        IconButton(
          tooltip: 'Manage',
          onPressed: onTap,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 44),
          icon: Icon(
            Icons.chevron_right_rounded,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return Material(
      color: scheme.surface,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 750 &&
                  MediaQuery.textScalerOf(context).scale(12) <= 16) {
                return Row(
                  children: [
                    logo,
                    const SizedBox(width: 10),
                    Expanded(flex: 3, child: identity),
                    const SizedBox(width: 10),
                    Expanded(flex: 4, child: iccid),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: customer),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: usageView),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 108,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: badge,
                      ),
                    ),
                    actions,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  logo,
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: identity),
                            const SizedBox(width: 4),
                            Flexible(child: badge),
                          ],
                        ),
                        iccid,
                        Row(
                          children: [
                            Expanded(child: customer),
                            if (esim.hasQr)
                              Tooltip(
                                message: 'Installation details',
                                child: InkWell(
                                  onTap: onTap,
                                  child: Padding(
                                    padding: const EdgeInsets.all(5),
                                    child: Icon(
                                      Icons.qr_code_2_rounded,
                                      size: 17,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (usage) ...[const SizedBox(height: 3), usageView],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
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

class _EsimOperatorLogo extends StatelessWidget {
  const _EsimOperatorLogo({required this.packageName, required this.provider});
  final String packageName;
  final String provider;

  @override
  Widget build(BuildContext context) {
    final name = '$packageName $provider'.toLowerCase();
    final brand = name.contains('masorange') || name.contains('tiekom')
        ? ('MasOrange', 'masorange')
        : name.contains('llamaya') || name.contains('lyca')
        ? ('Llamaya', 'llamaya')
        : name.contains('ctexcel')
        ? ('CTExcel', 'ctexcel')
        : name.contains('movistar')
        ? ('Movistar', 'movistar')
        : name.contains('vodafone')
        ? ('Vodafone', 'vodafone')
        : name.contains('kpn')
        ? ('KPN', 'kpn')
        : name.contains('telekom') || name.contains('t.t turkey')
        ? ('Türk Telekom', 'turktelekom')
        : name.contains('pluscell') || name.contains('balcell')
        ? ('Pluscell', 'pluscell')
        : name.contains('orange')
        ? ('Orange', 'orange')
        : ('', '');
    final label = brand.$1;
    final asset = brand.$2;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: asset.isEmpty ? scheme.surfaceContainerHighest : Colors.white,
        borderRadius: BorderRadius.circular(7),
      ),
      child: asset.isEmpty
          ? Icon(Icons.language_rounded, color: scheme.primary, size: 24)
          : SvgPicture.asset(
              'assets/branding/operator_$asset.svg',
              fit: BoxFit.contain,
              semanticsLabel: label,
              errorBuilder: (_, _, _) => Center(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF073254),
                  ),
                ),
              ),
            ),
    );
  }
}
