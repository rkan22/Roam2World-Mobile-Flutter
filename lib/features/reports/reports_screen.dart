import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/currency/currency_controller.dart';
import '../../core/theme/app_colors.dart';
import 'package:intl/intl.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import '../../shared/widgets/product_pack_image.dart';
import '../dashboard/dashboard_data.dart';
import '../dashboard/dashboard_repository.dart';
import '../orders/order_history.dart';
import '../orders/orders_repository.dart';
import '../wallet/wallet_data.dart';
import '../wallet/wallet_repository.dart';
import 'package:share_plus/share_plus.dart';
import 'report_exports.dart';
import 'dart:typed_data';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _dashboardRepository = DashboardRepository();
  final _ordersRepository = OrdersRepository();
  final _walletRepository = WalletRepository();
  List<WalletTransaction>? _transactions;

  DashboardData? _dashboard;
  List<MobileOrderSummary> _orders = const [];
  bool _loading = true;
  String? _error;
  int _request = 0;
  int _period = 30;
  int _reportTab = 0;
  bool _trendOrders = false;
  DateTimeRange? _customRange;

  bool _inPeriod(MobileOrderSummary order) {
    return _inDate(order.createdAt);
  }

  bool _inDate(DateTime? value) {
    final date = value?.toLocal();
    if (date == null) return false;
    final now = DateTime.now();
    if (_period == 0) return !date.isAfter(now);
    final range = _customRange;
    final start = _period == -1 && range != null ? range.start : DateTime(now.year, now.month, now.day - _period + 1);
    final end = _period == -1 && range != null ? DateTime(range.end.year, range.end.month, range.end.day + 1) : now;
    return !date.isBefore(start) && date.isBefore(end);
  }

  Future<List<MobileOrderSummary>> _fetchCompleteOrders() async {
    final orders = <MobileOrderSummary>[];
    final seen = <int>{};
    for (var page = 0; page < 100; page++) {
      final result = await _ordersRepository.fetchOrders(offset: orders.length, limit: 100);
      if (result.totalCount == null) throw StateError('Complete order reporting is unavailable.');
      for (final order in result.orders) {
        if (order.id <= 0 || !seen.add(order.id)) throw StateError('Order history changed; refresh the report.');
        orders.add(order);
      }
      if (!result.hasMore) {
        if (orders.length != result.totalCount) throw StateError('Incomplete order history.');
        return orders;
      }
      if (result.orders.isEmpty) throw StateError('Incomplete order history.');
    }
    throw StateError('Report exceeds the supported 10,000 orders.');
  }


  Future<List<WalletTransaction>?> _fetchCompleteWallet() async {
    try {
      final rows = <WalletTransaction>[];
      final seen = <String>{};
      for (var page = 0; page < 100; page++) {
        final result = await _walletRepository.fetchTransactions(offset: rows.length, limit: 100);
        if (result.totalCount == null) return null;
        for (final txn in result.transactions) {
          if (txn.id.isEmpty || !seen.add(txn.id)) return null;
          rows.add(txn);
        }
        if (!result.hasMore) return rows.length == result.totalCount ? rows : null;
        if (result.transactions.isEmpty) return null;
      }
    } catch (_) {
      // A failed or incomplete ledger must never look like zero movement.
    }
    return null;
  }

  String _operator(MobileOrderSummary order) {
    final name = order.packageName.toLowerCase();
    if (name.contains('llamaya')) return 'Llamaya';
    if (name.contains('movistar')) return 'Movistar';
    if (name.contains('masmovil') || name.contains('masorange')) return 'MasOrange';
    if (name.contains('vodafone')) return 'Vodafone';
    if (name.contains('turkcell')) return 'Turkcell';
    if (name.contains('kpn')) return 'KPN';
    if (name.contains('ctexcel')) return 'CTExcel';
    if (name.contains('pluscell')) return 'Pluscell';
    if (name.contains('orange')) return 'Orange';
    return switch (order.provider.toLowerCase()) {
      'tsim' => 'Pluscell',
      'airhub' => 'Vodafone',
      'flexnet' => 'Orange Big Data',
      'tgt' => 'Orange Balkans',
      _ => 'Unclassified',
    };
  }

  String _payment(MobileOrderSummary order) => switch (order.paymentMethod) {
    'cash' => 'Cash',
    'bank_transfer' => 'Bank transfer',
    'credit_card' => 'Credit card',
    _ => 'Not captured',
  };

  bool _exporting = false;

  String get _periodLabel {
    if (_period == 0) return 'All time';
    final end = _period == -1 ? _customRange!.end : DateTime.now();
    final start = _period == -1 ? _customRange!.start : DateTime(end.year, end.month, end.day - _period + 1);
    return '${start.toIso8601String().substring(0, 10)} - ${end.toIso8601String().substring(0, 10)} (local dates)';
  }

  Future<void> _shareReport(String filename, String mime, Future<Uint8List> Function() create) async {
    if (_exporting) return;
    final box = context.findRenderObject();
    final origin = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : const Rect.fromLTWH(0, 0, 1, 1);
    setState(() => _exporting = true);
    try {
      final bytes = await create();
      if (!mounted) return;
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: mime)],
        fileNameOverrides: [filename],
        sharePositionOrigin: origin,
      ));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report export failed. Please try again.')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportCsv() async {
    final orders = _orders.where(_inPeriod).toList();
    final rows = <List<Object?>>[
      ['Order', 'Date', 'Package', 'Operator', 'Payment method', 'Status', 'Amount', 'Currency', 'Currency verification'],
      for (final order in orders)
        [order.orderNumber, order.createdAt?.toIso8601String(), order.packageName, _operator(order), _payment(order), order.status, order.hasVerifiedAmount ? order.amount : null, order.currency, order.currencyStatus],
    ];
    await _shareReport('roam2world-order-report.csv', 'text/csv', () async => ReportExports.csv(rows));
  }

  Future<void> _exportWalletCsv() async {
    final transactions = _transactions;
    if (transactions == null) return;
    final rows = <List<Object?>>[
      ['Transaction ID', 'Date', 'Type', 'Status', 'Amount', 'Currency', 'Balance before', 'Balance after'],
      for (final txn in transactions.where((item) => _inDate(item.createdAt)))
        [txn.id, txn.createdAt?.toIso8601String(), txn.type, txn.status, txn.amount, txn.currency, txn.balanceBefore, txn.balanceAfter],
    ];
    await _shareReport('roam2world-wallet-report.csv', 'text/csv', () async => ReportExports.csv(rows));
  }

  Future<void> _exportPdf() async {
    final period = _periodLabel;
    final all = _orders.where(_inPeriod).toList();
    final completed = all.where((order) => _isCompleted(order.status)).toList();
    final sales = <String, double>{};
    final counts = <String, int>{};
    final operators = <String, int>{};
    final payments = <String, int>{};
    final packages = <String, int>{};
    for (final order in completed) {
      final currency = order.currency.trim().toUpperCase();
      if (order.hasVerifiedAmount) {
        sales.update(currency, (sum) => sum + order.amount, ifAbsent: () => order.amount);
        counts.update(currency, (n) => n + 1, ifAbsent: () => 1);
      }
      operators.update(_operator(order), (n) => n + 1, ifAbsent: () => 1);
      payments.update(_payment(order), (n) => n + 1, ifAbsent: () => 1);
      packages.update(order.packageName, (n) => n + 1, ifAbsent: () => 1);
    }
    List<String> ranked(Map<String, int> values) {
      final entries = values.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      return entries.isEmpty ? ['No completed orders.'] : entries.take(20).map((entry) => '${entry.key}: ${entry.value}').toList();
    }
    final walletLines = <String>[];
    final transactions = _transactions;
    if (transactions == null) {
      walletLines.add('Complete wallet history unavailable. Totals omitted.');
    } else {
      final rows = transactions.where((txn) => _inDate(txn.createdAt) && txn.status == 'completed').toList();
      final credit = <String, double>{};
      final debit = <String, double>{};
      var valid = true;
      for (final txn in rows) {
        final before = txn.balanceBefore;
        final after = txn.balanceAfter;
        final currency = txn.currency.trim().toUpperCase();
        if (before == null || after == null || !before.isFinite || !after.isFinite || !const ['USD', 'EUR', 'TRY', 'GBP'].contains(currency)) {
          valid = false;
          break;
        }
        final delta = after - before;
        final target = delta >= 0 ? credit : debit;
        target.update(currency, (n) => n + delta.abs(), ifAbsent: () => delta.abs());
      }
      if (!valid) {
        walletLines.add('Wallet movement direction unavailable. Totals omitted.');
      } else {
        walletLines.add('Completed movements: ${rows.length}');
        for (final currency in {...credit.keys, ...debit.keys}) {
          final incoming = credit[currency] ?? 0;
          final outgoing = debit[currency] ?? 0;
          walletLines.add('$currency | In: ${incoming.toStringAsFixed(2)} | Out: ${outgoing.toStringAsFixed(2)} | Net: ${(incoming - outgoing).toStringAsFixed(2)}');
        }
      }
    }
    await _shareReport('roam2world-business-report.pdf', 'application/pdf', () => ReportExports.summaryPdf(
      period: period,
      summary: [
        'Total orders: ${all.length}',
        'Completed orders: ${completed.length}',
        for (final currency in sales.keys)
          '$currency | Completed sales: ${sales[currency]!.toStringAsFixed(2)} | Average: ${(sales[currency]! / counts[currency]!).toStringAsFixed(2)}',
        'Unverified completed orders excluded: ${completed.where((o) => !o.hasVerifiedAmount).length}',
        'Verified amounts only, grouped by source currency; no currency conversion.',
      ],
      sections: {
        'Operators (top 20 by completed orders)': ranked(operators),
        'Customer payment methods': ranked(payments),
        'Packages (top 20 by completed orders)': ranked(packages),
        'Wallet movements (separate from sales)': walletLines,
        'Recent orders (up to 20)': [
          for (final order in all.take(20))
            '${order.orderNumber} | ${order.packageName} | ${order.status} | ${order.formattedAmount}',
          if (all.isEmpty) 'No orders in this period.',
        ],
      },
    ));
  }

  Widget _breakdown(String title, List<MobileOrderSummary> orders, String Function(MobileOrderSummary) key) {
    final counts = <String, int>{};
    for (final order in orders) {
      final label = key(order);
      counts[label] = (counts[label] ?? 0) + 1;
    }
    final entries = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return B2BSurface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      for (final entry in entries) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(entry.key), trailing: Text('${entry.value}')),
      if (entries.isEmpty) const Text('No completed orders in this period.'),
    ]));
  }

  Widget _walletReport() {
    final transactions = _transactions;
    if (transactions == null) return const Text('Complete wallet history unavailable; wallet totals hidden.');
    final rows = transactions.where((txn) => _inDate(txn.createdAt) && txn.status == 'completed').toList();
    final credits = <String, double>{};
    final debits = <String, double>{};
    for (final txn in rows) {
      if (txn.balanceBefore == null || txn.balanceAfter == null ||
          !txn.balanceBefore!.isFinite || !txn.balanceAfter!.isFinite ||
          !const ['USD', 'EUR', 'TRY', 'GBP'].contains(txn.currency.trim().toUpperCase())) {
        return const Text('Wallet movement direction unavailable; wallet totals hidden.');
      }
      final delta = txn.balanceAfter! - txn.balanceBefore!;
      final map = delta >= 0 ? credits : debits;
      map.update(txn.currency.trim().toUpperCase(), (sum) => sum + delta.abs(), ifAbsent: () => delta.abs());
    }
    final currencies = {...credits.keys, ...debits.keys};
    return B2BSurface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Wallet movements · completed', style: Theme.of(context).textTheme.titleLarge),
      for (final currency in currencies) ...[
        Text('Credits: $currency ${(credits[currency] ?? 0).toStringAsFixed(2)}'),
        Text('Debits: $currency ${(debits[currency] ?? 0).toStringAsFixed(2)}'),
        Text('Net: $currency ${((credits[currency] ?? 0) - (debits[currency] ?? 0)).toStringAsFixed(2)}'),
      ],
      if (rows.isEmpty) const Text('No completed wallet movements.'),
      for (final txn in rows.take(20))
        ListTile(dense: true, contentPadding: EdgeInsets.zero,
          title: Text(txn.type), subtitle: Text(txn.createdAt?.toLocal().toString() ?? ''),
          trailing: Text('${txn.currency} ${txn.amount.toStringAsFixed(2)}')),
    ]));
  }

  @override
  void initState() {
    super.initState();
    CurrencyController.instance.addListener(_onCurrencyChanged);
    CurrencyController.instance.initialize();
    _load();
  }

  void _onCurrencyChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CurrencyController.instance.removeListener(_onCurrencyChanged);
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _dashboardRepository.fetchDashboard(forceRefresh: forceRefresh),
        _fetchCompleteOrders(),
        _fetchCompleteWallet(),
      ]);
      if (!mounted || request != _request) return;
      setState(() {
        _dashboard = results[0] as DashboardData;
        _orders = results[1] as List<MobileOrderSummary>;
        _transactions = results[2] as List<WalletTransaction>?;
      });
    } on ApiException catch (error) {
      if (mounted && request == _request) setState(() => _error = error.message);
    } on StateError catch (error) {
      if (mounted && request == _request) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted && request == _request) setState(() => _error = 'Reports could not be loaded.');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 4),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: WorkspaceLayout.pagePadding(context),
            children: [
              _Header(
                onBack: () { if (context.canPop()) { context.pop(); } else { context.go('/dashboard'); } },
                onRefresh: () => _load(forceRefresh: true),
              ),
              const SizedBox(height: B2BSpacing.lg),
              if (_loading)
                const ContentLoadingState(
                  label: 'Preparing business reports...',
                )
              else if (_error != null)
                ContentErrorState(
                  message: _error!,
                  onRetry: () => _load(forceRefresh: true),
                )
              else if (_dashboard != null) ...[
                _toolbar(),
                if (_period == -1) Text(_periodLabel),
                const SizedBox(height: 12),
                _tabs(),
                ..._content(_dashboard!),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _selectPeriod(int value) async {
    if (value == -1) {
      final range = await showDateRangePicker(context: context, firstDate: DateTime(2000), lastDate: DateTime.now(), initialDateRange: _customRange);
      if (!mounted || range == null) return;
      setState(() { _customRange = range; _period = value; });
    } else {
      setState(() => _period = value);
    }
  }

  Widget _toolbar() => Row(children: [
    Expanded(child: PopupMenuButton<int>(
      onSelected: _selectPeriod,
      itemBuilder: (_) => const [
        PopupMenuItem(value: 7, child: Text('Last 7 Days')),
        PopupMenuItem(value: 30, child: Text('Last 30 Days')),
        PopupMenuItem(value: 90, child: Text('Last 90 Days')),
        PopupMenuItem(value: 0, child: Text('All time')),
        PopupMenuItem(value: -1, child: Text('Custom dates')),
      ],
      child: B2BSurface(radius: 12, showShadow: false, padding: const EdgeInsets.all(12),
        child: Row(children: [
          const Icon(Icons.calendar_today_outlined, size: 18), const SizedBox(width: 8),
          Expanded(child: Text(_period == 0 ? 'All time' : _period == -1 ? 'Custom dates' : 'Last $_period Days')),
          const Icon(Icons.expand_more, size: 20),
        ])),
    )),
    const SizedBox(width: 10),
    PopupMenuButton<String>(enabled: !_exporting,
      onSelected: (value) {
        if (value == 'pdf') { _exportPdf(); }
        if (value == 'orders') { _exportCsv(); }
        if (value == 'wallet') { _exportWalletCsv(); }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'pdf', child: Text('PDF report')),
        const PopupMenuItem(value: 'orders', child: Text('Orders CSV')),
        PopupMenuItem(value: 'wallet', enabled: _transactions != null, child: const Text('Wallet CSV')),
      ],
      child: B2BSurface(radius: 12, showShadow: false, padding: const EdgeInsets.all(12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.file_download_outlined, size: 20), const SizedBox(width: 6),
          Text(_exporting ? 'Exporting…' : 'Export'),
        ]))),
  ]);

  Widget _tabs() => B2BSurface(radius: 14, showShadow: false, padding: const EdgeInsets.all(4),
    child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
      for (final entry in ['Overview', 'Sales', 'Orders', 'Usage', 'Wallet'].asMap().entries)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: ChoiceChip(
          label: Text(entry.value), selected: _reportTab == entry.key, showCheckmark: false,
          onSelected: (_) => setState(() => _reportTab = entry.key))),
    ])));

  List<Widget> _content(DashboardData data) {
    final all = _orders.where(_inPeriod).toList();
    final completed = all.where((o) => _isCompleted(o.status)).toList();
    final fx = CurrencyController.instance;
    final converted = <double>[];
    for (final order in completed) {
      if (!order.hasVerifiedAmount) continue;
      final amount = fx.conversionOrNull(order.amount, fromCurrency: order.currency);
      if (amount != null && amount.isFinite) converted.add(amount);
    }
    final covered = converted.length == completed.length;
    final approximate = !fx.hasVerifiedRate && completed.any((o) => o.currency != fx.selectedCurrency && (o.currency == 'EUR' || fx.selectedCurrency == 'EUR'));
    final total = converted.fold<double>(0, (sum, amount) => sum + amount);
    String money(double amount) => '${approximate ? '≈' : ''}${fx.format(amount, fromCurrency: fx.selectedCurrency)}';
    final currencies = completed.map((o) => o.currency).toSet();
    final homogeneous = currencies.length <= 1 && completed.every((o) => o.hasVerifiedAmount);
    final source = currencies.isEmpty ? data.currency : currencies.first;
    final end = _period == -1 ? _customRange!.end : DateTime.now();
    final start = _period == -1 ? _customRange!.start : _period == 0
      ? all.fold<DateTime>(end, (oldest, o) => o.createdAt!.toLocal().isBefore(oldest) ? o.createdAt!.toLocal() : oldest)
      : DateTime(end.year, end.month, end.day - _period + 1);
    final daily = _trendOrders || homogeneous ? _dailyRevenue(_trendOrders ? all : completed, start, end, countOrders: _trendOrders) : <_DailyRevenue>[];
    final overview = _reportTab == 0;
    return [
      const SizedBox(height: 14),
      if (overview || _reportTab == 1) ...[
        if (!covered) const Text('Unverified or unconvertible amounts: sales totals hidden.'),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(14) > 20 ? 1 : constraints.maxWidth >= 900 ? 4 : 2;
          final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final card in [
              _ReportMetric('Total Orders', '${all.length}', 'orders', 'Selected period'),
              _ReportMetric('Active eSIMs', '${data.activeEsimCount}', 'active_sims', 'Current inventory'),
              _ReportMetric('Sales (${fx.selectedCurrency})', covered ? money(total) : '—', 'revenue', 'Completed sales'),
              _ReportMetric('Average order', covered && completed.isNotEmpty ? money(total / completed.length) : '—', 'profit', 'Completed orders'),
            ]) SizedBox(width: width, child: card),
          ]);
        }),
        const SizedBox(height: 14),
        _RevenuePanel(daily: daily, countOrders: _trendOrders, currency: source, onChanged: (value) => setState(() => _trendOrders = value)),
        const SizedBox(height: 14),
      ],
      if (overview || _reportTab == 2) ...[
        _OrderStatusPanel(orders: all),
        const SizedBox(height: 14),
      ],
      if (overview || _reportTab == 1) ...[
        if (homogeneous) _PackagesPanel(packages: _topPackages(completed), completedOrders: completed.length, currency: source)
        else const Text('Package revenue ranking unavailable for mixed or unverified currencies.'),
        const SizedBox(height: 14),
        _breakdown('Completed orders by operator', completed, _operator),
        const SizedBox(height: 14),
        _breakdown('Customer payment methods', completed, _payment),
        const SizedBox(height: 14),
      ],
      if (_reportTab == 2) _breakdown('Orders by package', all, (o) => o.packageName),
      if (overview || _reportTab == 3) ...[
        _PortfolioCard(active: data.activeEsimCount, expired: data.expiredEsimCount),
        const SizedBox(height: 14),
      ],
      if (overview || _reportTab == 4) _walletReport(),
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
                'Reports & Analytics',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: B2BSpacing.xxs),
              Text(
                'Sales, orders and usage performance',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          onPressed: onRefresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    );
  }
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric(this.label, this.value, this.asset, this.caption);
  final String label, value, asset, caption;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return B2BSurface(radius: 16, showShadow: false, padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Image.asset('assets/images/dashboard/$asset.png', width: 32, height: 32, fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Icon(Icons.analytics_outlined, color: theme.colorScheme.primary)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900))),
        const SizedBox(height: 4),
        Text(caption, style: theme.textTheme.bodySmall),
      ]));
  }
}

