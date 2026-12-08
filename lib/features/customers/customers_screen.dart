import 'package:flutter/material.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import 'customers_repository.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _repository = CustomersRepository();
  final _searchController = TextEditingController();

  bool _loading = true;
  int _page = 1;
  int _request = 0;
  String? _error;
  CustomerDirectory? _directory;
  _CustomerFilter _filter = _CustomerFilter.all;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_refreshSearch);
    _load();
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_refreshSearch)
      ..dispose();
    super.dispose();
  }

  void _refreshSearch() => setState(() {});

  Future<void> _load({int page = 1}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final directory = await _repository.fetchCustomers(page: page);
      if (!mounted || request != _request) return;
      setState(() {
        _directory = directory;
        _page = page;
      });
    } on ApiException catch (error) {
      if (!mounted || request != _request) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() => _error = 'Customers could not be loaded.');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  List<CustomerDirectoryItem> get _visibleCustomers {
    final customers = _directory?.customers ?? const <CustomerDirectoryItem>[];
    final query = _searchController.text.trim().toLowerCase();
    return customers
        .where((customer) {
          final matchesFilter = switch (_filter) {
            _CustomerFilter.all => true,
            _CustomerFilter.active => _statusOf(customer) == 'active',
            _CustomerFilter.pending => _statusOf(customer) == 'pending',
            _CustomerFilter.inactive => _statusOf(customer) == 'inactive',
          };
          if (!matchesFilter) return false;
          if (query.isEmpty) return true;
          return customer.name.toLowerCase().contains(query) ||
              customer.email.toLowerCase().contains(query) ||
              customer.phoneNumber.toLowerCase().contains(query) ||
              customer.currentPlan.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = _directory?.customers ?? const <CustomerDirectoryItem>[];
    final activeClients = customers
        .where((item) => _statusOf(item) == 'active')
        .length;
    final activeEsims = customers.fold<int>(
      0,
      (sum, item) => sum + item.activeEsims,
    );
    final visible = _visibleCustomers;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final saved = await context.push<bool>('/customers/register', extra: true);
          if (mounted && saved == true) await _load();
        },
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Register Customer'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: WorkspaceLayout.pagePadding(context, bottom: 96),
            children: [
              _Header(onBack: _handleBack, onRefresh: _load),
              const SizedBox(height: B2BSpacing.lg),
              if (!_loading && _error == null) ...[
                _KpiGrid(
                  totalClients: _directory?.count ?? customers.length,
                  activeClients: activeClients,
                  activeEsims: activeEsims,
                ),
                const SizedBox(height: B2BSpacing.lg),
                _SearchField(controller: _searchController),
                const SizedBox(height: B2BSpacing.sm),
                _FilterBar(
                  selected: _filter,
                  onChanged: (value) => setState(() => _filter = value),
                ),
                const SizedBox(height: B2BSpacing.lg),
              ],
              if (_loading)
                const ContentLoadingState(label: 'Loading customers...')
              else if (_error != null)
                ContentErrorState(message: _error!, onRetry: _load)
              else if (visible.isEmpty)
                ContentEmptyState(
                  icon: Icons.groups_outlined,
                  title: customers.isEmpty
                      ? 'No customers yet'
                      : 'No matching customers',
                  message: customers.isEmpty
                      ? 'No customer records were returned for this account.'
                      : 'Try another search or status filter.',
                  actionLabel: customers.isEmpty ? 'Refresh' : 'Show all',
                  onAction: customers.isEmpty
                      ? _load
                      : () {
                          _searchController.clear();
                          setState(() => _filter = _CustomerFilter.all);
                        },
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${visible.length} customer${visible.length == 1 ? '' : 's'}',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go('/packages'),
                      icon: const Icon(
                        Icons.add_shopping_cart_rounded,
                        size: 18,
                      ),
                      label: const Text('New order'),
                    ),
                  ],
                ),
                const SizedBox(height: B2BSpacing.sm),
                WorkspaceCards(children: [
                  for (final customer in visible)
                    _CustomerCard(
                      customer: customer,
                      onView: () => _showCustomer(customer),
                      onOrder: () => context.go('/packages'),
                    ),
                ]),
              ],
              if (!_loading && _error == null && (_page > 1 || _directory?.hasNext == true))
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(onPressed: _page > 1 ? () => _load(page: _page - 1) : null, child: const Text('Previous')),
                    Text('Page $_page'),
                    TextButton(onPressed: _directory?.hasNext == true ? () => _load(page: _page + 1) : null, child: const Text('Next')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editCustomer([CustomerDirectoryItem? customer]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CustomerEditor(repository: _repository, customer: customer),
    );
    if (mounted && saved == true) await _load(page: customer == null ? 1 : _page);
  }

  Future<void> _showCustomer(CustomerDirectoryItem customer) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                customer.name,
                style: Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 16),
              _DetailRow(label: 'Email', value: _orDash(customer.email)),
              _DetailRow(label: 'Phone', value: _orDash(customer.phoneNumber)),
              _DetailRow(label: 'Status', value: _statusOf(customer)),
              _DetailRow(
                label: 'Current plan',
                value: _orDash(customer.currentPlan),
              ),
              _DetailRow(
                label: 'Total orders',
                value: '${customer.totalOrders}',
              ),
              _DetailRow(
                label: 'Total spend',
                value: _money(customer.totalSpent),
              ),
              _DetailRow(
                label: 'eSIM / SIM',
                value:
                    '${customer.activeEsims} active · ${customer.totalEsims} total',
              ),
              const SizedBox(height: 18),
              if (customer.id != null)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _editCustomer(customer);
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit customer'),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    context.go('/packages');
                  },
                  icon: const Icon(Icons.sim_card_outlined),
                  label: const Text('Create order'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack, required this.onRefresh});

  final VoidCallback onBack;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) => Row(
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
              'Customers',
              style: Theme.of(
                context,
              ).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w900),
            ),
            Text(
              'Client plans, eSIM activity and spend.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      IconButton(
        onPressed: onRefresh,
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh_rounded),
      ),
    ],
  );
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.totalClients,
    required this.activeClients,
    required this.activeEsims,
  });

  final int totalClients;
  final int activeClients;
  final int activeEsims;

  @override
  Widget build(BuildContext context) => B2BSurface(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      children: [
        Expanded(child: _KpiValue(label: 'Toplam', value: '$totalClients')),
        const SizedBox(height: 50, child: VerticalDivider(width: 1)),
        Expanded(child: _KpiValue(label: 'Aktif', value: '$activeClients')),
        const SizedBox(height: 50, child: VerticalDivider(width: 1)),
        Expanded(child: _KpiValue(label: 'Aktif eSIM', value: '$activeEsims')),
      ],
    ),
  );
}

