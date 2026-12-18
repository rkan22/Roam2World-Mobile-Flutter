import 'package:flutter/material.dart';
import '../../design_system/components/b2b_workspace_layout.dart';

import '../../shared/widgets/r2w_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_exception.dart';
import '../../core/currency/currency_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/components/b2b_metric_card.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import '../dashboard/dashboard_topup_sheet.dart';
import 'wallet_data.dart';
import 'wallet_repository.dart';
import 'wallet_request.dart';
import 'widgets/wallet_adaptive_sections.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final _repository = WalletRepository();
  bool _loading = true;
  bool _showingStaleData = false;
  String? _error;
  WalletData? _wallet;
  List<WalletRequest> _requests = const [];
  final Set<int> _processingRequests = <int>{};
  int _selectedFilter = 0;
  int _selectedAdminSection = 0;
  int _adminVisibleLimit = 5;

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
    setState(() {
      _loading = _wallet == null;
      _error = null;
    });
    try {
      final wallet = await _repository.fetchWallet(forceRefresh: forceRefresh);
      final requests = await _loadRequests(wallet.role);
      if (!mounted) return;
      setState(() {
        _wallet = wallet;
        _requests = requests;
        _showingStaleData = _repository.lastFetchUsedStale;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Wallet could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<List<WalletRequest>> _loadRequests(String role) async {
    try {
      if (role.toLowerCase() == 'admin') {
        return await _repository.fetchReviewRequests(
          reviewerRole: role,
          status: 'all',
        );
      }
      if (role.toLowerCase() == 'reseller') {
        final groups = await Future.wait([
          _repository.fetchTopUpRequests(),
          _repository.fetchReviewRequests(reviewerRole: role),
        ]);
        return [...groups[0], ...groups[1]];
      }
      return await _repository.fetchTopUpRequests();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _reviewRequest(
    WalletRequest request, {
    required bool approve,
    String? note,
  }) async {
    if (_processingRequests.contains(request.id)) return;
    setState(() => _processingRequests.add(request.id));
    try {
      final updated = await _repository.reviewRequest(
        request: request,
        approve: approve,
        note: note,
      );
      if (!mounted) return;
      setState(() {
        _requests = _requests
            .map(
              (item) =>
                  item.id == updated.id &&
                      item.requestType == updated.requestType
                  ? updated
                  : item,
            )
            .toList();
      });
      if (approve) {
        R2WToast.success(context, 'Wallet request approved.');
      } else {
        R2WToast.warning(context, 'Wallet request rejected.');
      }
      await _load(forceRefresh: true);
    } on ApiException catch (error) {
      if (mounted) {
        R2WToast.error(context, error.message);
      }
    } finally {
      if (mounted) setState(() => _processingRequests.remove(request.id));
    }
  }

  Future<void> _confirmReview(
    WalletRequest request, {
    required bool approve,
  }) async {
    final noteController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          approve ? 'Approve wallet request?' : 'Reject wallet request?',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${request.currency} ${request.amount.toStringAsFixed(2)} will be ${approve ? 'approved' : 'rejected'}.',
            ),
            const SizedBox(height: B2BSpacing.md),
            TextField(
              controller: noteController,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: approve
                    ? 'Review note (optional)'
                    : 'Reason (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
    final note = noteController.text;
    noteController.dispose();
    if (confirmed == true && mounted) {
      await _reviewRequest(request, approve: approve, note: note);
    }
  }

  Future<void> _showAdminWalletAction(
    WalletRequest request, {
    required bool refund,
  }) async {
    final amountController = TextEditingController();
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var submitting = false;
    String? submitError;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(refund ? 'Refund wallet funds' : 'Adjust wallet balance'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amountController,
                  enabled: !submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: refund ? 'Refund amount' : 'Adjustment amount',
                    prefixText: '${request.currency} ',
                    helperText: refund
                        ? 'A positive amount will be reversed.'
                        : 'Use a negative amount to reduce the balance.',
                  ),
                  validator: (value) {
                    final amount = double.tryParse(value?.trim() ?? '');
                    if (amount == null ||
                        amount == 0 ||
                        (refund && amount < 0)) {
                      return refund
                          ? 'Enter an amount greater than zero.'
                          : 'Enter a non-zero amount.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: B2BSpacing.md),
                TextFormField(
                  controller: reasonController,
                  enabled: !submitting,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a reason for the ledger.'
                      : null,
                ),
                if (submitError != null) ...[
                  const SizedBox(height: B2BSpacing.sm),
                  Text(
                    submitError!,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      setDialogState(() {
                        submitting = true;
                        submitError = null;
                      });
                      try {
                        final amount = double.parse(
                          amountController.text.trim(),
                        );
                        if (refund) {
                          await _repository.refundTopUpRequest(
                            requestId: request.id,
                            amount: amount,
                            reason: reasonController.text,
                          );
                        } else {
                          await _repository.adjustTopUpRequest(
                            requestId: request.id,
                            amount: amount,
                            reason: reasonController.text,
                          );
                        }
                        if (!mounted || !dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        R2WToast.success(
                          this.context,
                          refund
                              ? 'Wallet refund completed.'
                              : 'Wallet adjustment completed.',
                        );
                        await _load(forceRefresh: true);
                      } on ApiException catch (error) {
                        setDialogState(() => submitError = error.message);
                      } finally {
                        if (dialogContext.mounted) {
                          setDialogState(() => submitting = false);
                        }
                      }
                    },
              child: Text(submitting ? 'Processing...' : 'Confirm'),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    reasonController.dispose();
  }

  String _money(double value, String currency, {bool verified = true}) =>
      verified && value.isFinite && const ['USD', 'EUR', 'TRY', 'GBP'].contains(currency)
          ? CurrencyController.instance.format(value, fromCurrency: currency)
          : 'Unavailable';

  List<WalletTransaction> _visibleTransactions(WalletData wallet) {
    return switch (_selectedFilter) {
      1 => wallet.transactions.where((item) => item.hasVerifiedDirection && item.isCredit).toList(),
      2 => wallet.transactions.where((item) => item.hasVerifiedDirection && !item.isCredit).toList(),
      _ => wallet.transactions,
    };
  }

  Future<void> _showTopUpRequest(WalletData wallet) async {
    if (!wallet.canRequestTopUp) return;
    if (wallet.role == 'reseller' && wallet.currency == 'EUR' && !_showingStaleData) {
      final submitted = await showDashboardTopUpSheet(context,
        currency: wallet.currency, repository: _repository, allowEurCheckout: true);
      if (submitted == true && mounted) await _load(forceRefresh: true);
      return;
    }
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var submitting = false;
    String? submitError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          Future<void> submit() async {
            if (!(formKey.currentState?.validate() ?? false) || submitting) {
              return;
            }
            setSheetState(() {
              submitting = true;
              submitError = null;
            });
            try {
              final request = await _repository.createTopUpRequest(
                amount: double.parse(amountController.text.trim()),
                currency: wallet.currency,
                note: noteController.text,
              );
              if (!mounted || !sheetContext.mounted) return;
              Navigator.of(sheetContext).pop();
              R2WToast.success(
                this.context,
                '${request.currency} ${request.amount.toStringAsFixed(2)} top-up request created. Status: ${request.status}.',
              );
              await _load(forceRefresh: true);
            } on ApiException catch (error) {
              setSheetState(() => submitError = error.message);
            } catch (_) {
              setSheetState(
                () => submitError = 'Top-up request could not be created.',
              );
            } finally {
              if (sheetContext.mounted) setSheetState(() => submitting = false);
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              B2BSpacing.lg,
              B2BSpacing.xxs,
              B2BSpacing.lg,
              MediaQuery.viewInsetsOf(context).bottom + B2BSpacing.xl,
            ),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(B2BRadius.md),
                    ),
                    child: const Icon(
                      Icons.add_card_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: B2BSpacing.md),
                  Text(
                    'Request wallet top-up',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: B2BSpacing.xs),
                  const Text(
                    'Create a funding request for your business wallet. Your available funds update after approval.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: B2BSpacing.lg),
                  TextFormField(
                    controller: amountController,
                    enabled: !submitting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Top-up amount',
                      prefixText: '${wallet.currency} ',
                      prefixIcon: const Icon(Icons.payments_outlined),
                    ),
                    validator: (value) {
                      final amount = double.tryParse(value?.trim() ?? '');
                      if (amount == null || amount <= 0) {
                        return 'Enter an amount greater than zero.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: B2BSpacing.md),
                  TextFormField(
                    controller: noteController,
                    enabled: !submitting,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Reference note (optional)',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                  if (submitError != null) ...[
                    const SizedBox(height: B2BSpacing.sm),
                    Text(
                      submitError!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: B2BSpacing.lg),
                  FilledButton.icon(
                    onPressed: submitting ? null : submit,
                    icon: submitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_upward_rounded),
                    label: Text(
                      submitting ? 'Sending request...' : 'Send top-up request',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    amountController.dispose();
    noteController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: WorkspaceLayout.pagePadding(context),
            children: [
              _Header(
                admin: _wallet?.isAdmin == true,
                onBack: () {
                  final router = GoRouter.of(context);
                  if (router.canPop()) {
                    router.pop();
                  } else {
                    router.go('/dashboard');
                  }
                },
                onRefresh: () => _load(forceRefresh: true),
              ),
              if (_showingStaleData) ...[
                const SizedBox(height: B2BSpacing.md),
                const _StaleDataBanner(),
              ],
              const SizedBox(height: B2BSpacing.lg),
              if (_loading)
                const ContentLoadingState(label: 'Loading wallet...')
              else if (_error != null && _wallet == null)
                ContentErrorState(
                  message: _error!,
                  onRetry: () => _load(forceRefresh: true),
                )
              else if (_wallet != null)
                _content(_wallet!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(WalletData wallet) {
    final transactions = _visibleTransactions(wallet);
    final sortedRequests = [..._requests]
      ..sort((a, b) {
        if (a.isPending == b.isPending) return 0;
        return a.isPending ? -1 : 1;
      });
    final visibleTransactions = wallet.isAdmin
        ? transactions.take(_adminVisibleLimit).toList(growable: false)
        : transactions;
    final visibleRequests = wallet.isAdmin
        ? sortedRequests.take(_adminVisibleLimit).toList(growable: false)
        : sortedRequests;

    final transactionSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(
          title: 'Recent transactions',
          subtitle: 'Latest wallet credits and debits',
        ),
        const SizedBox(height: B2BSpacing.sm),
        _TransactionFilters(
          selectedIndex: _selectedFilter,
          onSelected: (index) => setState(() {
            _selectedFilter = index;
            _adminVisibleLimit = 5;
          }),
        ),
        const SizedBox(height: B2BSpacing.md),
        if (visibleTransactions.isEmpty)
          const ContentEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No transactions found',
            message: 'Wallet activity matching this filter will appear here.',
          )
        else
          for (var index = 0; index < visibleTransactions.length; index++) ...[
            _TransactionTile(transaction: visibleTransactions[index]),
            if (index != visibleTransactions.length - 1)
              const SizedBox(height: B2BSpacing.sm),
          ],
        if (wallet.isAdmin &&
            visibleTransactions.length < transactions.length) ...[
          const SizedBox(height: B2BSpacing.md),
          _ShowMoreButton(
            remaining: transactions.length - visibleTransactions.length,
            onPressed: () => setState(() => _adminVisibleLimit += 5),
          ),
        ],
      ],
    );

    final requestSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(
          title: 'Wallet requests',
          subtitle: 'Review funding requests and their current status',
        ),
        const SizedBox(height: B2BSpacing.md),
        if (visibleRequests.isEmpty)
          const ContentEmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'No wallet requests',
            message: 'New funding requests will appear here.',
          )
        else
          for (var index = 0; index < visibleRequests.length; index++) ...[
            _WalletRequestTile(
              request: visibleRequests[index],
              processing: _processingRequests.contains(
                visibleRequests[index].id,
              ),
              onApprove:
                  visibleRequests[index].requestType.isNotEmpty &&
                      visibleRequests[index].isPending
                  ? () => _confirmReview(visibleRequests[index], approve: true)
                  : null,
              onReject:
                  visibleRequests[index].requestType.isNotEmpty &&
                      visibleRequests[index].isPending
                  ? () => _confirmReview(visibleRequests[index], approve: false)
                  : null,
              onAdjust:
                  visibleRequests[index].requestType == 'reseller_topup_request'
                  ? () => _showAdminWalletAction(
                      visibleRequests[index],
                      refund: false,
                    )
                  : null,
              onRefund:
                  visibleRequests[index].requestType ==
                          'reseller_topup_request' &&
                      !visibleRequests[index].isPending
                  ? () => _showAdminWalletAction(
                      visibleRequests[index],
                      refund: true,
                    )
                  : null,
            ),
            if (index != visibleRequests.length - 1)
              const SizedBox(height: B2BSpacing.sm),
          ],
        if (wallet.isAdmin && visibleRequests.length < _requests.length) ...[
          const SizedBox(height: B2BSpacing.md),
          _ShowMoreButton(
            remaining: _requests.length - visibleRequests.length,
            onPressed: () => setState(() => _adminVisibleLimit += 5),
          ),
        ],
      ],
    );

    return WalletAdaptiveSections(
      summary: wallet.isAdmin
          ? _AdminFinanceOverview(
              entryCount: wallet.transactions.length,
              pendingCount: wallet.secondaryAmount.toInt(),
              currency: wallet.currency,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BalanceHero(
                  wallet: wallet,
                  amount: _money(wallet.availableAmount, wallet.currency, verified: wallet.availableVerified),
                  onTopUp: () => _showTopUpRequest(wallet),
                ),
                const SizedBox(height: B2BSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: B2BMetricCard(
                        label: wallet.isDealer
                            ? 'Current balance'
                            : 'Current credit',
                        value: _money(wallet.currentAmount, wallet.currency, verified: wallet.currentVerified),
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                    ),
                    const SizedBox(width: B2BSpacing.sm),
                    Expanded(
                      child: B2BMetricCard(
                        label: wallet.secondaryLabel,
                        value: _money(wallet.secondaryAmount, wallet.currency, verified: wallet.secondaryVerified),
                        icon: wallet.isDealer
                            ? Icons.trending_down_rounded
                            : Icons.credit_score_rounded,
                      ),
                    ),
                  ],
                ),
              ],
            ),
      transactions: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wallet.isAdmin) ...[
            _AdminWalletTabs(
              selectedIndex: _selectedAdminSection,
              requestCount: _requests.length,
              onSelected: (index) {
                setState(() {
                  _selectedAdminSection = index;
                  _adminVisibleLimit = 5;
                });
              },
            ),
            const SizedBox(height: B2BSpacing.lg),
          ],
          if (!wallet.isAdmin || _selectedAdminSection == 0)
            transactionSection
          else
            requestSection,
          if (!wallet.isAdmin && _requests.isNotEmpty) ...[
            const SizedBox(height: B2BSpacing.xl),
            requestSection,
          ],
        ],
      ),
    );
  }
}

class _AdminFinanceOverview extends StatelessWidget {
  const _AdminFinanceOverview({
    required this.entryCount,
    required this.pendingCount,
    required this.currency,
  });

  final int entryCount;
  final int pendingCount;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x20020817),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -22,
            bottom: -38,
            child: Icon(
              Icons.account_balance_wallet_outlined,
              size: 130,
              color: Colors.white.withValues(alpha: .045),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: .18),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(
                      Icons.account_balance_outlined,
                      color: AppColors.accent,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Finance Control',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Wallet activity & approvals',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(B2BRadius.pill),
                    ),
                    child: const Text(
                      'LIVE',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _FinanceMetric(
                      label: 'Entries',
                      value: '$entryCount',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _FinanceMetric(
                      label: 'Pending',
                      value: '$pendingCount',
                      highlight: pendingCount > 0,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _FinanceMetric(label: 'Currency', value: currency),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FinanceMetric extends StatelessWidget {
  const _FinanceMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: highlight
              ? AppColors.warning.withValues(alpha: .35)
              : Colors.white.withValues(alpha: .08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: highlight ? AppColors.warning : Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowMoreButton extends StatelessWidget {
  const _ShowMoreButton({required this.remaining, required this.onPressed});

  final int remaining;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.expand_more_rounded),
        label: Text('Show more ($remaining)'),
      ),
    );
  }
}

class _AdminWalletTabs extends StatelessWidget {
  const _AdminWalletTabs({
    required this.selectedIndex,
    required this.requestCount,
    required this.onSelected,
  });

  final int selectedIndex;
  final int requestCount;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(B2BRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _AdminWalletTab(
              label: 'Transactions',
              icon: Icons.receipt_long_outlined,
              selected: selectedIndex == 0,
              onTap: () => onSelected(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _AdminWalletTab(
              label: 'Requests ($requestCount)',
              icon: Icons.account_balance_wallet_outlined,
              selected: selectedIndex == 1,
              onTap: () => onSelected(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminWalletTab extends StatelessWidget {
  const _AdminWalletTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(B2BRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(B2BRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletRequestTile extends StatelessWidget {
  const _WalletRequestTile({
    required this.request,
    required this.processing,
    this.onApprove,
    this.onReject,
    this.onAdjust,
    this.onRefund,
  });

  final WalletRequest request;
  final bool processing;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onAdjust;
  final VoidCallback? onRefund;

  @override
  Widget build(BuildContext context) {
    final requester = request.requesterName.isNotEmpty
        ? request.requesterName
        : request.requesterEmail;
    return B2BSurface(
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  requester.isEmpty ? 'Funding request' : requester,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${request.currency} ${request.amount.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: B2BSpacing.xs),
          Text(
            request.status.toUpperCase(),
            style: TextStyle(
              color: request.isPending
                  ? AppColors.warning
                  : AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (request.note.isNotEmpty) ...[
            const SizedBox(height: B2BSpacing.xs),
            Text(request.note),
          ],
          if (onApprove != null && onReject != null) ...[
            const SizedBox(height: B2BSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: processing ? null : onReject,
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: B2BSpacing.sm),
                Expanded(
                  child: FilledButton(
                    onPressed: processing ? null : onApprove,
                    child: Text(processing ? 'Processing...' : 'Approve'),
                  ),
                ),
              ],
            ),
          ],
          if (onAdjust != null || onRefund != null) ...[
            const SizedBox(height: B2BSpacing.sm),
            Wrap(
              spacing: B2BSpacing.sm,
              runSpacing: B2BSpacing.xs,
              children: [
                if (onAdjust != null)
                  OutlinedButton.icon(
                    onPressed: processing ? null : onAdjust,
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Adjust'),
                  ),
                if (onRefund != null)
                  OutlinedButton.icon(
                    onPressed: processing ? null : onRefund,
                    icon: const Icon(Icons.undo_rounded),
                    label: const Text('Refund'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.admin,
    required this.onBack,
    required this.onRefresh,
  });

  final bool admin;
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
                admin ? 'Finance' : 'Wallet',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: B2BSpacing.xxs),
              Text(
                admin
                    ? 'Wallet control & approval center'
                    : 'Business funds & settlement activity',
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

class _BalanceHero extends StatelessWidget {
  const _BalanceHero({
    required this.wallet,
    required this.amount,
    required this.onTopUp,
  });

  final WalletData wallet;
  final String amount;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: B2BGradients.primary,
        borderRadius: BorderRadius.circular(B2BRadius.xl),
        boxShadow: B2BShadows.hero,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(B2BRadius.xl),
        child: Stack(
          children: [
            Positioned(
              right: -45,
              top: -55,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: .08),
                ),
              ),
            ),
            Positioned(
              left: -75,
              bottom: -95,
              child: Container(
                width: 230,
                height: 180,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(B2BRadius.full),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .07),
                    width: 26,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(B2BSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: B2BSpacing.sm,
                          vertical: B2BSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(B2BRadius.pill),
                        ),
                        child: Text(
                          wallet.role.isEmpty
                              ? 'BUSINESS WALLET'
                              : wallet.role.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .8,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(B2BRadius.md),
                        ),
                        child: const Icon(
                          Icons.shield_outlined,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: B2BSpacing.xl),
                  Text(
                    wallet.isAdmin
                        ? 'Wallet operations'
                        : wallet.isDealer
                        ? 'Available balance'
                        : 'Available credit',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: B2BSpacing.xs),
                  Text(
                    wallet.isAdmin
                        ? '${wallet.transactions.length} recent entries'
                        : amount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: B2BSpacing.xs),
                  Text(
                    wallet.isAdmin
                        ? 'Review live reseller, dealer and payment activity'
                        : wallet.isDealer
                        ? 'Available for new orders and settlements'
                        : 'Available credit for new eSIM orders',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: B2BSpacing.xl),
                  Row(
                    children: [
                      if (wallet.canRequestTopUp)
                        FilledButton.icon(
                          onPressed: onTopUp,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.primary,
                          ),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add funds'),
                        ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: B2BSpacing.sm,
                          vertical: B2BSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(B2BRadius.pill),
                        ),
                        child: Text(
                          wallet.currency,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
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
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: B2BSpacing.xxs),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _TransactionFilters extends StatelessWidget {
  const _TransactionFilters({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    const labels = ['All', 'Credits', 'Debits'];
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: B2BSpacing.xs),
        itemBuilder: (context, index) => ChoiceChip(
          label: Text(labels[index]),
          selected: selectedIndex == index,
          onSelected: (_) => onSelected(index),
        ),
      ),
    );
  }
}

class _StaleDataBanner extends StatelessWidget {
  const _StaleDataBanner();

  @override
  Widget build(BuildContext context) => B2BSurface(
    showShadow: false,
    backgroundColor: AppColors.warning.withValues(alpha: .1),
    borderColor: AppColors.warning.withValues(alpha: .35),
    child: const Row(
      children: [
        Icon(Icons.cloud_off_rounded, color: AppColors.warning),
        SizedBox(width: B2BSpacing.sm),
        Expanded(
          child: Text(
            'Could not refresh. Showing the last available wallet data.',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({required this.transaction});

  final WalletTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final positive = transaction.isCredit;
    final color = !transaction.hasVerifiedDirection || !transaction.hasVerifiedAmount ? AppColors.textSecondary : positive ? AppColors.success : AppColors.danger;
    final sign = !transaction.hasVerifiedDirection ? '' : positive ? '+' : '-';
    final date = transaction.createdAt == null
        ? transaction.status
        : DateFormat(
            'dd MMM yyyy, HH:mm',
          ).format(transaction.createdAt!.toLocal());
    final title = transaction.description.isEmpty
        ? _titleCase(transaction.type)
        : transaction.description;

    return B2BSurface(
      child: Row(
        children: [
          Container(
            height: 48,
            width: 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(B2BRadius.md),
            ),
            child: Icon(
              positive ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: color,
            ),
          ),
          const SizedBox(width: B2BSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: B2BSpacing.xxs),
                Text(
                  date.isEmpty ? 'Recently' : date,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: B2BSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                transaction.hasVerifiedAmount ? '$sign${transaction.currency} ${transaction.displayAmount.toStringAsFixed(2)}' : 'Unverified amount',
                style: TextStyle(color: color, fontWeight: FontWeight.w900),
              ),
              if (transaction.status.isNotEmpty) ...[
                const SizedBox(height: B2BSpacing.xxs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(B2BRadius.pill),
                  ),
                  child: Text(
                    _titleCase(transaction.status),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

String _titleCase(String value) {
  final normalized = value.trim().replaceAll('_', ' ');
  if (normalized.isEmpty) return 'Transaction';
  return normalized
      .split(' ')
      .where((part) => part.isNotEmpty)
      .map(
        (part) => '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
      )
      .join(' ');
}
