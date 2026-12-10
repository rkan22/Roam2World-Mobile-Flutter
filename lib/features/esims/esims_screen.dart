import 'dart:async';

import 'package:flutter/material.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';
import '../../shared/widgets/r2w_toast.dart';
import 'esim_catalog.dart';
import 'esims_repository.dart';
import 'verified_usage.dart';
import 'provider_lifecycle_repository.dart';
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
  int selectedTab = 0;
  bool _loading = true;
  String? _error;
  List<MobileEsim> _esims = const [];
  final _lifecycle = ProviderLifecycleRepository();
  final Map<int, VerifiedUsage> _usage = {};
  final Set<int> _checking = {};
  final Set<int> _failed = {};
  int _generation = 0;

  String? get _status => switch (selectedTab) {
    1 => 'active',
    2 => 'expired',
    3 => 'installed',
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _load();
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
    final generation = ++_generation;
    setState(() {
      _usage.clear();
      _checking.clear();
      _failed.clear();
      _loading = true;
      _error = null;
    });
    try {
      final result = await _repository.fetchEsims(
        search: _searchController.text,
        status: _status,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _esims = result.esims;
        for (final item in _esims) {
          final snapshot = VerifiedUsage.normalize(item.providerKey.toLowerCase(), item.usage);
          if (snapshot != null) _usage[item.id] = snapshot;
        }
      });
    } on ApiException catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = 'eSIMs could not be loaded.');
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  bool _canCheck(MobileEsim item) =>
      item.id > 0 && const ['worldmove', 'tsim', 'activationsim', 'tiekom', 'cxtravel']
          .contains(item.providerKey.toLowerCase());

  Future<void> _checkUsage(MobileEsim item) async {
    if (!_canCheck(item) || _checking.contains(item.id) || _checking.isNotEmpty) return;
    final generation = _generation;
    final provider = item.providerKey.toLowerCase();
    setState(() { _checking.add(item.id); _failed.remove(item.id); });
    try {
      final response = provider == 'cxtravel'
          ? await _lifecycle.checkCxtravelOwnedUsage(item.id)
          : await _lifecycle.checkVerifiedUsage(provider: provider, iccid: item.iccid,
              reference: item.activationSimReference, refresh: true);
      final snapshot = VerifiedUsage.normalize(provider, response);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (snapshot != null) { _usage[item.id] = snapshot; }
        else { _failed.add(item.id); }
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed.add(item.id));
    } finally {
      if (mounted && generation == _generation) setState(() => _checking.remove(item.id));
    }
  }

  int get _activeCount => _esims.where((e) {
    final value = e.status.toLowerCase();
    return value == 'active' || value == 'activated';
  }).length;

  int get _readyCount => _esims.where((e) => e.hasQr).length;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 2),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: WorkspaceLayout.pagePadding(context, top: 14, bottom: 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'eSIM Workspace',
                          style: theme.textTheme.headlineLarge,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Manage customer provisioning and lifecycle.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'eSIM history',
                    onPressed: () => context.push('/esims/history'),
                    icon: const Icon(Icons.history_rounded),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    onPressed: () => context.push('/notifications'),
                    icon: const Icon(Icons.notifications_none_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _SummaryCard(
                      label: 'Total eSIMs',
                      value: '${_esims.length}',
                      icon: Icons.sim_card_rounded,
                      color: AppColors.primary,
                      soft: AppColors.primaryLight,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SummaryCard(
                      label: 'Active',
                      value: '$_activeCount',
                      icon: Icons.bolt_rounded,
                      color: AppColors.success,
                      soft: AppColors.successSoft,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SummaryCard(
                      label: 'QR ready',
                      value: '$_readyCount',
                      icon: Icons.qr_code_2_rounded,
                      color: AppColors.sky,
                      soft: const Color(0xFFEAF7FE),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: const InputDecoration(
                  hintText: 'Search customer, ICCID or package',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 42,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: tabs.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => ChoiceChip(
                    label: Text(tabs[index]),
                    selected: selectedTab == index,
                    onSelected: (_) {
                      setState(() => selectedTab = index);
                      _load();
                    },
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (_loading)
                const ContentLoadingState(label: 'Loading eSIMs...')
              else if (_error != null)
                ContentErrorState(message: _error!, onRetry: _load)
              else if (_esims.isEmpty)
                ContentEmptyState(
                  icon: Icons.sim_card_outlined,
                  title: 'No eSIMs found',
                  message: 'Try another search or status filter.',
                  actionLabel: 'Clear filters',
                  onAction: () {
                    _searchController.clear();
                    setState(() => selectedTab = 0);
                    _load();
                  },
                )
              else
                for (var index = 0; index < _esims.length; index++) ...[
                  _EsimCard(
                    esim: _esims[index],
                    usage: _usage[_esims[index].id],
                    checking: _checking.contains(_esims[index].id),
                    failed: _failed.contains(_esims[index].id),
                    onCheck: _canCheck(_esims[index]) && _checking.isEmpty
                        ? () => _checkUsage(_esims[index]) : null,
                    onTap: () =>
                        context.push('/esims/detail', extra: _esims[index]),
                  ),
                  if (index != _esims.length - 1) const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.soft,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(B2BRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: theme.brightness == Brightness.light
            ? B2BShadows.card
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(fontSize: 19),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _EsimCard extends StatelessWidget {
  const _EsimCard({required this.esim, required this.onTap,
    this.usage, this.checking = false, this.failed = false, this.onCheck});
  final VerifiedUsage? usage;
  final bool checking, failed;
  final VoidCallback? onCheck;

  final MobileEsim esim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = esim.status.toLowerCase();
    final active = value == 'active' || value == 'activated';
    final expired = value.contains('expired');
    final color = active
        ? AppColors.success
        : expired
        ? AppColors.warning
        : AppColors.primary;
    final soft = active
        ? AppColors.successSoft
        : expired
        ? AppColors.warningSoft
        : AppColors.primaryLight;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(B2BRadius.xl),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(B2BRadius.xl),
        child: Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(B2BRadius.xl),
            border: Border.all(color: theme.colorScheme.outlineVariant),
            boxShadow: theme.brightness == Brightness.light
                ? B2BShadows.card
                : null,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    height: 50,
                    width: 50,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(Icons.sim_card_rounded, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          esimDisplayPackageName(esim.packageName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          esim.customerName.isEmpty
                              ? 'Customer not assigned'
                              : esim.customerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      esimDisplayStatus(
                        esim.hasQr ? 'ready_to_install' : esim.status,
                      ),
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    _InfoLine(
                      label: 'ICCID',
                      value: esim.iccid.isEmpty
                          ? 'Pending provisioning'
                          : esim.iccid,
                      icon: esim.iccid.isEmpty ? null : Icons.copy_rounded,
                      onTap: esim.iccid.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: esim.iccid),
                              );
                              if (!context.mounted) return;
                              R2WToast.info(context, 'ICCID copied.');
                            },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 13),
              _UsageSummary(usage: usage, checking: checking, failed: failed, onCheck: onCheck,
                recordedExpiry: esim.expiresAt),
              const SizedBox(height: 13),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: esim.hasQr
                          ? AppColors.accentSoft
                          : AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      esim.hasQr
                          ? Icons.qr_code_2_rounded
                          : Icons.hourglass_top_rounded,
                      size: 18,
                      color: esim.hasQr ? AppColors.accent : AppColors.warning,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      esim.hasQr
                          ? 'Installation package ready'
                          : 'Provisioning in progress',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    'Manage',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.label,
    required this.value,
    this.icon,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(B2BRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 64,
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 8),
              Icon(icon, size: 17, color: AppColors.primary),
            ],
          ],
        ),
      ),
    ),
  );
}

class _UsageSummary extends StatelessWidget {
  const _UsageSummary({required this.usage, required this.checking,
    required this.failed, required this.onCheck, required this.recordedExpiry});
  final VerifiedUsage? usage;
  final bool checking, failed;
  final VoidCallback? onCheck;
  final DateTime? recordedExpiry;

  String _gb(double value) => '${value.toStringAsFixed(2)} GB';
  String _date(DateTime date) => date.toLocal().toIso8601String().substring(0, 10);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final u = usage;
    final expiry = DateTime.tryParse(u?.expiresAt ?? '');
    final deadline = DateTime.tryParse(u?.activationDeadline ?? '');
    final multiple = (u?.packageCount ?? 0) > 1;
    final latest = DateTime.tryParse(u?.latestPackageExpiry ?? '');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(u?.remaining != null
          ? '${_gb(u!.remaining!)} remaining'
          : 'Remaining data unavailable',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
        if (onCheck != null || checking)
          IconButton(tooltip: 'Check usage', onPressed: onCheck,
            icon: checking ? const SizedBox(width: 18, height: 18,
              child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh)),
      ]),
      if (u?.used != null) Text('${u!.monthly ? 'Monthly used' : 'Used'}: ${_gb(u.used!)}'),
      if (u?.total != null) Text('Total: ${_gb(u!.total!)}'),
      if (u?.remaining != null && u?.total != null && u!.total! > 0)
        Padding(padding: const EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(value: (u.remaining! / u.total!).clamp(0.0, 1.0).toDouble())),
      if (u?.highSpeed != null) Text('High-speed balance: ${_gb(u!.highSpeed!)}'),
      if (u?.estimatedRemaining != null && !failed && !u!.stale)
        Text('Estimated monthly balance: ${_gb(u.estimatedRemaining!)} (not supplier verified)'),
      if (expiry != null) Text('${multiple ? 'Next package expiry' : 'Plan expiry'}: ${_date(expiry)}')
      else if (deadline != null) Text('Activation deadline: ${_date(deadline)}')
      else if (recordedExpiry != null) Text('Recorded expiry: ${_date(recordedExpiry!)}'),
      if (multiple) ...[
        Text('Active packages: ${u!.packageCount}'),
        Text('Last package expiry: ${latest == null ? 'Not verified' : _date(latest)}'),
        if (expiry != null)
          Text('Until next expiry: ${(expiry.difference(DateTime.now()).inSeconds / 86400).ceil().clamp(0, 99999)} days'),
        const Text('Each package has its own expiry date. Data balance may decrease as packages expire.'),
      ],
      if (u?.observedAt != null) Text('Observed: ${u!.observedAt}'),
      if (failed || u?.stale == true) const Text('Last known data / live check unavailable'),
    ]);
  }
}