class _RevenuePanel extends StatelessWidget {
  const _RevenuePanel({required this.daily, required this.countOrders, required this.currency, required this.onChanged});
  final List<_DailyRevenue> daily;
  final bool countOrders;
  final String currency;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => B2BSurface(radius: 16, showShadow: false, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('Sales Trend', style: Theme.of(context).textTheme.titleLarge),
      ChoiceChip(label: const Text('Sales'), selected: !countOrders, showCheckmark: false, onSelected: (_) => onChanged(false)),
      ChoiceChip(label: const Text('Orders'), selected: countOrders, showCheckmark: false, onSelected: (_) => onChanged(true)),
    ]),
    Text(countOrders ? 'Order count · selected period' : 'Completed sales · $currency', style: Theme.of(context).textTheme.bodySmall),
    const SizedBox(height: 12),
    if (daily.isEmpty) const Text('Sales trend unavailable for mixed or unverified currencies.')
    else ...[
      SizedBox(height: 190, width: double.infinity, child: CustomPaint(painter: _RevenueChartPainter(daily.map((d) => d.amount).toList(), Theme.of(context).colorScheme.outlineVariant))),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(daily.first.label, style: Theme.of(context).textTheme.bodySmall),
        if (daily.length > 2) Text(daily[daily.length ~/ 2].label, style: Theme.of(context).textTheme.bodySmall),
        if (daily.length > 1) Text(daily.last.label, style: Theme.of(context).textTheme.bodySmall),
      ]),
    ],
  ]));
}

