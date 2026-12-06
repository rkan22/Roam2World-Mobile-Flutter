import 'package:flutter/material.dart';

import '../../shared/widgets/animated_metric_value.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_exception.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../core/routing/app_role.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';
import '../../shared/widgets/currency_switcher_button.dart';
import '../auth/auth_repository.dart';
import 'dashboard_data.dart';
import 'dashboard_repository.dart';
import 'dashboard_topup_sheet.dart';

class PartnerBusinessDashboardScreen extends StatefulWidget {
  const PartnerBusinessDashboardScreen({
    super.key,
    required this.role,
    required this.repository,
  });

  final AppRole role;
  final DashboardRepository repository;

  @override
  State<PartnerBusinessDashboardScreen> createState() =>
      _PartnerBusinessDashboardScreenState();
}

class _PartnerBusinessDashboardScreenState
    extends State<PartnerBusinessDashboardScreen>
    with WidgetsBindingObserver {
  DashboardData? _data;
  Object? _error;
  bool _loading = true;
  bool _refreshing = false;
  bool _balanceVisible = true;
  String _period = '30d';
  String _displayName = '';
  int _requestRevision = 0;

  static const _periods = <(String, String)>[
    ('today', 'Today'),
    ('7d', '7 days'),
    ('30d', '30 days'),
    ('month', 'This month'),
    ('all', 'All time'),
  ];

  bool get _isDealer => widget.role == AppRole.dealer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _loadDisplayName();
    PushNotificationService.instance.refreshUnreadCount();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      PushNotificationService.instance.refreshUnreadCount();
    }
  }

  Future<void> _loadDisplayName() async {
    try {
      final profile = await AuthRepository().readStoredProfile();
      if (mounted) {
        setState(() => _displayName = profile?.displayName?.trim() ?? '');
      }
    } catch (_) {
      // Greeting remains generic if stored profile is unavailable.
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final revision = ++_requestRevision;
    if (mounted) {
      setState(() {
        _loading = _data == null;
        _error = null;
      });
    }
    try {
      final data = await widget.repository.fetchDashboard(
        forceRefresh: forceRefresh,
        period: _period,
      );
      if (!mounted || revision != _requestRevision) return;
      setState(() {
        _data = data;
        _error = null;
      });
    } catch (error) {
      if (!mounted || revision != _requestRevision) return;
      setState(() => _error = error);
    } finally {
      if (mounted && revision == _requestRevision) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refreshDashboard() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    widget.repository.invalidateCache();
    try {
      await _load(forceRefresh: true);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _selectPeriod(String value) async {
    if (_period == value) return;
    setState(() {
      _period = value;
      _loading = true;
    });
    await _load(forceRefresh: true);
  }

  Future<void> _openTopUp(String currency) async {
    final submitted = await showDashboardTopUpSheet(
      context,
      currency: currency.trim().isEmpty ? 'USD' : currency,
    );
    if (submitted == true && mounted) {
      await _refreshDashboard();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _data == null) {
      return const ContentLoadingState(label: 'Loading your dashboard...');
    }
    if (_error != null && _data == null) {
      return ContentErrorState(
        message: _error is ApiException
            ? (_error! as ApiException).message
            : 'Dashboard could not be loaded.',
        onRetry: _refreshDashboard,
      );
    }

    final data = _data!;
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshDashboard,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _header(),
            const SizedBox(height: 12),
            _welcome(),
            if (_error != null) ...[const SizedBox(height: 12), _inlineError()],
            if (_isLowBalance(data)) ...[
              const SizedBox(height: 12),
              _lowBalanceBanner(data),
            ],
            const SizedBox(height: 14),
            _operationsCard(data),
            const SizedBox(height: 14),
            _quickActions(),
            const SizedBox(height: 14),
            _kpiGrid(data),
            const SizedBox(height: 14),
            _recentOrders(data),
            const SizedBox(height: 14),
            _actionCenter(),
            if (!_isDealer) ...[
              const SizedBox(height: 14),
              _resellerManagement(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final theme = Theme.of(context);
    return Row(
      children: [
        _SquareIconButton(
          icon: Icons.menu_rounded,
          onTap: () => showR2WWorkspaceMenu(context, widget.role),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                const Icon(Icons.public_rounded, color: Color(0xFF03A9F4), size: 32),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Roam2World', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                    Text('BUSINESS', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 3, fontWeight: FontWeight.w800)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        const CurrencySwitcherButton(),
        const SizedBox(width: 6),
        ValueListenableBuilder<int>(
          valueListenable: mobileNotificationUnreadCount,
          builder: (context, unreadCount, _) => _SquareIconButton(
            icon: Icons.notifications_none_rounded,
            badgeCount: unreadCount,
            onTap: () async {
              await context.push('/notifications');
              if (mounted) PushNotificationService.instance.refreshUnreadCount();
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

  Widget _welcome() {
    final theme = Theme.of(context);
    final name = _displayName.isEmpty ? 'Partner' : _displayName.split(RegExp(r'\s+')).first;
    return Stack(
      children: [
        Positioned(
          right: 0, top: 0, bottom: 0,
          child: IgnorePointer(
            child: Icon(Icons.public_rounded, size: 80, color: const Color(0xFF03A9F4).withValues(alpha: .12)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hello, $name', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 3),
              Text('Welcome to your B2B workspace', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  Widget _periodSelector() {
    return DropdownButton<String>(
      value: _period,
      isDense: true,
      underline: const SizedBox.shrink(),
      style: Theme.of(context).textTheme.labelMedium,
      items: [
        for (final item in _periods)
          DropdownMenuItem(value: item.$1, child: Text(item.$2 == '30 days' ? 'Last 30 Days' : item.$2)),
      ],
      onChanged: (value) { if (value != null) _selectPeriod(value); },
    );
  }

  Widget _inlineError() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.warning.withValues(alpha: .25)),
    ),
    child: const Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 17, color: AppColors.warning),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'Could not refresh this period. Showing the last loaded data.',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  bool _isLowBalance(DashboardData data) =>
      data.balance <= (_isDealer ? 5 : 20);

  Widget _lowBalanceBanner(DashboardData data) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: AppColors.warning.withValues(alpha: .3)),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.account_balance_wallet_outlined,
          color: AppColors.warning,
          size: 20,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Low balance',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 2),
              Text(
                _isDealer
                    ? 'Request balance before the next customer order.'
                    : 'Add funds to keep dealer and customer orders moving.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: () => context.push('/finance'),
          child: Text(_isDealer ? 'Request' : 'Open'),
        ),
      ],
    ),
  );

  Widget _operationsCard(DashboardData data) {
    final currency = data.currency.trim().isEmpty
        ? 'USD'
        : data.currency.trim().toUpperCase();
    final balance = _balanceVisible
        ? _money(data.balance, currency)
        : '••••••••';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF173D65), Color(0xFF071E3B)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22020817),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            right: -9,
            bottom: -12,
            child: IgnorePointer(
              child: Opacity(
                opacity: .96,
                child: Image.asset(
                  'assets/images/lpa/active_profile.png',
                  width: 122,
                  height: 122,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Available Balance',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _isDealer
                              ? '${data.successfulOrders} successful orders'
                              : '${data.customerCount} customers · ${data.successfulOrders} successful orders',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        setState(() => _balanceVisible = !_balanceVisible),
                    icon: Icon(
                      _balanceVisible
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: Colors.white70,
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const SizedBox(height: 2),
              AnimatedMetricValue(
                value: balance,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  height: 1,
                  letterSpacing: -.8,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: () => _openTopUp(currency),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF03A9F4),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: const Text(
                    'Add funds',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickActions() {
    final actions = <_ActionData>[
      _ActionData('Buy eSIM', 'Open catalog', Icons.sim_card_download_outlined, () => context.go('/packages')),
      _ActionData('Buy SIM', 'Physical SIM catalog', Icons.sim_card_outlined, () => context.push('/sim-cards')),
      _ActionData('Top-up', 'Renew a plan', Icons.autorenew_rounded, () => context.push('/provider-tools/renew')),
      _ActionData('Usage', 'Check remaining data', Icons.bar_chart_rounded, () => context.push('/provider-tools/usage')),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(12) > 15 ? 2 : 4;
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8, runSpacing: 8,
          children: [
            for (final action in actions)
              SizedBox(width: width, child: _actionTile(action, compact: true)),
          ],
        );
      },
    );
  }

  Widget _kpiGrid(DashboardData data) {
    final theme = Theme.of(context);
    final items = <_MetricData>[
      _MetricData('Total Orders', '${data.totalOrders}', '${data.successfulOrders} successful', Icons.shopping_cart_outlined, AppColors.primary, AppColors.primarySoft),
      _MetricData('Active eSIMs', '${data.activeEsimCount}', '${data.totalEsimCount} inventory', Icons.sim_card_outlined, AppColors.primary, AppColors.primarySoft),
      _MetricData('Revenue', _money(data.monthlySales, data.currency), 'Reported revenue', Icons.payments_outlined, AppColors.primary, AppColors.primarySoft),
      _MetricData('Gross Profit', data.pricedOrders == 0 ? '—' : _money(data.grossProfit, data.currency), data.pricedOrders < data.successfulOrders ? 'Partial pricing coverage' : 'Reported gross profit', Icons.percent_rounded, AppColors.primary, AppColors.primarySoft),
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: theme.brightness == Brightness.dark ? null : B2BShadows.card,
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.bar_chart_rounded, color: Color(0xFF03A9F4)),
              const SizedBox(width: 6),
              Expanded(child: Text('Business Overview', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
              _periodSelector(),
            ],
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth < 250 || MediaQuery.textScalerOf(context).scale(12) > 16 ? 1 : 2;
            final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(
              spacing: 8, runSpacing: 8,
              children: [
                for (final metric in items)
                  SizedBox(width: width, child: _metricCard(metric)),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _metricCard(_MetricData metric) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: metric.soft.withValues(alpha: .35), borderRadius: BorderRadius.circular(8)), child: Icon(metric.icon, color: metric.color, size: 23)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(metric.label, style: theme.textTheme.labelSmall),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AnimatedMetricValue(value: metric.value, maxLines: 1, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 3),
                Text(metric.detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 10)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionCenter() {
    final actions = _isDealer
        ? <_ActionData>[
            _ActionData(
              'Buy package',
              'Open catalog',
              Icons.public_rounded,
              () => context.go('/packages'),
            ),
            _ActionData(
              'Query GB',
              'Check live usage',
              Icons.data_usage_rounded,
              () => context.push('/provider-tools/usage'),
            ),
            _ActionData(
              'Renew / Top-up',
              'Continue active plans',
              Icons.autorenew_rounded,
              () => context.push('/provider-tools/renew'),
            ),
            _ActionData(
              'Clients',
              'Manage customers',
              Icons.groups_outlined,
              () => context.go('/customers'),
            ),
            _ActionData(
              'Request balance',
              'Open finance ledger',
              Icons.add_card_rounded,
              () => context.push('/finance'),
            ),
            _ActionData(
              'Orders',
              'Track provisioning',
              Icons.receipt_long_outlined,
              () => context.go('/orders'),
            ),
          ]
        : <_ActionData>[
            _ActionData(
              'Dealers',
              'Manage dealer network',
              Icons.people_alt_outlined,
              () => context.push('/dealers'),
            ),
            _ActionData(
              'Buy eSIM',
              'Open catalog',
              Icons.sim_card_download_outlined,
              () => context.go('/packages'),
            ),
            _ActionData(
              'Dealer Pricing',
              'Pricing controls',
              Icons.percent_rounded,
              () => context.push('/dealers/pricing'),
            ),
            _ActionData(
              'Clients',
              'Manage customers',
              Icons.groups_outlined,
              () => context.go('/customers'),
            ),
            _ActionData(
              'Query GB',
              'Check live usage',
              Icons.data_usage_rounded,
              () => context.push('/provider-tools/usage'),
            ),
            _ActionData(
              'Renew / Top-up',
              'Continue active plans',
              Icons.autorenew_rounded,
              () => context.push('/provider-tools/renew'),
            ),
          ];

    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: B2BShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Action Center',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _isDealer
                ? 'Frequent dealer workflows'
                : 'Frequent reseller workflows',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final action in actions)
                    SizedBox(width: width, child: _actionTile(action)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Color _actionColor(String _) => const Color(0xFF03A9F4);

  Color _actionSoft(String _) => Theme.of(context).colorScheme.primaryContainer;

  Widget _actionTile(_ActionData action, {bool compact = false}) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: action.onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 14 : 12, horizontal: 5),
          child: Column(
            children: [
              Icon(action.icon, size: compact ? 31 : 25, color: _actionColor(action.title)),
              const SizedBox(height: 8),
              Text(action.title, textAlign: TextAlign.center, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
              if (!compact) ...[
                const SizedBox(height: 4),
                Text(action.subtitle, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _recentOrders(DashboardData data) {
    final theme = Theme.of(context);
    final orders = data.recentOrders.take(3).toList(growable: false);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: B2BShadows.card,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 7),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recent Orders',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${data.totalOrders} orders in ${_periodLabel(data.period)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/orders'),
                  child: const Text('View all'),
                ),
              ],
            ),
          ),
          if (orders.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Text(
                'Latest orders will appear here.',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            for (var i = 0; i < orders.length; i++) ...[
              _orderRow(orders[i], data.currency),
              if (i != orders.length - 1)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Divider(height: 1),
                ),
            ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _orderRow(DashboardOrderSummary order, String currency) {
    final theme = Theme.of(context);
    final status = order.status.trim().isEmpty ? 'processing' : order.status;
    final lower = status.toLowerCase();
    final success =
        lower.contains('complete') ||
        lower.contains('success') ||
        lower.contains('active') ||
        lower.contains('deliver');
    final failure =
        lower.contains('fail') ||
        lower.contains('cancel') ||
        lower.contains('refund');
    final statusColor = failure
        ? AppColors.danger
        : success
        ? AppColors.success
        : AppColors.warning;
    final date = order.createdAt == null
        ? order.orderNumber
        : DateFormat('MMM d, HH:mm').format(order.createdAt!.toLocal());

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.shopping_bag_outlined,
              size: 18,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.productName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${order.orderNumber} · $date',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _money(order.totalAmount, currency),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(color: statusColor.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
                child: Text(status.replaceAll('_', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: statusColor, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _resellerManagement() {
    final theme = Theme.of(context);
    final items = <_ActionData>[
      _ActionData(
        'Operations',
        'Provider and order operations',
        Icons.dns_outlined,
        () => context.push('/operations'),
      ),
      _ActionData(
        'Reports',
        'Sales and analytics',
        Icons.analytics_outlined,
        () => context.push('/reports'),
      ),
      _ActionData(
        'Finance',
        'Ledger and wallet movements',
        Icons.account_balance_wallet_outlined,
        () => context.push('/finance'),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: B2BShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Management',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Finance, reports and operational controls',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++) ...[
            Material(
              color: Colors.transparent,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                minVerticalPadding: 6,
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _actionSoft(items[i].title),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    items[i].icon,
                    size: 19,
                    color: _actionColor(items[i].title),
                  ),
                ),
                title: Text(
                  items[i].title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  items[i].subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: items[i].onTap,
              ),
            ),
            if (i != items.length - 1) const Divider(height: 1),
          ],
        ],
      ),
    );
  }

  String _periodLabel(String value) {
    for (final item in _periods) {
      if (item.$1 == value) return item.$2.toLowerCase();
    }
    return value;
  }

  String _money(double value, String currency) {
    final normalized = currency.trim().toUpperCase();
    final symbol = switch (normalized) {
      'USD' => r'$',
      'EUR' => '€',
      'GBP' => '£',
      'TRY' => '₺',
      _ => '$normalized ',
    };
    return '$symbol${NumberFormat('#,##0.00', 'en_US').format(value)}';
  }
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({
    required this.icon,
    required this.onTap,
    this.loading = false,
    this.badgeCount = 0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool loading;
  final int badgeCount;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: loading ? null : onTap,
    borderRadius: BorderRadius.circular(13),
    child: Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: loading
          ? const Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 20, color: AppColors.textPrimary),
                if (badgeCount > 0)
                  Positioned(
                    right: -7,
                    top: -7,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 18,
                      ),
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

class _MetricData {
  const _MetricData(
    this.label,
    this.value,
    this.detail,
    this.icon,
    this.color,
    this.soft,
  );

  final String label;
  final String value;
  final String detail;
  final IconData icon;
  final Color color;
  final Color soft;
}

class _ActionData {
  const _ActionData(this.title, this.subtitle, this.icon, this.onTap);

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
}
