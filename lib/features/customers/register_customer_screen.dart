import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'customers_repository.dart';

class RegisterCustomerScreen extends StatefulWidget {
  const RegisterCustomerScreen({super.key, this.returnToCaller = false, this.repository});
  final bool returnToCaller;
  final CustomersRepository? repository;

  @override
  State<RegisterCustomerScreen> createState() => _RegisterCustomerScreenState();
}

class _RegisterCustomerScreenState extends State<RegisterCustomerScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  late final _repository = widget.repository ?? CustomersRepository();
  String _prefix = '+90';
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  static const _prefixes = <(String, String)>[
    ('+90', 'Türkiye'), ('+49', 'Germany'), ('+34', 'Spain'),
    ('+44', 'United Kingdom'), ('+33', 'France'), ('+39', 'Italy'),
    ('+31', 'Netherlands'), ('+32', 'Belgium'), ('+43', 'Austria'),
    ('+41', 'Switzerland'), ('+359', 'Bulgaria'), ('+30', 'Greece'),
    ('+381', 'Serbia'), ('+387', 'Bosnia and Herzegovina'),
    ('+389', 'North Macedonia'), ('+355', 'Albania'), ('+382', 'Montenegro'),
    ('+385', 'Croatia'), ('+1', 'USA / Canada'), ('', 'Other / full international number'),
  ];

  String get _fullPhone {
    final value = _phone.text.trim().replaceAll(RegExp(r'\s+'), '');
    return value.startsWith('+') ? value : '$_prefix$value';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _back() {
    if (_saving) return;
    if (context.canPop()) {
      context.pop(false);
    } else {
      context.go('/customers');
    }
  }

  Future<void> _submit() async {
    if (_saving || _uncertain || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() { _saving = true; _error = null; });
    try {
      await _repository.saveCustomer(name: _name.text, email: _email.text, phone: _fullPhone);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() { _saving = false; _error = error.message; _uncertain = true; });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _uncertain = true;
        _error = 'Registration could not be confirmed. Check the customer list before trying again.';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Customer registered successfully')));
    if (widget.returnToCaller && context.canPop()) {
      context.pop(true);
    } else if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/customers');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Register Customer'),
          leading: IconButton(onPressed: _saving ? null : _back, icon: const Icon(Icons.arrow_back_rounded)),
        ),
        body: SafeArea(
          child: ListView(
            padding: WorkspaceLayout.pagePadding(context, top: 16, bottom: 24, maxWidth: 620),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: scheme.outlineVariant)),
                child: Row(children: [
                  Container(
                    width: 52, height: 52,
                    decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(15)),
                    child: Icon(Icons.person_add_alt_1_rounded, color: scheme.primary, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Customer profile', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    const Text('Create an end-customer record for future orders.'),
                  ])),
                ]),
              ),
              const SizedBox(height: 16),
              Form(
                key: _form,
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: scheme.outlineVariant)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Contact information', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: _name, enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Full name', prefixIcon: Icon(Icons.person_outline)),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Enter full name' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _email, enabled: !_saving,
                      keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
                      validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: _prefix, isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Country calling code', prefixIcon: Icon(Icons.public)),
                      items: [for (final item in _prefixes) DropdownMenuItem(value: item.$1, child: Text('${item.$2} ${item.$1}', overflow: TextOverflow.ellipsis))],
                      onChanged: _saving ? null : (v) => setState(() => _prefix = v ?? ''),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _phone, enabled: !_saving,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
                      decoration: const InputDecoration(labelText: 'Phone number', prefixIcon: Icon(Icons.phone_outlined)),
                      validator: (_) => RegExp(r'^\+[1-9]\d{8,14}$').hasMatch(_fullPhone) ? null : 'Enter a valid international phone number',
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!, style: TextStyle(color: scheme.error)),
                    ],
                    if (_uncertain) ...[
                      const SizedBox(height: 8),
                      TextButton(onPressed: () => context.go('/customers'), child: const Text('Check customer list')),
                    ],
                  ]),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving || _uncertain ? null : _submit,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.person_add_alt_1),
                label: Text(_saving ? 'Registering...' : 'Register Customer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