class _OrderStatusPanel extends StatelessWidget {
  const _OrderStatusPanel({required this.orders});
  final List<MobileOrderSummary> orders;
  @override
  Widget build(BuildContext context) {
    final counts = <String,int>{};
    for (final o in orders) {
      final status = o.status.trim().toLowerCase();
      final key = _isCompleted(status) ? 'Completed' : switch (status) {
        'pending' || 'processing' || 'confirmed' => 'Processing / pending',
        'failed' => 'Failed',
        'cancelled' || 'canceled' => 'Cancelled',
        'refunded' => 'Refunded',
        _ => 'Other',
      };
      counts.update(key, (n) => n + 1, ifAbsent: () => 1);
    }
    const colors = {'Completed': Color(0xFF22B869), 'Processing / pending': Color(0xFF268DE5), 'Failed': Color(0xFFEF5350), 'Cancelled': Color(0xFF94A3B8), 'Refunded': Color(0xFFF59E0B), 'Other': Color(0xFF8B5CF6)};
    final entries = colors.keys.where(counts.containsKey).toList();
    final ring = SizedBox(width: 120, height: 120, child: CustomPaint(
      painter: _StatusPainter(entries.map((k) => counts[k]!).toList(), entries.map((k) => colors[k]!).toList()),
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${orders.length}', style: Theme.of(context).textTheme.headlineMedium), const Text('Orders'),
      ]))));
    final legend = Column(children: [
      for (final key in entries) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
        Icon(Icons.circle, size: 10, color: colors[key]), const SizedBox(width: 6),
        Expanded(child: Text(key, style: Theme.of(context).textTheme.bodySmall)),
        Text('${counts[key]} (${(100 * counts[key]! / orders.length).toStringAsFixed(1)}%)', style: Theme.of(context).textTheme.bodySmall),
      ])),
    ]);
    return B2BSurface(radius: 16, showShadow: false, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Orders by Status', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 14),
      if (orders.isEmpty) const Text('No orders in this period.')
      else LayoutBuilder(builder: (context, constraints) => constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(14) > 19
        ? Column(children: [ring, const SizedBox(height: 12), legend])
        : Row(children: [ring, const SizedBox(width: 12), Expanded(child: legend)])),
    ]));
  }
}

