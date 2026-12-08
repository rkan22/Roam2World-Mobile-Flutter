import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/routing/app_role.dart';
import '../../core/routing/role_access.dart';
import '../../core/auth/auth_state.dart';
import '../../features/auth/auth_repository.dart';

class R2WBottomNav extends StatefulWidget {
  const R2WBottomNav({super.key, required this.selectedIndex});
  final int selectedIndex;
  @override
  State<R2WBottomNav> createState() => _R2WBottomNavState();
}

class _R2WBottomNavState extends State<R2WBottomNav> {
  final AuthRepository _authRepository = AuthRepository();
  AppRole _role = AppRole.unknown;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_loadRole);
    _loadRole();
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_loadRole);
    super.dispose();
  }

  Future<void> _loadRole() async {
    if (mounted) setState(() => _role = AppRole.unknown);
    try {
      final profile = await _authRepository.readStoredProfile();
      if (!mounted || !AuthState.instance.isAuthenticated) return;
      setState(() => _role = parseAppRole(profile?.role));
    } catch (_) {
      // Keep the least privileged menu until the role can be read.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _itemsFor(_role);
    final currentPath = GoRouterState.of(context).uri.path;
    final selected = _indexForPath(currentPath, items);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF030A15) : Colors.white;
    final outline = dark ? const Color(0xFF263343) : theme.colorScheme.outlineVariant;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero : const Duration(milliseconds: 300);

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: SizedBox(
        height: 78,
        child: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          final center = selected == null ? .5 : (selected + .5) / items.length;
          return TweenAnimationBuilder<double>(
            tween: Tween<double>(end: center),
            duration: duration,
            curve: Curves.easeInOutCubic,
            builder: (context, position, _) => Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _NotchedNavPainter(
                  center: position, active: selected != null,
                  surface: surface, outline: outline,
                )),
                if (selected != null)
                  Positioned(
                    left: position * width - 4,
                    top: 8,
                    child: Container(width: 8, height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF03A9F4), shape: BoxShape.circle,
                      )),
                  ),
                Positioned.fill(
                  top: 25,
                  bottom: 4,
                  child: Row(children: [
                    for (var index = 0; index < items.length; index++)
                      Expanded(child: Semantics(
                        button: true, selected: index == selected,
                        label: items[index].label,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            final item = items[index];
                            if (item.opensWorkspace) {
                              showR2WWorkspaceMenu(context, _role);
                              return;
                            }
                            if (index == selected || !canAccessMobileRoute(_role, item.route)) return;
                            if (_keepsBackHistory(item.route)) {
                              context.push(item.route);
                            } else {
                              context.go(item.route);
                            }
                          },
                          child: ExcludeSemantics(child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedScale(
                                scale: index == selected ? 1.08 : 1,
                                duration: duration,
                                child: Icon(index == selected ? items[index].selectedIcon : items[index].icon,
                                  size: 24,
                                  color: index == selected ? const Color(0xFF03A9F4) : theme.colorScheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: 4),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: FittedBox(fit: BoxFit.scaleDown, child: AnimatedDefaultTextStyle(
                                  duration: duration,
                                  style: TextStyle(fontSize: 11,
                                    fontWeight: index == selected ? FontWeight.w800 : FontWeight.w500,
                                    color: index == selected ? const Color(0xFF03A9F4) : theme.colorScheme.onSurfaceVariant),
                                  child: Text(items[index].label),
                                )),
                              ),
                            ],
                          )),
                        ),
                      )),
                  ]),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _NotchedNavPainter extends CustomPainter {
  const _NotchedNavPainter({required this.center, required this.active, required this.surface, required this.outline});
  final double center;
  final bool active;
  final Color surface, outline;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < 80 || h < 50) return;
    final x = (center * w).clamp(23.0, w - 23.0).toDouble();
    final p = Path()..moveTo(1, 31)..quadraticBezierTo(1, 13, 19, 13);
    if (active) {
      final half = (x - 19).clamp(4.0, 25.0).toDouble();
      final right = (w - 19 - x).clamp(4.0, 25.0).toDouble();
      p.lineTo(x - half, 13);
      p.cubicTo(x - half * .5, 13, x - 9, 27, x, 27);
      p.cubicTo(x + 9, 27, x + right * .5, 13, x + right, 13);
    }
    p.lineTo(w - 19, 13);
    p.quadraticBezierTo(w - 1, 13, w - 1, 31);
    p.lineTo(w - 1, h - 19);
    p.quadraticBezierTo(w - 1, h - 1, w - 19, h - 1);
    p.lineTo(19, h - 1);
    p.quadraticBezierTo(1, h - 1, 1, h - 19);
    p.close();
    canvas.drawPath(p, Paint()..color = surface);
    canvas.drawPath(p, Paint()..color = outline..style = PaintingStyle.stroke..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(covariant _NotchedNavPainter oldDelegate) =>
    center != oldDelegate.center || active != oldDelegate.active ||
    surface != oldDelegate.surface || outline != oldDelegate.outline;
}