class _KpiValue extends StatelessWidget {
  const _KpiValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
      ),
      const SizedBox(height: 3),
      Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    decoration: InputDecoration(
      hintText: 'Search name, email, phone or plan',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              onPressed: controller.clear,
              icon: const Icon(Icons.close_rounded),
            ),
    ),
  );
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onChanged});

  final _CustomerFilter selected;
  final ValueChanged<_CustomerFilter> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final filter in _CustomerFilter.values) ...[
          ChoiceChip(
            label: Text(filter.label),
            selected: selected == filter,
            onSelected: (_) => onChanged(filter),
          ),
          const SizedBox(width: 8),
        ],
      ],
    ),
  );
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.onView,
    required this.onOrder,
  });

  final CustomerDirectoryItem customer;
  final VoidCallback onView;
  final VoidCallback onOrder;

  @override
  Widget build(BuildContext context) {
    final status = _statusOf(customer);
    final statusColor = switch (status) {
      'active' => AppColors.success,
      'pending' => AppColors.orange,
      'inactive' => AppColors.textSecondary,
      _ => AppColors.textSecondary,
    };
    final statusSoft = switch (status) {
      'active' => AppColors.successSoft,
      'pending' => const Color(0xFFFFF2E8),
      _ => const Color(0xFFF1F5F9),
    };

    return B2BSurface(
      onTap: onView,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF8FE),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _initials(customer.name),
                  style: const TextStyle(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (customer.email.isNotEmpty)
                      _ContactLine(
                        icon: Icons.mail_outline_rounded,
                        text: customer.email,
                      ),
                    if (customer.phoneNumber.isNotEmpty)
                      _ContactLine(
                        icon: Icons.phone_outlined,
                        text: customer.phoneNumber,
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
                  color: statusSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Yeni sipariş',
                onPressed: onOrder,
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '${customer.activeEsims} aktif eSIM',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                _money(customer.totalSpent),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ],
          ),
        ],
      ),
    );
  }
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      children: [
        Icon(icon, size: 13, color: AppColors.textSecondary),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}

enum _CustomerFilter { all, active, pending, inactive }

extension on _CustomerFilter {
  String get label => switch (this) {
    _CustomerFilter.all => 'All',
    _CustomerFilter.active => 'Active',
    _CustomerFilter.pending => 'Pending',
    _CustomerFilter.inactive => 'Inactive',
  };
}

String _statusOf(CustomerDirectoryItem customer) {
  final status = customer.status.trim().toLowerCase();
  if (status.contains('pending')) return 'pending';
  if (status.contains('inactive') ||
      status.contains('suspend') ||
      status.contains('block') ||
      customer.isActive == false) {
    return 'inactive';
  }
  if (status.contains('active') || customer.isActive == true) return 'active';
  return status.isEmpty ? 'unknown' : status;
}

String _initials(String name) {
  final parts = name
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  return parts.take(2).map((part) => part[0].toUpperCase()).join();
}

String _money(double value) => 'USD ${value.toStringAsFixed(2)}';
String _orDash(String value) =>
    value.trim().isEmpty ? 'Not provided' : value.trim();


class _CustomerEditor extends StatefulWidget {
  const _CustomerEditor({required this.repository, this.customer});
  final CustomersRepository repository;
  final CustomerDirectoryItem? customer;

  @override
  State<_CustomerEditor> createState() => _CustomerEditorState();
}

class _CustomerEditorState extends State<_CustomerEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _email = TextEditingController(text: widget.customer?.email);
  late final _phone = TextEditingController(text: widget.customer?.phoneNumber);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.repository.saveCustomer(
        id: widget.customer?.id,
        name: _name.text,
        email: _email.text,
        phone: _phone.text,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Save could not be confirmed. Refresh the customer list before retrying.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.customer == null ? 'New customer' : 'Edit customer'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(controller: _name, enabled: !_saving, decoration: const InputDecoration(labelText: 'Full name'), validator: (v) => (v ?? '').trim().isEmpty ? 'Enter full name' : null),
              TextFormField(controller: _email, enabled: !_saving, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email'), validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email'),
              TextFormField(controller: _phone, enabled: !_saving, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (+ country code)'), validator: (v) => RegExp(r'^\+\d{9,15}$').hasMatch((v ?? '').trim()) ? null : 'Enter international phone number'),
              if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving...' : 'Save')),
      ],
    ),
  );
}
