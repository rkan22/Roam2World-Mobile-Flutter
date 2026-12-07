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
import '../../design_system/tokens/b2b_tokens.dart';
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
  int selectedTab = 0;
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
      final result = await _repository.fetchEsims();
      if (!mounted || requestId != _requestId) return;
      final term = _searchController.text.trim().toLowerCase();
      final visible = result.esims.where((e) {
        final status = e.status.toLowerCase();
        if (selectedTab == 1 && status != 'active' && status != 'activated') return false;
        if (selectedTab == 2 && status != 'expired') return false;
        if (selectedTab == 3 && status != 'installed' &&
            e.installStatus.toLowerCase() != 'installed') return false;
        return term.isEmpty || [e.iccid, e.customerName, e.packageName]
            .any((v) => v.toLowerCase().contains(term));
      }).toList();
      setState(() {
        _summaryEsims = result.esims;
        _summaryLoaded = true;
        _esims = visible;
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() => _error = 'eSIMs could not be loaded.');
    } finally {
      if (mounted && requestId == _requestId) setState(() => _loading = false);
    }
  }

  int get _activeCount => _summaryEsims.where((e) {
    final value = e.status.toLowerCase();
    return value == 'active' || value == 'activated';
  }).length;

  int get _readyCount => _summaryEsims.where((e) => e.hasQr).length;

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
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
            children: [
              _header(context),
              const SizedBox(height: 10),
              Stack(children: [
                Positioned(right: 0, top: 0, bottom: 0,
                  child: IgnorePointer(child: Opacity(opacity: .42,
                    child: Image.asset('assets/images/dashboard/world_map.png',
                      width: 110, fit: BoxFit.contain)))),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('My SIMs', style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900)),
                  Text('Manage your eSIM cards', style: theme.textTheme.bodySmall),
                ]),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                for (final item in [
                  ('Loaded eSIMs', _summaryEsims.length, Icons.sim_card_rounded, AppColors.primary, AppColors.primaryLight),
                  ('Active', _activeCount, Icons.bolt_rounded, AppColors.success, AppColors.successSoft),
                  ('Expired', _summaryEsims.where((e) => e.status.toLowerCase() == 'expired').length,
                    Icons.schedule_rounded, AppColors.warning, AppColors.warningSoft),
                  ('QR Ready', _readyCount, Icons.qr_code_2_rounded, AppColors.sky, const Color(0xFFEAF7FE)),
                ]) ...[
                  if (item.$1 != 'Loaded eSIMs') const SizedBox(width: 5),
                  Expanded(child: _SummaryCard(label: item.$1,
                    value: _summaryLoaded ? '${item.$2}' : '—',
                    icon: item.$3, color: item.$4, soft: item.$5)),
                ],
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                  contextMenuBuilder: (context, state) => AdaptiveTextSelectionToolbar.buttonItems(
                    anchors: state.contextMenuAnchors, buttonItems: state.contextMenuButtonItems),
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    hintText: 'Search customer, ICCID or package',
                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                  ),
                )),
                IconButton(tooltip: 'eSIM history', onPressed: () {
                  FocusScope.of(context).unfocus();
                  context.push('/esims/history');
                }, icon: const Icon(Icons.history_rounded)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                for (var index = 0; index < tabs.length; index++) ...[
                  if (index > 0) const SizedBox(width: 5),
                  Expanded(child: ChoiceChip(
                    label: Center(child: FittedBox(fit: BoxFit.scaleDown,
                      child: Text(tabs[index]))),
                    selected: selectedTab == index,
                    showCheckmark: false,
                    labelPadding: EdgeInsets.zero,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                      color: selectedTab == index ? Colors.white : theme.colorScheme.onSurface),
                    onSelected: (_) {
                      FocusScope.of(context).unfocus();
                      setState(() => selectedTab = index);
                      _load();
                    },
                  )),
                ],
              ]),
              const SizedBox(height: 8),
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
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      context.push('/esims/detail', extra: _esims[index]);
                    },
                  ),
                  if (index != _esims.length - 1) const SizedBox(height: 8),
                ],
            ],
          ),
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
      padding: const EdgeInsets.all(7),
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
            width: 27,
            height: 27,
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(fontSize: 19),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(fontSize: 10),
          ),
        ],
      ),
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
    final installed = status == 'installed' || esim.installStatus.toLowerCase() == 'installed';
    final statusLabel = esimDisplayStatus(active || expired ? status :
      installed ? 'installed' : esim.hasQr && const ['ready', 'ready_to_install', 'qr_ready', 'provisioned'].contains(status)
        ? 'ready_to_install' : status);
    final color = active ? AppColors.success : expired ? AppColors.warning : AppColors.primary;
    final name = esimDisplayPackageName(esim.packageName);
    final data = RegExp(r'\b\d+(?:\.\d+)?\s*(?:GB|MB|TB)\b', caseSensitive: false).firstMatch(name)?.group(0);
    final duration = RegExp(r'\b\d+\s*(?:days?|d)\b', caseSensitive: false).firstMatch(name)?.group(0);
    final firstMetric = [if (data != null) name.indexOf(data), if (duration != null) name.indexOf(duration)]
        .fold<int>(name.length, (a, b) => a < b ? a : b);
    final prefix = name.substring(0, firstMetric).replaceFirst(RegExp(r'[\s,·|:/–—-]+
    final usage = esim.hasUsageSnapshot;
    final remaining = usage ? esim.remainingMb! / 1024 : 0.0;
    final total = usage ? (esim.remainingMb! + esim.usedMb!) / 1024 : 0.0;
    final fraction = usage ? (remaining / total).clamp(0.0, 1.0).toDouble() : 0.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: theme.brightness == Brightness.light ? B2BShadows.card : null,
      ),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(children: [
            Positioned(left: 0, top: 0, bottom: 0, width: 52,
              child: ClipPath(clipper: const _SimWaveClipper(),
                child: Container(decoration: const BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
                    colors: [Color(0xFF60DBFF), Color(0xFF03A9F4), Color(0xFF006AA9)])),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Image.asset('assets/images/dashboard/buy_esim.png',
                      width: 32, height: 32,
                      errorBuilder: (_, _, _) => const Icon(Icons.memory_rounded,
                        color: Colors.white, size: 30)),
                    const Text('eSIM', style: TextStyle(color: Colors.white,
                      fontWeight: FontWeight.w800, fontSize: 11)),
                  ]),
                ),
              )),
            Padding(
              padding: const EdgeInsets.fromLTRB(55, 8, 8, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900))),
                  const SizedBox(width: 4),
                  Flexible(child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(color: color.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(20)),
                    child: Text(statusLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800)))),
                ]),
                const SizedBox(height: 3),
                Row(children: [
                  if (flagCode.isNotEmpty) ...[
                    PackageDestinationVisual(code: flagCode, destinationKey: flagCode == 'EU' ? 'europe' : '', size: 19),
                    const SizedBox(width: 5),
                  ],
                  Expanded(child: Text(plan.isEmpty ? name : plan,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 3),
                Text(esim.customerName.isEmpty ? 'Customer not assigned' : esim.customerName,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
                Row(children: [
                  Text('ICCID', style: theme.textTheme.labelSmall),
                  const SizedBox(width: 4),
                  Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                    child: Text(esim.iccid.isEmpty ? 'Pending provisioning' : esim.iccid,
                      style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)))),
                  if (esim.iccid.isNotEmpty)
                    IconButton(tooltip: 'Copy ICCID', padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.copy_rounded, color: AppColors.primary, size: 16),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: esim.iccid));
                        if (context.mounted) R2WToast.info(context, 'ICCID copied.');
                      }),
                ]),
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (usage) ...[
                      ClipRRect(borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(value: fraction, minHeight: 5,
                          color: AppColors.primary, backgroundColor: scheme.surfaceContainerHighest)),
                      const SizedBox(height: 3),
                      Text('${remaining.toStringAsFixed(2)} / ${total.toStringAsFixed(2)} GB left (stored)',
                        maxLines: 2, style: theme.textTheme.labelSmall),
                    ] else
                      Text('Usage in details', style: theme.textTheme.labelSmall),
                  ])),
                  const SizedBox(width: 4),
                  if (esim.hasQr)
                    IconButton(tooltip: 'Installation details', onPressed: onTap,
                      padding: EdgeInsets.zero, visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
                      icon: const Icon(Icons.qr_code_2_rounded, color: AppColors.primary, size: 21)),
                  TextButton(onPressed: onTap,
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 5),
                      backgroundColor: AppColors.primary.withValues(alpha: .08),
                      minimumSize: const Size(0, 34), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: const Text('Manage ›', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SimWaveClipper extends CustomClipper<Path> {
  const _SimWaveClipper();
  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..cubicTo(size.width * .7, size.height * .35, size.width, size.height * .65,
      size.width * .62, size.height)
    ..lineTo(0, size.height)
    ..close();
  @override
  bool shouldReclip(covariant _SimWaveClipper oldClipper) => false;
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
), '').trim();
    final title = prefix.isNotEmpty ? prefix : esimDisplayPackageName(esim.provider);
    final plan = [if (data != null) data, if (duration != null) duration].join(' · ');
    final destination = '${esim.packageName} ${esim.provider}'.toLowerCase();
    final flagCode = RegExp(r'\b(europe|eu)\b').hasMatch(destination) ? 'EU' :
        RegExp(r'\b(turkey|türkiye|turkiye)\b').hasMatch(destination) ? 'TR' :
        RegExp(r'\b(spain|españa)\b').hasMatch(destination) ? 'ES' :
        RegExp(r'\b(uk|united kingdom)\b').hasMatch(destination) ? 'GB' :
        RegExp(r'\b(usa|united states)\b').hasMatch(destination) ? 'US' : '';

    final usage = esim.hasUsageSnapshot;
    final remaining = usage ? esim.remainingMb! / 1024 : 0.0;
    final total = usage ? (esim.remainingMb! + esim.usedMb!) / 1024 : 0.0;
    final fraction = usage ? (remaining / total).clamp(0.0, 1.0).toDouble() : 0.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: theme.brightness == Brightness.light ? B2BShadows.card : null,
      ),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(children: [
            Positioned(left: 0, top: 0, bottom: 0, width: 60,
              child: ClipPath(clipper: const _SimWaveClipper(),
                child: Container(decoration: const BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
                    colors: [Color(0xFF60DBFF), Color(0xFF03A9F4), Color(0xFF006AA9)])),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Image.asset('assets/images/dashboard/buy_esim.png',
                      width: 37, height: 37,
                      errorBuilder: (_, _, _) => const Icon(Icons.memory_rounded,
                        color: Colors.white, size: 30)),
                    const Text('eSIM', style: TextStyle(color: Colors.white,
                      fontWeight: FontWeight.w800, fontSize: 11)),
                  ]),
                ),
              )),
            Padding(
              padding: const EdgeInsets.fromLTRB(65, 9, 9, 9),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 3, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Row(children: [
                  Expanded(child: Text(esim.customerName.isEmpty
                      ? 'Customer not assigned' : esim.customerName,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall)),
                  const SizedBox(width: 4),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(color: color.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(20)),
                    child: Text(statusLabel, style: TextStyle(color: color,
                      fontSize: 10, fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 5),
                Row(children: [
                  Text('ICCID', style: theme.textTheme.labelSmall),
                  const SizedBox(width: 5),
                  Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                    child: Text(esim.iccid.isEmpty ? 'Pending provisioning' : esim.iccid,
                      style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)))),
                  if (esim.iccid.isNotEmpty)
                    IconButton(tooltip: 'Copy ICCID', padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.copy_rounded, color: AppColors.primary, size: 16),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: esim.iccid));
                        if (context.mounted) R2WToast.info(context, 'ICCID copied.');
                      }),
                ]),
                if (usage) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(value: fraction, minHeight: 5,
                      color: AppColors.primary, backgroundColor: scheme.surfaceContainerHighest)),
                  const SizedBox(height: 3),
                  Text('${remaining.toStringAsFixed(2)} GB remaining · ${total.toStringAsFixed(2)} GB total (stored)',
                    style: theme.textTheme.labelSmall),
                ] else
                  Text('Usage available in details', style: theme.textTheme.labelSmall),
                Row(children: [
                  Expanded(child: Text(esim.hasQr ? 'QR ready' : 'QR not available',
                    style: theme.textTheme.labelSmall)),
                  if (esim.hasQr)
                    IconButton(tooltip: 'Installation details', onPressed: onTap,
                      icon: const Icon(Icons.qr_code_2_rounded, color: AppColors.primary, size: 21)),
                  TextButton(onPressed: onTap,
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 5),
                      minimumSize: const Size(0, 34), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: const Text('Manage ›', style: TextStyle(fontWeight: FontWeight.w800))),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SimWaveClipper extends CustomClipper<Path> {
  const _SimWaveClipper();
  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..cubicTo(size.width * .7, size.height * .35, size.width, size.height * .65,
      size.width * .62, size.height)
    ..lineTo(0, size.height)
    ..close();
  @override
  bool shouldReclip(covariant _SimWaveClipper oldClipper) => false;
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