bool _workspaceOpen = false;

Future<void> showR2WWorkspaceMenu(BuildContext context, AppRole role) async {
  if (_workspaceOpen) return;
  _workspaceOpen = true;
  try {
    final repository = AuthRepository();
    final session = await repository.readStoredProfile();
    if (!context.mounted || !AuthState.instance.isAuthenticated) return;
    role = parseAppRole(session?.role);
    final currentPath = GoRouterState.of(context).uri.path;
    final items = <_WorkspaceItem>[
      const _WorkspaceItem('Dashboard', '/dashboard', Icons.home_outlined, ''),
      ..._itemsFor(role).where((item) => !item.opensWorkspace && item.route != '/dashboard').map(
        (item) => _WorkspaceItem(item.label, item.route, item.icon, '')),
      ..._workspaceItemsFor(role),
    ];
    final seen = <String>{};
    final visible = items.where((item) => canAccessMobileRoute(role, item.route) && seen.add(item.route)).toList();
    final destination = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close workspace menu',
      barrierColor: Colors.black54,
      transitionDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, _, _) => Align(
        alignment: Alignment.centerLeft,
        child: _WorkspaceSidebar(role: role, name: session?.displayName ?? '', items: visible, currentPath: currentPath),
      ),
      transitionBuilder: (transitionContext, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(transitionContext)) return child;
        final slide = animation.drive(CurveTween(curve: Curves.easeInOutCubic));
        return SlideTransition(
          position: slide.drive(Tween<Offset>(begin: const Offset(-1, 0), end: Offset.zero)),
          child: FadeTransition(
            opacity: animation.drive(Tween<double>(begin: .72, end: 1)),
            child: child,
          ),
        );
      },
    );
    if (!context.mounted || !AuthState.instance.isAuthenticated || destination == null) return;
    final latest = await repository.readStoredProfile();
    if (!context.mounted || !AuthState.instance.isAuthenticated) return;
    final latestRole = parseAppRole(latest?.role);
    if (latest?.userId != session?.userId || latestRole != role) return;
    if (destination == 'logout') {
      await _confirmAndLogout(context);
    } else if (destination != currentPath && canAccessMobileRoute(latestRole, destination)) {
      context.push(destination);
    }
  } catch (_) {
    // No privileged menu or navigation when the session cannot be verified.
  } finally {
    _workspaceOpen = false;
  }
}

class _WorkspaceSidebar extends StatefulWidget {
  const _WorkspaceSidebar({required this.role, required this.name, required this.items, required this.currentPath});
  final AppRole role;
  final String name, currentPath;
  final List<_WorkspaceItem> items;

  @override
  State<_WorkspaceSidebar> createState() => _WorkspaceSidebarState();
}

class _WorkspaceSidebarState extends State<_WorkspaceSidebar> {
  String? _expandedGroup;

  String _section(String group) => switch (group) {
    'Overview' || 'Catalog' || 'My SIMs & eSIMs' || 'Sales' || 'Reports' || 'Physical SIM' => 'Workspace',
    'Account' || 'Communication' => 'Account',
    _ => 'Business Management',
  };

