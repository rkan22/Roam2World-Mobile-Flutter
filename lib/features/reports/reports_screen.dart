import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_state.dart';
import '../../core/currency/currency_controller.dart';
import '../../shared/widgets/currency_switcher_button.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/components/b2b_metric_card.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import '../../shared/widgets/product_pack_image.dart';
import '../dashboard/dashboard_data.dart';
import '../dashboard/dashboard_repository.dart';
import '../orders/order_history.dart';
import '../orders/orders_repository.dart';
import 'widgets/reports_adaptive_sections.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _dashboardRepository = DashboardRepository();
  final _ordersRepository = OrdersRepository();

  final _revision = AuthState.instance.sessionRevision;
  DateTimeRange? _range;
  int _reportedCount = 0;

  bool get _valid =>
      mounted &&
      AuthState.instance.isAuthenticated &&
      AuthState.instance.sessionRevision == _revision;

  DashboardData? _dashboard;
  List<MobileOrderSummary> _orders = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_sessionChanged);
    CurrencyController.instance.addListener(_currencyChanged);
    CurrencyController.instance.initialize();
    _load();
  }

  void _currencyChanged() {
    if (_valid) setState(() {});
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _dashboard = null;
        _orders = const [];
        _loading = false;
        _error = 'Session expired.';
      });
    }
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    CurrencyController.instance.removeListener(_currencyChanged);
    super.dispose();
  }

  Future<void> _selectDateRange() async {
    final now = DateTime.now();

    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange: _range,
    );

    if (!_valid || selected == null) return;
    setState(() => _range = selected);
  }

  List<MobileOrderSummary> get _filteredOrders {
    final range = _range;
    if (range == null) return _orders;

    final end = DateTime(range.end.year, range.end.month, range.end.day + 1);

    return _orders
        .where((order) {
          final date = order.createdAt?.toLocal();

          return date != null &&
              !date.isBefore(range.start) &&
              date.isBefore(end);
        })
        .toList(growable: false);
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (!_valid) return;
    setState(() {
      _loading = _dashboard == null;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _dashboardRepository.fetchDashboard(forceRefresh: forceRefresh),
        _ordersRepository.fetchOrders(),
      ]);
      if (!_valid) return;
      setState(() {
        _dashboard = results[0] as DashboardData;
        final history = results[1] as OrderHistory;
        _orders = history.orders;
        _reportedCount = history.count;
      });
    } on ApiException catch (error) {
      if (_valid) setState(() => _error = error.message);
    } catch (_) {
      if (_valid) setState(() => _error = 'Reports could not be loaded.');
    } finally {
      if (_valid) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              B2BSpacing.md,
              B2BSpacing.sm,
              B2BSpacing.md,
              B2BSpacing.xxl,
            ),
            children: [
              _Header(
                onBack: () =>
                    context.canPop() ? context.pop() : context.go('/dashboard'),
                onRefresh: () => _load(forceRefresh: true),
              ),
              const SizedBox(height: B2BSpacing.lg),
              if (_loading && _dashboard == null)
                const ContentLoadingState(
                  label: 'Preparing business reports...',
                )
              else if (_error != null && _dashboard == null)
                ContentErrorState(
                  message: _error!,
                  onRetry: () => _load(forceRefresh: true),
                )
              else if (_dashboard != null)
                ..._content(_dashboard!),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(DashboardData data) {
    final selected = _filteredOrders;
    final completed = selected
        .where((order) => _isCompleted(order.status))
        .toList(growable: false);

    final currencies = completed
        .map((order) => order.currency.trim().toUpperCase())
        .toSet();

    final comparable =
        completed.isNotEmpty &&
        currencies.length == 1 &&
        completed.every((order) => order.amount.isFinite);

    final sourceCurrency = comparable ? currencies.single : data.currency;

    final completedRevenue = comparable
        ? completed.fold<double>(0, (sum, order) => sum + order.amount)
        : 0.0;

    final averageOrder = comparable ? completedRevenue / completed.length : 0.0;

    final daily = comparable ? _dailyRevenue(completed) : <_DailyRevenue>[];

    final packages = comparable
        ? _topPackages(completed)
        : <_PackagePerformance>[];

    final partial = _reportedCount > _orders.length;

    String money(double amount, String currency) =>
        CurrencyController.instance.format(amount, fromCurrency: currency);

    return [
      _ReportSummary(
        currency: data.currency,
        monthlySales: data.monthlySales,
        todaySales: data.todaySales,
        completedOrders: _orders
            .where((order) => _isCompleted(order.status))
            .length,
      ),
      const SizedBox(height: 20),
      B2BSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Order history period',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _selectDateRange,
              icon: const Icon(Icons.date_range_rounded),
              label: Text(
                _range == null
                    ? 'All loaded records'
                    : '${_range!.start.toIso8601String().substring(0, 10)}'
                          ' - '
                          '${_range!.end.toIso8601String().substring(0, 10)}',
              ),
            ),
            if (_range != null)
              TextButton(
                onPressed: () => setState(() => _range = null),
                child: const Text('Clear date filter'),
              ),
            Text(
              partial
                  ? 'Partial history: ${_orders.length} of '
                        '$_reportedCount records loaded.'
                  : '${_orders.length} order records loaded.',
            ),
            const Text(
              'Filtered figures cover loaded orders only. '
              'Dashboard sales above are not date-filtered.',
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      ReportsKpiLayout(
        children: [
          B2BMetricCard(
            label: 'Loaded completed sales',
            value: comparable
                ? money(completedRevenue, sourceCurrency)
                : completed.isEmpty
                ? 'No orders'
                : 'Mixed / invalid amounts',
            icon: Icons.show_chart_rounded,
          ),
          B2BMetricCard(
            label: 'Loaded orders',
            value: '${selected.length}',
            icon: Icons.receipt_long_rounded,
          ),
          B2BMetricCard(
            label: 'Completed orders',
            value: '${completed.length}',
            icon: Icons.task_alt_rounded,
          ),
          B2BMetricCard(
            label: 'Average order',
            value: comparable
                ? money(averageOrder, sourceCurrency)
                : 'Unavailable',
            icon: Icons.analytics_outlined,
          ),
        ],
      ),
      const SizedBox(height: B2BSpacing.xl),
      if (comparable)
        ReportsInsightsLayout(
          primary: _RevenuePanel(daily: daily),
          secondary: _PackagesPanel(
            packages: packages,
            completedOrders: completed.length,
            currency: sourceCurrency,
          ),
        ),
      if (!comparable && completed.isNotEmpty)
        const Text(
          'Revenue aggregation unavailable for mixed currencies '
          'or invalid amounts.',
        ),
      const SizedBox(height: 20),
      Text('Recent Orders', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      B2BSurface(
        padding: EdgeInsets.zero,
        child: selected.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No loaded orders in this period.'),
              )
            : Column(
                children: [
                  for (final order
                      in (selected.toList()..sort(
                            (a, b) => (b.createdAt ?? DateTime(1970)).compareTo(
                              a.createdAt ?? DateTime(1970),
                            ),
                          ))
                          .take(10))
                    ListTile(
                      title: Text(
                        order.packageName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('${order.orderNumber} • ${order.status}'),
                      trailing: Text(
                        order.amount.isFinite
                            ? money(order.amount, order.currency)
                            : 'Unavailable',
                      ),
                    ),
                ],
              ),
      ),
      const SizedBox(height: B2BSpacing.xl),
      _PortfolioCard(
        active: data.activeEsimCount,
        expired: data.expiredEsimCount,
      ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack, required this.onRefresh});

  final VoidCallback onBack;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton.filledTonal(
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: B2BSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Reports',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: B2BSpacing.xxs),
              Text(
                'Live B2B sales intelligence',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        const CurrencySwitcherButton(),
        IconButton.filledTonal(
          onPressed: onRefresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    );
  }
}

class _ReportSummary extends StatelessWidget {
  const _ReportSummary({
    required this.currency,
    required this.monthlySales,
    required this.todaySales,
    required this.completedOrders,
  });

  final String currency;
  final double monthlySales;
  final double todaySales;
  final int completedOrders;

  @override
  Widget build(BuildContext context) {
    return B2BSurface(
      padding: const EdgeInsets.all(B2BSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(B2BRadius.md),
                ),
                child: const Icon(
                  Icons.analytics_outlined,
                  color: AppColors.primaryDark,
                ),
              ),
              const SizedBox(width: B2BSpacing.md),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'B2B performansı',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Satış ve sipariş özeti',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: B2BSpacing.md),
          Text(
            '$currency ${monthlySales.toStringAsFixed(2)}',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: B2BSpacing.xs),
          const Text(
            'Aylık satış hacmi',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: B2BSpacing.md),
          Row(
            children: [
              Expanded(
                child: _HeroStat(
                  label: 'Bugün',
                  value: '$currency ${todaySales.toStringAsFixed(2)}',
                ),
              ),
              const SizedBox(width: B2BSpacing.sm),
              Expanded(
                child: _HeroStat(
                  label: 'Tamamlanan',
                  value: '$completedOrders loaded',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(B2BSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(B2BRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

class _RevenuePanel extends StatelessWidget {
  const _RevenuePanel({required this.daily});

  final List<_DailyRevenue> daily;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(
          title: 'Revenue trend',
          caption: 'Last 7 days · loaded orders',
        ),
        const SizedBox(height: B2BSpacing.md),
        B2BSurface(
          child: SizedBox(
            height: 220,
            child: CustomPaint(
              painter: _RevenueChartPainter(
                daily.map((item) => item.amount).toList(),
                Theme.of(context).colorScheme.outlineVariant,
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: 170),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: daily
                      .map(
                        (item) => Text(
                          item.label,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PackagesPanel extends StatelessWidget {
  const _PackagesPanel({
    required this.packages,
    required this.completedOrders,
    required this.currency,
  });

  final List<_PackagePerformance> packages;
  final int completedOrders;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(
          title: 'Top packages',
          caption: '$completedOrders completed orders',
        ),
        const SizedBox(height: B2BSpacing.md),
        B2BSurface(
          child: packages.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: B2BSpacing.xl),
                  child: Text('Completed order data will appear here.'),
                )
              : Column(
                  children: [
                    for (var index = 0; index < packages.length; index++) ...[
                      _PackageRow(
                        rank: index + 1,
                        name: packages[index].name,
                        orders: packages[index].orders,
                        revenue:
                            '$currency ${packages[index].revenue.toStringAsFixed(2)}',
                      ),
                      if (index != packages.length - 1)
                        const Divider(height: B2BSpacing.xl),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _PortfolioCard extends StatelessWidget {
  const _PortfolioCard({required this.active, required this.expired});

  final int active;
  final int expired;

  @override
  Widget build(BuildContext context) {
    return B2BSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'eSIM portfolio',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Spacer(),
              const Text(
                'Live status',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: B2BSpacing.lg),
          Row(
            children: [
              Expanded(
                child: _PortfolioValue(
                  label: 'Active',
                  value: '$active',
                  color: AppColors.success,
                ),
              ),
              const SizedBox(width: B2BSpacing.md),
              Expanded(
                child: _PortfolioValue(
                  label: 'Expired',
                  value: '$expired',
                  color: AppColors.warning,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

bool _isCompleted(String status) {
  final value = status.toLowerCase();
  return value == 'completed' || value == 'success';
}

List<_DailyRevenue> _dailyRevenue(List<MobileOrderSummary> orders) {
  final now = DateTime.now();
  return List.generate(7, (index) {
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: 6 - index));
    final amount = orders
        .where((order) {
          final date = order.createdAt?.toLocal();
          return date != null &&
              date.year == day.year &&
              date.month == day.month &&
              date.day == day.day;
        })
        .fold<double>(0, (sum, order) => sum + order.amount);
    return _DailyRevenue(label: '${day.day}', amount: amount);
  });
}

List<_PackagePerformance> _topPackages(List<MobileOrderSummary> orders) {
  final grouped = <String, _PackagePerformance>{};
  for (final order in orders) {
    final key = order.packageName.trim().isEmpty
        ? 'eSIM package'
        : order.packageName.trim();
    final current = grouped[key];
    grouped[key] = _PackagePerformance(
      name: key,
      orders: (current?.orders ?? 0) + 1,
      revenue: (current?.revenue ?? 0) + order.amount,
    );
  }
  final items = grouped.values.toList()
    ..sort((a, b) => b.revenue.compareTo(a.revenue));
  return items.take(5).toList(growable: false);
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.caption});

  final String title;
  final String caption;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      ),
      Text(caption, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _PackageRow extends StatelessWidget {
  const _PackageRow({
    required this.rank,
    required this.name,
    required this.orders,
    required this.revenue,
  });

  final int rank;
  final String name;
  final int orders;
  final String revenue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            ProductPackImage(label: name, width: 38, height: 50),
            Positioned(
              right: -5,
              bottom: -3,
              child: CircleAvatar(
                radius: 9,
                backgroundColor: scheme.primary,
                child: Text(
                  '$rank',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(width: B2BSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 3),
              Text(
                '$orders orders',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Text(revenue, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    );
  }
}

class _PortfolioValue extends StatelessWidget {
  const _PortfolioValue({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(B2BSpacing.md),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(B2BRadius.md),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: B2BSpacing.xs),
        Text(value, style: Theme.of(context).textTheme.headlineMedium),
      ],
    ),
  );
}

class _RevenueChartPainter extends CustomPainter {
  const _RevenueChartPainter(this.values, this.gridColor);

  final List<double> values;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()..color = gridColor;
    for (var i = 0; i < 4; i++) {
      final y = (size.height - 40) * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (values.isEmpty) return;
    final maxValue = math.max(values.reduce(math.max), 1);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? 0.0 : size.width * i / (values.length - 1);
      final y =
          (size.height - 50) - ((size.height - 70) * values[i] / maxValue);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RevenueChartPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.gridColor != gridColor;
}

class _DailyRevenue {
  const _DailyRevenue({required this.label, required this.amount});

  final String label;
  final double amount;
}

class _PackagePerformance {
  const _PackagePerformance({
    required this.name,
    required this.orders,
    required this.revenue,
  });

  final String name;
  final int orders;
  final double revenue;
}