class _StatusPainter extends CustomPainter {
  const _StatusPainter(this.counts, this.colors);
  final List<int> counts;
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    final total = counts.fold<int>(0, (sum, n) => sum + n);
    if (total == 0) return;
    final rect = (Offset.zero & size).deflate(11);
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 18;
    var start = -math.pi / 2;
    for (var i = 0; i < counts.length; i++) {
      final sweep = 2 * math.pi * counts[i] / total;
      canvas.drawArc(rect, start, sweep, false, paint..color = colors[i]);
      start += sweep;
    }
  }
  @override
  bool shouldRepaint(covariant _StatusPainter oldDelegate) => true;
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
                            CurrencyController.instance.format(packages[index].revenue, fromCurrency: currency),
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

List<_DailyRevenue> _dailyRevenue(List<MobileOrderSummary> orders, DateTime start, DateTime end, {required bool countOrders}) {
  final first = DateTime.utc(start.year, start.month, start.day);
  final last = DateTime.utc(end.year, end.month, end.day);
  final days = last.difference(first).inDays + 1;
  final step = math.max(1, (days / 30).ceil());
  final buckets = List<double>.filled((days / step).ceil(), 0);
  for (final order in orders) {
    final date = order.createdAt?.toLocal();
    if (date == null) continue;
    final day = DateTime.utc(date.year, date.month, date.day).difference(first).inDays;
    if (day < 0 || day >= days) continue;
    buckets[day ~/ step] += countOrders ? 1.0 : order.amount;
  }
  return List.generate(buckets.length, (i) => _DailyRevenue(
    label: DateFormat('MMM d').format(first.add(Duration(days: i * step))), amount: buckets[i],
  ));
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
    final area = Path.from(path)..lineTo(size.width, size.height - 50)..lineTo(0, size.height - 50)..close();
    canvas.drawPath(area, Paint()..shader = LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [AppColors.primary.withValues(alpha: .30), AppColors.primary.withValues(alpha: .02)],
    ).createShader(Offset.zero & size));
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