  Duration get _motion => MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220);

  @override
  void initState() {
    super.initState();
    for (final group in _groupWorkspaceItems(widget.items)) {
      if (group.$2.length > 1 && group.$2.any(_selected)) {
        _expandedGroup = group.$1;
        break;
      }
    }
  }

  bool _selected(_WorkspaceItem item) =>
      widget.currentPath == item.route ||
      widget.currentPath.startsWith('${item.route}/');

  String? _asset(String route) => switch (route) {
    '/orders' => 'orders',
    '/reports' => 'usage',
    '/wallet' || '/finance' => 'revenue',
    '/esims' || '/sim-inventory' => 'active_sims',
    _ => null,
  };

  String? _groupAsset(String name) => switch (name) {
    'Sales' || 'Reports' => 'usage',
    'Finance' => 'revenue',
    'My SIMs & eSIMs' => 'active_sims',
    'Physical SIM' => 'sim_esim',
    _ => null,
  };

  Widget _icon(String? asset, IconData fallback, {double size = 23}) {
    if (asset == null) return Icon(fallback, size: size);
    return Image.asset('assets/images/dashboard/$asset.png',
      width: size, height: size, fit: BoxFit.contain,
      errorBuilder: (_, _, _) => Icon(fallback, size: size));
  }

  Widget _row(_WorkspaceItem item, {bool nested = false}) {
    final active = _selected(item);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: AnimatedContainer(
      duration: _motion,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: active ? const Color(0xFF03A9F4).withValues(alpha: .10) : Colors.transparent,
        border: Border.all(color: active ? const Color(0xFF03A9F4).withValues(alpha: .28) : Colors.transparent),
      ),
      child: Stack(alignment: Alignment.centerLeft, children: [
        AnimatedContainer(duration: _motion, width: 3, height: active ? 24 : 0,
          decoration: BoxDecoration(color: const Color(0xFF03A9F4), borderRadius: BorderRadius.circular(3))),
        ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -3),
      minTileHeight: 36,
      minLeadingWidth: 26,
      horizontalTitleGap: 10,
      contentPadding: EdgeInsets.only(left: nested ? 12 : 12, right: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      selected: active,
      selectedColor: const Color(0xFF03A9F4),
      selectedTileColor: Colors.transparent,
      leading: _icon(_asset(item.route), item.icon),
      title: Text(item.label, style: TextStyle(fontSize: 13,
        fontWeight: active ? FontWeight.w800 : FontWeight.w600)),
      onTap: () => Navigator.of(context).pop(item.route),
    ), ]), ), );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final groups = _groupWorkspaceItems(widget.items);
    final sections = ['Workspace', 'Business Management', 'Account'];
    return SizedBox(
      width: MediaQuery.sizeOf(context).width * .86 > 340 ? 340 : MediaQuery.sizeOf(context).width * .86,
      height: double.infinity,
      child: Material(
        color: dark ? const Color(0xFF030A15) : theme.colorScheme.surface,
        elevation: 16,
        child: SafeArea(child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(14, 4, 6, 4), child: Row(children: [
            Expanded(child: SvgPicture.asset(
              dark ? 'assets/branding/logo-dark-outlined.svg' : 'assets/branding/logo-light-outlined.svg',
              height: 32, alignment: Alignment.centerLeft)),
            IconButton(tooltip: 'Close menu', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
          ])),
          Padding(padding: const EdgeInsets.fromLTRB(10, 2, 10, 10), child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF030A15) : theme.colorScheme.primary.withValues(alpha: .07),
              border: Border.all(color: dark ? const Color(0xFF253243) : theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Image.asset('assets/images/profile/profile.png', width: 38, height: 38,
                fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.account_circle_outlined, size: 34, color: theme.colorScheme.primary)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.name.trim().isEmpty ? widget.role.label : widget.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFF03A9F4).withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(5)),
                  child: Text(widget.role.label.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(
                    color: dark ? const Color(0xFF55C9FF) : const Color(0xFF0278B5), fontWeight: FontWeight.w800))),
              ])),
            ]))),
          const Divider(height: 1),
          Expanded(child: GestureDetector(
            onHorizontalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) < -250) Navigator.of(context).pop();
            },
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), children: [
              for (final section in sections)
                if (groups.any((group) => _section(group.$1) == section)) ...[
                  Padding(padding: const EdgeInsets.fromLTRB(12, 12, 8, 5),
                    child: Text(section.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant, fontSize: 10, letterSpacing: 1.15, fontWeight: FontWeight.w700))),
              for (final group in groups.where((group) => _section(group.$1) == section))
                if (group.$2.length == 1)
                  _row(group.$2.single)
                else ...[
                  Semantics(
                    expanded: _expandedGroup == group.$1,
                    button: true,
                    child: ListTile(
                      dense: true,
                      minTileHeight: 40,
                      visualDensity: const VisualDensity(vertical: -2),
                      minLeadingWidth: 26,
                      horizontalTitleGap: 10,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      leading: _icon(_groupAsset(group.$1), group.$2.first.icon),
                      title: Text(group.$1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                      trailing: AnimatedRotation(
                        turns: _expandedGroup == group.$1 ? .5 : 0,
                        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 240),
                        curve: Curves.easeInOutCubic,
                        child: const Icon(Icons.expand_more_rounded, size: 19)),
                      onTap: () => setState(() => _expandedGroup = _expandedGroup == group.$1 ? null : group.$1),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topCenter,
                      children: [...previous.map((child) => IgnorePointer(ignoring: true, child: ExcludeSemantics(child: child))), if (current != null) current],
                    ),
                    transitionBuilder: (child, animation) => SizeTransition(
                      sizeFactor: animation, axisAlignment: -1,
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: _expandedGroup == group.$1
                      ? Container(key: ValueKey('open-${group.$1}'), margin: const EdgeInsets.only(left: 22),
                          decoration: BoxDecoration(border: Border(left: BorderSide(color: theme.colorScheme.outlineVariant))),
                          child: Column(children: [for (final item in group.$2) _row(item, nested: true)]))
                      : SizedBox(key: ValueKey('closed-${group.$1}'), width: double.infinity),
                  ),
                ],
                ],
            ]),
          )),
          Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 10), child: SizedBox(width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error,
                side: BorderSide(color: theme.colorScheme.error.withValues(alpha: .45)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                minimumSize: const Size(0, 44)),
              onPressed: () => Navigator.of(context).pop('logout'),
              icon: const Icon(Icons.logout_rounded, size: 19),
              label: const Text('Log out', style: TextStyle(fontWeight: FontWeight.w700)),
            ))),
        ])),
      ),
    );
  }
}

