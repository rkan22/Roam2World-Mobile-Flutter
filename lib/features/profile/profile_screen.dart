import 'package:flutter/material.dart';
import '../../design_system/components/b2b_workspace_layout.dart';

import '../../shared/widgets/r2w_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../core/currency/currency_controller.dart';

import '../../core/auth/biometric_auth_service.dart';
import '../../core/routing/app_role.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_controller.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';
import '../auth/auth_repository.dart';
import '../auth/auth_session.dart';
import '../dashboard/dashboard_data.dart';
import '../dashboard/dashboard_repository.dart';
import 'profile_repository.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _authRepository = AuthRepository();
  final _profileRepository = ProfileRepository();
  final _oldPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  AuthSession? _session;
  MobileUserProfile? _profile;
  DashboardData? _dashboard;
  String _version = '';
  bool _loading = true;
  bool _savingPassword = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  bool _updatingBiometrics = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadBiometrics();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = 'Version ${info.version} (${info.buildNumber})');
    } catch (_) {}
  }

  Future<void> _loadBiometrics() async {
    final results = await Future.wait<bool>([
      BiometricAuthService.instance.isAvailable(),
      BiometricAuthService.instance.isEnabled(),
    ]);
    if (!mounted) return;
    setState(() {
      _biometricAvailable = results[0];
      _biometricEnabled = results[0] && results[1];
    });
  }

  Future<void> _toggleBiometrics(bool enabled) async {
    if (_updatingBiometrics) return;
    setState(() => _updatingBiometrics = true);
    var success = true;
    if (enabled) {
      success = await BiometricAuthService.instance.enable();
    } else {
      await BiometricAuthService.instance.disable();
    }
    if (!mounted) return;
    setState(() {
      _biometricEnabled = enabled && success;
      _updatingBiometrics = false;
    });
    if (!success) {
      R2WToast.error(context, 'Face ID could not be enabled.');
    } else if (enabled) {
      R2WToast.success(context, 'Face ID quick login enabled.');
    } else {
      R2WToast.info(context, 'Face ID quick login disabled.');
    }
  }

  @override
  void dispose() {
    _oldPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final session = await _authRepository.readStoredProfile();
    MobileUserProfile? profile;
    DashboardData? dashboard;
    try {
      profile = await _profileRepository.fetchProfile();
    } catch (_) {}
    final role = parseAppRole(profile?.role ?? session?.role);
    if (role == AppRole.dealer) {
      try {
        dashboard = await DashboardRepository(role: role).fetchDashboard();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _session = session;
      _profile = profile;
      _dashboard = dashboard;
      _loading = false;
    });
  }

  String _profileValue(String key) =>
      (_profile?.profile[key] ?? '').toString().trim();

  String get _fullName {
    final value = _profile?.fullName.trim() ?? '';
    if (value.isNotEmpty) return value;
    final stored = _session?.displayName?.trim() ?? '';
    return stored.isNotEmpty ? stored : 'Business account';
  }

  String get _email {
    final value = _profile?.email.trim() ?? '';
    return value.isNotEmpty ? value : (_session?.email ?? '');
  }

  String get _phone {
    final number = _profile?.phoneNumber.trim() ?? '';
    final code = _profile?.countryCode.trim() ?? '';
    if (number.isEmpty) return 'Not provided';
    return '$code $number'.trim();
  }

  Future<void> _editProfile() async {
    final first = TextEditingController(text: _profile?.firstName ?? '');
    final last = TextEditingController(text: _profile?.lastName ?? '');
    final countryCode = TextEditingController(
      text: _profile?.countryCode ?? '',
    );
    final phone = TextEditingController(text: _profile?.phoneNumber ?? '');
    final country = TextEditingController(text: _profileValue('country'));
    final city = TextEditingController(text: _profileValue('city'));
    final postal = TextEditingController(text: _profileValue('postal_code'));
    final address = TextEditingController(text: _profileValue('address'));

    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Edit profile',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: first,
                      decoration: const InputDecoration(
                        labelText: 'First name',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: last,
                      decoration: const InputDecoration(labelText: 'Last name'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: countryCode,
                      decoration: const InputDecoration(labelText: 'Code'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: country,
                decoration: const InputDecoration(labelText: 'Country'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: city,
                      decoration: const InputDecoration(labelText: 'City'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: postal,
                      decoration: const InputDecoration(
                        labelText: 'Postal code',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: address,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext, true),
                  child: const Text('Save changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (save != true || !mounted) return;
    try {
      await _profileRepository.updateProfile(
        firstName: first.text,
        lastName: last.text,
        countryCode: countryCode.text,
        phoneNumber: phone.text,
        country: country.text,
        city: city.text,
        postalCode: postal.text,
        address: address.text,
      );
      await _load();
      if (mounted) {
        R2WToast.success(context, 'Profile updated.');
      }
    } catch (error) {
      if (mounted) {
        R2WToast.error(context, 'Profile could not be updated: $error');
      }
    }
  }

  Future<void> _changePassword() async {
    if (_oldPassword.text.isEmpty ||
        _newPassword.text.length < 8 ||
        _newPassword.text != _confirmPassword.text) {
      R2WToast.warning(
        context,
        'Check your current password and make sure the new passwords match (minimum 8 characters).',
      );
      return;
    }
    setState(() => _savingPassword = true);
    try {
      await _profileRepository.changePassword(
        oldPassword: _oldPassword.text,
        newPassword: _newPassword.text,
        confirmPassword: _confirmPassword.text,
      );
      _oldPassword.clear();
      _newPassword.clear();
      _confirmPassword.clear();
      if (mounted) {
        R2WToast.success(context, 'Password changed successfully.');
      }
    } catch (error) {
      if (mounted) {
        R2WToast.error(context, 'Password could not be changed: $error');
      }
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'Your secure business session will be removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await BiometricAuthService.instance.disable();
    await _authRepository.signOut();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final isDealer =
        parseAppRole(_profile?.role ?? _session?.role) == AppRole.dealer;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: dark ? const Color(0xFF0B1220) : null,
      bottomNavigationBar: const R2WBottomNav(selectedIndex: 4),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: WorkspaceLayout.pagePadding(context, top: 14, bottom: 30, maxWidth: 840),
            children: [
              Text('My Profile', style: Theme.of(context).textTheme.headlineLarge),
              const SizedBox(height: 4),
              Text('Account and application settings', style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 14),
              _profileHero(),
              const SizedBox(height: 12),
              if (_loading) const LinearProgressIndicator(),
              B2BSurface(padding: EdgeInsets.zero, radius: 16, showShadow: false, backgroundColor: dark ? const Color(0xFF091525) : null, borderColor: dark ? const Color(0xFF293749) : null, child: Column(children: [
                _profileTile(Icons.manage_accounts_outlined, 'Account Settings', _personalInformation(), action: _loading ? null : _editProfile, actionLabel: 'Edit profile'),
                const Divider(height: 1),
                _profileTile(Icons.verified_user_outlined, 'Account Status', _accountStatus(), value: _profile == null ? 'Unavailable' : _profile!.isActive ? 'Active' : 'Inactive'),
                const Divider(height: 1),
                _profileTile(Icons.lock_outline_rounded, 'Security', Column(children: [
                  _passwordForm(),
                  if (_biometricAvailable) ...[const SizedBox(height: 16), _securitySettings()],
                ])),
                const Divider(height: 1),
                _navigationTile(Icons.notifications_none_rounded, 'Notifications', () => context.push('/notifications')),
                const Divider(height: 1),
                ValueListenableBuilder<ThemeMode>(valueListenable: ThemeController.mode, builder: (context, mode, _) => _profileTile(Icons.palette_outlined, 'Appearance', _themeSettings(), value: ThemeController.label(mode))),
                const Divider(height: 1),
                ListenableBuilder(listenable: CurrencyController.instance, builder: (context, _) => _navigationTile(Icons.currency_exchange_rounded, 'Display Currency', _showCurrencyPicker, value: CurrencyController.instance.selectedCurrency)),
                const Divider(height: 1),
                _navigationTile(Icons.language_rounded, 'Language & Preferences', () => context.push('/settings')),
                const Divider(height: 1),
                _navigationTile(Icons.help_outline_rounded, 'Help & Support', () => context.push('/support')),
                if (isDealer && _dashboard != null) ...[
                  const Divider(height: 1),
                  _profileTile(Icons.bar_chart_rounded, 'Quick Stats', _quickStats()),
                ],
              ])),
              const SizedBox(height: 18),
              _logoutCard(),
              if (_version.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(_version, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileHero() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return B2BSurface(
      backgroundColor: dark ? const Color(0xFF102C49) : const Color(0xFFEAF6FF),
      borderColor: dark ? const Color(0xFF23547B) : const Color(0xFFB8DFF5),
      radius: 16, showShadow: false, padding: const EdgeInsets.all(12),
      child: InkWell(
        onTap: _loading ? null : _editProfile,
        child: Row(children: [
          _profileIcon(Icons.person_rounded, size: 52),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_loading ? 'Loading account…' : _fullName,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(_roleLabel(_profile?.role ?? _session?.role), style: Theme.of(context).textTheme.bodyMedium),
          ])),
          const Icon(Icons.chevron_right_rounded),
        ]),
      ),
    );
  }

  Future<void> _showCurrencyPicker() async {
    final controller = CurrencyController.instance;
    final selected = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (sheetContext) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Display Currency', style: Theme.of(sheetContext).textTheme.titleLarge),
          for (final code in CurrencyController.supportedCurrencies)
            ListTile(title: Text(code),
              trailing: controller.selectedCurrency == code ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(sheetContext, code)),
          const SizedBox(height: 12),
        ],
      )),
    );
    if (selected != null && mounted) await controller.selectCurrency(selected);
  }

  Widget _profileIcon(IconData icon, {double size = 32}) {
    final asset = switch (icon) {
      Icons.manage_accounts_outlined => 'profile',
      Icons.verified_user_outlined => 'settings',
      Icons.lock_outline_rounded => 'security',
      Icons.notifications_none_rounded => 'notifications',
      Icons.palette_outlined => 'appearance',
      Icons.currency_exchange_rounded => 'currency',
      Icons.language_rounded => 'language',
      Icons.help_outline_rounded => 'support',
      Icons.bar_chart_rounded => 'revenue',
      Icons.person_rounded => 'profile',
      _ => 'settings',
    };
    return Image.asset(
      'assets/images/profile/$asset.png',
      width: size, height: size, fit: BoxFit.contain,
      errorBuilder: (_, _, _) => Icon(icon, size: size, color: Theme.of(context).colorScheme.primary),
    );
  }

  Widget _navigationTile(IconData icon, String title, VoidCallback action, {String? value}) => ListTile(
    minTileHeight: 48, dense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 14), visualDensity: const VisualDensity(vertical: -2), leading: _profileIcon(icon, size: 28),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (value != null) Text(value, style: Theme.of(context).textTheme.bodySmall), const SizedBox(width: 4), const Icon(Icons.chevron_right_rounded)]), onTap: action,
  );

  Widget _profileTile(IconData icon, String title, Widget child, {VoidCallback? action, String? actionLabel, String? value}) =>
    ExpansionTile(
      maintainState: true,
      shape: const Border(), collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      dense: true,
      visualDensity: const VisualDensity(vertical: -2),
      minTileHeight: 48,
      childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      leading: _profileIcon(icon, size: 28),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: value == null ? null : Text(value, style: Theme.of(context).textTheme.bodySmall),
      children: [
        child,
        if (action != null) ...[
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: OutlinedButton(onPressed: action, child: Text(actionLabel ?? 'Edit'))),
        ],
      ],
    );

  Widget _personalInformation() => Column(
    children: [
      _info('Full Name', _fullName),
      _info('Email', _email.isEmpty ? 'Not provided' : _email),
      _info('Phone Number', _phone),
      _info(
        'Country',
        _profileValue('country').isEmpty
            ? 'Not provided'
            : _profileValue('country'),
      ),
      _info(
        'City',
        _profileValue('city').isEmpty ? 'Not provided' : _profileValue('city'),
      ),
      _info(
        'Postal Code',
        _profileValue('postal_code').isEmpty
            ? 'Not provided'
            : _profileValue('postal_code'),
      ),
      _info(
        'Address',
        _profileValue('address').isEmpty
            ? 'Not provided'
            : _profileValue('address'),
        last: true,
      ),
    ],
  );

  Widget _accountStatus() {
    final created = _profile?.createdAt;
    final login = _profile?.lastLogin;
    return Column(
      children: [
        _info(
          'Status',
          _profile == null ? 'Unavailable' : _profile!.isActive == false ? 'Inactive' : 'Active',
          valueColor: _profile == null ? Theme.of(context).colorScheme.onSurfaceVariant : _profile?.isActive == false
              ? AppColors.danger
              : AppColors.success,
        ),
        _info('Account Type', _roleLabel(_profile?.role ?? _session?.role)),
        if (created != null)
          _info(
            'Member Since',
            DateFormat('MMM d, yyyy').format(created.toLocal()),
          ),
        if (login != null)
          _info(
            'Last Login',
            DateFormat('MMM d, yyyy, HH:mm').format(login.toLocal()),
            last: true,
          ),
      ],
    );
  }

  Widget _quickStats() {
    final data = _dashboard!;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.55,
      children: [
        _stat(
          'Total eSIMs',
          '${data.totalEsimCount}',
          Icons.sim_card_outlined,
          const Color(0xFF334155),
          const Color(0xFFF1F5F9),
        ),
        _stat(
          'Active eSIMs',
          '${data.activeEsimCount}',
          Icons.check_circle_outline_rounded,
          AppColors.success,
          AppColors.successSoft,
        ),
        _stat(
          'Total Orders',
          '${data.totalOrders}',
          Icons.receipt_long_outlined,
          AppColors.violet,
          const Color(0xFFF3EEFF),
        ),
        _stat(
          'Sales (${data.period})',
          _money(data.monthlySales, data.currency),
          Icons.payments_outlined,
          AppColors.orange,
          const Color(0xFFFFF2E8),
        ),
      ],
    );
  }

  Widget _passwordForm() => Column(
    children: [
      TextField(
        controller: _oldPassword,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'Current Password'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _newPassword,
        obscureText: true,
        decoration: const InputDecoration(
          labelText: 'New Password',
          helperText: 'Minimum 8 characters',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _confirmPassword,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'Confirm New Password'),
      ),
      const SizedBox(height: 14),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: _savingPassword ? null : _changePassword,
          child: Text(_savingPassword ? 'Changing...' : 'Change Password'),
        ),
      ),
    ],
  );

  Widget _themeSettings() => ValueListenableBuilder<ThemeMode>(
    valueListenable: ThemeController.mode,
    builder: (context, selected, child) => Row(
      children: [
        for (final mode in [
          ThemeMode.light,
          ThemeMode.dark,
          ThemeMode.system,
        ]) ...[
          Expanded(child: _themeChoice(mode, selected)),
          if (mode != ThemeMode.system) const SizedBox(width: 8),
        ],
      ],
    ),
  );

  Widget _securitySettings() => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    value: _biometricEnabled,
    onChanged: _updatingBiometrics ? null : _toggleBiometrics,
    secondary: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(13),
      ),
      child: const Icon(Icons.face_rounded, color: AppColors.primary),
    ),
    title: const Text(
      'Face ID quick login',
      style: TextStyle(fontWeight: FontWeight.w900),
    ),
    subtitle: Text(
      _biometricEnabled
          ? 'Face ID will be required when reopening the app.'
          : 'Unlock your workspace without entering your password.',
    ),
  );

  Widget _themeChoice(ThemeMode mode, ThemeMode selected) {
    final active = mode == selected;
    final icon = mode == ThemeMode.light
        ? Icons.light_mode_outlined
        : mode == ThemeMode.dark
        ? Icons.dark_mode_outlined
        : Icons.settings_suggest_outlined;
    return InkWell(
      onTap: () => ThemeController.setMode(mode),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: active
              ? AppColors.primarySoft
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? AppColors.primary
                : Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: active ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(height: 6),
            Text(
              ThemeController.label(mode),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: active ? AppColors.primaryDark : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _logoutCard() => SizedBox(width: double.infinity, child: OutlinedButton.icon(
    onPressed: _logout,
    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger,
      side: const BorderSide(color: AppColors.danger), minimumSize: const Size(0, 50)),
    icon: const Icon(Icons.logout_rounded), label: const Text('Log out'),
  ));

  Widget _info(
    String label,
    String value, {
    bool last = false,
    Color? valueColor,
  }) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 118,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: FontWeight.w800, color: valueColor),
          ),
        ),
      ],
    ),
  );

  Widget _stat(
    String label,
    String value,
    IconData icon,
    Color color,
    Color soft,
  ) => B2BSurface(
    padding: const EdgeInsets.all(13),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: soft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _roleLabel(String? value) {
  final role = (value ?? '').trim().toLowerCase();
  if (role == 'dealer') return 'Dealer';
  if (role == 'reseller') return 'Reseller';
  if (role == 'admin') return 'Admin';
  if (role == 'client' || role == 'customer') return 'Customer';
  return role.isEmpty ? 'Account' : role;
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