Future<void> _confirmAndLogout(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text(
        'Your secure session will be removed from this device.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Log out'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await AuthRepository().signOut();
  if (context.mounted) context.go('/login');
}

bool _keepsBackHistory(String route) =>
    route == '/reports' || route == '/operations' || route == '/pricing/rules';

List<_NavItem> _itemsFor(AppRole role) {
  if (role == AppRole.client || role == AppRole.publicUser) {
    return const [
      _NavItem('/dashboard', 'Home', Icons.home_outlined, Icons.home_rounded),
      _NavItem(
        '/esims',
        'eSIMs',
        Icons.sim_card_outlined,
        Icons.sim_card_rounded,
      ),
      _NavItem(
        '/orders',
        'Orders',
        Icons.receipt_long_outlined,
        Icons.receipt_long_rounded,
      ),
      _NavItem(
        '/reports',
        'Reports',
        Icons.analytics_outlined,
        Icons.analytics_rounded,
      ),
      _NavItem(
        '/profile',
        'Menu',
        Icons.grid_view_outlined,
        Icons.grid_view_rounded,
        opensWorkspace: true,
      ),
    ];
  }
  if (role == AppRole.admin) {
    return const [
      _NavItem('/dashboard', 'Home', Icons.home_outlined, Icons.home_rounded),
      _NavItem(
        '/orders',
        'Orders',
        Icons.receipt_long_outlined,
        Icons.receipt_long_rounded,
      ),
      _NavItem(
        '/operations',
        'Ops',
        Icons.monitor_heart_outlined,
        Icons.monitor_heart_rounded,
      ),
      _NavItem(
        '/reports',
        'Reports',
        Icons.analytics_outlined,
        Icons.analytics_rounded,
      ),
      _NavItem(
        '/profile',
        'Menu',
        Icons.grid_view_outlined,
        Icons.grid_view_rounded,
        opensWorkspace: true,
      ),
    ];
  }
  if (role == AppRole.reseller || role == AppRole.dealer) {
    return const [
      _NavItem('/dashboard', 'Home', Icons.home_outlined, Icons.home_rounded),
      _NavItem('/packages', 'Catalog', Icons.inventory_2_outlined, Icons.inventory_2_rounded),
      _NavItem('/esims', 'My SIMs', Icons.sim_card_outlined, Icons.sim_card_rounded),
      _NavItem('/orders', 'Orders', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
      _NavItem('/reports', 'Reports', Icons.analytics_outlined, Icons.analytics_rounded),
    ];
  }
  return const [
    _NavItem('/dashboard', 'Home', Icons.home_outlined, Icons.home_rounded),
    _NavItem('/profile', 'Profile', Icons.person_outline_rounded, Icons.person_rounded),
  ];
}

List<_WorkspaceItem> _workspaceItemsFor(AppRole role) {
  if (role == AppRole.reseller) {
    return const [
      _WorkspaceItem(
        'Clients',
        '/customers',
        Icons.groups_outlined,
        'Client management',
      ),
      _WorkspaceItem('Register Customer', '/customers/register', Icons.person_add_alt_1_outlined, 'Create customer profile'),
      _WorkspaceItem(
        'Dealers',
        '/dealers',
        Icons.people_alt_outlined,
        'Dealer management',
      ),
      _WorkspaceItem(
        'My SIMs & eSIMs',
        '/esims',
        Icons.sim_card_outlined,
        'SIM & eSIM inventory',
      ),
      _WorkspaceItem('Activation Queue', '/activation-queue', Icons.pending_actions, 'Follow up pending and expiring lines'),
      _WorkspaceItem('My SIMs Inventory', '/sim-inventory', Icons.inventory_2_outlined,
        'Owned physical SIM stock'),
      _WorkspaceItem('SIM Management', '/sim-management', Icons.search,
        'Owned SIM lookup and physical line status'),
      _WorkspaceItem('Bulk Top-up', '/esims/tgt-bulk', Icons.playlist_add_check_circle_outlined,
        'Supported bulk package operations'),
      _WorkspaceItem('Physical SIM Stock', '/sim-cards', Icons.local_shipping_outlined,
        'Order physical SIM stock'),

      _WorkspaceItem(
        'SIM Converter',
        '/sim-converter',
        Icons.swap_horiz_rounded,
        'SIM conversion tools',
      ),
      _WorkspaceItem(
        'Finance Ledger',
        '/finance',
        Icons.account_balance_wallet_outlined,
        'Balance, requests and wallet movements',
      ),
      _WorkspaceItem(
        'Monthly Statements',
        '/monthly-statements',
        Icons.description_outlined,
        'Reviewed commercial drafts and PDF statements',
      ),
      _WorkspaceItem(
        'Wallet',
        '/wallet',
        Icons.wallet_outlined,
        'Your wallet balance and funding',
      ),
      _WorkspaceItem(
        'Dealer Pricing',
        '/dealers/pricing',
        Icons.percent_rounded,
        'Dealer pricing',
      ),
      _WorkspaceItem(
        'Operations',
        '/operations',
        Icons.dns_outlined,
        'Operations center',
      ),
      _WorkspaceItem(
        'Notifications',
        '/notifications',
        Icons.notifications_none_rounded,
        'Notification center',
      ),
      _WorkspaceItem(
        'Reports',
        '/reports',
        Icons.analytics_outlined,
        'Reports & analytics',
      ),
      _WorkspaceItem(
        'Profile',
        '/profile',
        Icons.person_outline_rounded,
        'Profile and workspace preferences',
      ),
    ];
  }
  if (role == AppRole.dealer) {
    return const [
      _WorkspaceItem(
        'My SIMs & eSIMs',
        '/esims',
        Icons.sim_card_outlined,
        'SIM & eSIM inventory',
      ),
      _WorkspaceItem('Activation Queue', '/activation-queue', Icons.pending_actions, 'Follow up pending and expiring lines'),
      _WorkspaceItem('My SIMs Inventory', '/sim-inventory', Icons.inventory_2_outlined,
        'Owned physical SIM stock'),
      _WorkspaceItem('SIM Management', '/sim-management', Icons.search,
        'Owned SIM lookup and physical line status'),
      _WorkspaceItem('Bulk Top-up', '/esims/tgt-bulk', Icons.playlist_add_check_circle_outlined,
        'Supported bulk package operations'),
      _WorkspaceItem('Physical SIM Stock', '/sim-cards', Icons.local_shipping_outlined,
        'Order physical SIM stock'),

      _WorkspaceItem(
        'SIM Converter',
        '/sim-converter',
        Icons.swap_horiz_rounded,
        'SIM conversion tools',
      ),
      _WorkspaceItem(
        'Orders',
        '/orders',
        Icons.receipt_long_outlined,
        'Dealer orders',
      ),
      _WorkspaceItem(
        'Reports',
        '/reports',
        Icons.analytics_outlined,
        'Reports & analytics',
      ),
      _WorkspaceItem(
        'Clients',
        '/customers',
        Icons.groups_outlined,
        'Dealer clients',
      ),
      _WorkspaceItem('Register Customer', '/customers/register', Icons.person_add_alt_1_outlined, 'Create customer profile'),
      _WorkspaceItem(
        'Customer Pricing',
        '/pricing/customer',
        Icons.percent_rounded,
        'Customer pricing rules',
      ),
      _WorkspaceItem(
        'Finance Ledger',
        '/finance',
        Icons.account_balance_wallet_outlined,
        'Balance, requests and wallet movements',
      ),
      _WorkspaceItem(
        'Monthly Statements',
        '/monthly-statements',
        Icons.description_outlined,
        'Reviewed commercial drafts and PDF statements',
      ),
      _WorkspaceItem(
        'Profile',
        '/profile',
        Icons.person_outline_rounded,
        'Dealer profile',
      ),
    ];
  }
  if (role == AppRole.admin) {
    return const [
      _WorkspaceItem(
        'Dashboard',
        '/dashboard',
        Icons.dashboard_outlined,
        'Admin dashboard',
      ),
      _WorkspaceItem(
        'Customers & Orders',
        '/customers',
        Icons.shopping_cart_outlined,
        'Customers and orders',
      ),
      _WorkspaceItem(
        'Transactions',
        '/finance',
        Icons.credit_card_outlined,
        'Payments and billing',
      ),
      _WorkspaceItem(
        'Balance Top-ups',
        '/wallet',
        Icons.add_card_rounded,
        'Balance top-up management',
      ),
      _WorkspaceItem(
        'Statements',
        '/finance',
        Icons.description_outlined,
        'Admin statements',
      ),
      _WorkspaceItem(
        'Credit Management',
        '/wallet',
        Icons.account_balance_wallet_outlined,
        'Credit management',
      ),
      _WorkspaceItem(
        'Resellers',
        '/admin/resellers',
        Icons.person_add_alt_1_outlined,
        'Reseller management',
      ),
      _WorkspaceItem(
        'Analytics',
        '/reports',
        Icons.trending_up_rounded,
        'Reports and analytics',
      ),
      _WorkspaceItem(
        'Unified Catalog',
        '/packages',
        Icons.layers_outlined,
        'Unified provider catalog',
      ),
      _WorkspaceItem(
        'Catalog Controls',
        '/admin/governance',
        Icons.map_outlined,
        'Catalog governance',
      ),
      _WorkspaceItem(
        'Smart Routing',
        '/admin/routing',
        Icons.alt_route_rounded,
        'Smart routing',
      ),
      _WorkspaceItem(
        'Provider Markups',
        '/admin/commercial',
        Icons.percent_rounded,
        'Provider markups',
      ),
      _WorkspaceItem(
        'Central Pricing Rules',
        '/pricing/rules',
        Icons.rule_folder_outlined,
        'Central pricing and markup rules',
      ),
      _WorkspaceItem(
        'Profitability',
        '/finance',
        Icons.attach_money_rounded,
        'Provider profitability',
      ),
      _WorkspaceItem(
        'Provider Ops',
        '/operations',
        Icons.dns_outlined,
        'Provider operations',
      ),
      _WorkspaceItem(
        'Manual Fulfilment',
        '/admin/manual-fulfillment',
        Icons.assignment_outlined,
        'Manual products and delivery queue',
      ),
      _WorkspaceItem(
        'Operations',
        '/operations',
        Icons.security_rounded,
        'Admin operations center',
      ),
      _WorkspaceItem(
        'API Logs',
        '/operations',
        Icons.description_outlined,
        'API and webhook logs',
      ),
      _WorkspaceItem(
        'Failed Orders',
        '/orders',
        Icons.warning_amber_rounded,
        'Failed orders queue',
      ),
      _WorkspaceItem(
        'Audit & Access',
        '/admin/governance',
        Icons.key_outlined,
        'Audit and permissions',
      ),
      _WorkspaceItem(
        'Notifications',
        '/notifications',
        Icons.notifications_none_rounded,
        'Admin notification center',
      ),
      _WorkspaceItem(
        'Alert Rules',
        '/notifications/rules',
        Icons.rule_rounded,
        'Notification rules',
      ),
      _WorkspaceItem(
        'WhatsApp',
        '/admin/whatsapp',
        Icons.chat_outlined,
        'WhatsApp management',
      ),
      _WorkspaceItem(
        'Settings',
        '/settings',
        Icons.settings_outlined,
        'Settings',
      ),
    ];
  }
  return const [
    _WorkspaceItem(
      'Profile',
      '/profile',
      Icons.person_outline_rounded,
      'Profile and account settings',
    ),
    _WorkspaceItem(
      'Settings',
      '/settings',
      Icons.settings_outlined,
      'Application settings',
    ),
    _WorkspaceItem(
      'Notifications',
      '/notifications',
      Icons.notifications_none_rounded,
      'Notifications',
    ),
    _WorkspaceItem(
      'Support',
      '/support',
      Icons.support_agent_outlined,
      'Support',
    ),
  ];
}

List<(String, List<_WorkspaceItem>)> _groupWorkspaceItems(
  List<_WorkspaceItem> items,
) {
  final groups = <String, List<_WorkspaceItem>>{};
  for (final item in items) {
    final group = switch (item.label) {
      'Dashboard' => 'Overview',
      'Catalog' ||
      'Catalog Controls' ||
      'Catalog Visibility' ||
      'Unified Catalog' ||
      'Catalog Gov' ||
      'Coverage' => 'Catalog',
      'Clients' || 'Register Customer' || 'Customer Pricing' => 'Customers',
      'Dealers' ||
      'Resellers' ||
      'Customers & Orders' ||
      'Dealer Performance' => 'Partners',
      'Finance Ledger' ||
      'Dealer Wallet' ||
      'Wallet' ||
      'Dealer Pricing' ||
      'Central Pricing Rules' ||
      'Transactions' ||
      'Balance Top-ups' ||
      'Statements' ||
      'Monthly Statements' ||
      'Credit Management' ||
      'Profitability' => 'Finance',
      'SIM Converter' || 'SIM Management' || 'Physical SIM Stock' || 'Bulk Top-up' => 'Physical SIM',
      'My SIMs' || 'eSIMs' || 'Activation Queue' || 'My SIMs & eSIMs' || 'My SIMs Inventory' => 'My SIMs & eSIMs',
      'Orders' || 'Reports' => 'Sales',
      'Operations' ||
      'Provider Ops' ||
      'Failed Orders' ||
      'API Logs' ||
      'Manual Fulfilment' ||
      'Audit Log' ||
      'Audit & Access' => 'Operations',
      'Notifications' || 'Alert Rules' || 'WhatsApp' => 'Communication',
      'Analytics' => 'Reports',
      _ => 'Account',
    };
    groups.putIfAbsent(group, () => []).add(item);
  }
  return groups.entries
      .map((entry) => (entry.key, entry.value))
      .toList(growable: false);
}

int? _indexForPath(String path, List<_NavItem> items) {
  for (var index = 0; index < items.length; index++) {
    final route = items[index].route;
    if (path == route || path.startsWith('$route/')) return index;
  }
  return null;
}

class _NavItem {
  const _NavItem(
    this.route,
    this.label,
    this.icon,
    this.selectedIcon, {
    this.opensWorkspace = false,
  });
  final String route;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool opensWorkspace;
}

class _WorkspaceItem {
  const _WorkspaceItem(this.label, this.route, this.icon, this.description);
  final String label;
  final String route;
  final IconData icon;
  final String description;
}
