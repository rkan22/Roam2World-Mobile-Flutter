import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../packages/airhub_catalog.dart';
import '../packages/package_catalog.dart';
import 'esim_catalog.dart';

class AirhubRenewalScreen extends StatefulWidget {
  const AirhubRenewalScreen({super.key, required this.esim});
  final MobileEsim esim;
  @override
  State<AirhubRenewalScreen> createState() => _AirhubRenewalScreenState();
}

class _AirhubRenewalScreenState extends State<AirhubRenewalScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  MobilePackage? _plan;
  String? _scope, _reference, _error, _payment;
  int? _order;
  bool _busy = true, _attempted = false;
  @override
  void initState() { super.initState(); _load(); }

  Future<MobilePackage> _quote() => _api.get<MobilePackage>(
    '/api/v1/mobile/b2b/airhub/vodafone-europe/packages/',
    parser: (body) {
      final matches = parseAirhubCatalog(body).packages.where((p) =>
        p.id == widget.esim.packageId && p.canPurchase && p.currency == 'USD' &&
        RegExp(r'^30\s*(?:days?|d)?).toList();
      if (matches.length != 1) throw const FormatException('Current plan not released');
      return matches.single;
    });

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; _plan = null; });
    try {
      final line = widget.esim;
      if (line.providerKey.toLowerCase() != 'airhub' || line.id <= 0 ||
          !RegExp(r'^[0-9]+$').hasMatch(line.providerOrderId) ||
          !RegExp(r'^[0-9]+$').hasMatch(line.packageId)) {
        throw const FormatException('Verified provider order and plan required');
      }
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) throw const FormatException('Account unavailable');
      _scope = 'airhub-renew:$owner:${line.id}';
      _reference = await _storage.readPendingActivation(_scope!);
      if (_reference != null) { _attempted = true; return; }
      _plan = await _quote();
    } catch (_) { _error = 'Current plan or renewal price unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _submit() async {
    if (_busy || _attempted || _scope == null || _plan == null || _payment == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final quote = await _quote();
      if ((quote.price - _plan!.price).abs() >= .005) throw const FormatException('Price changed');
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Confirm Vodafone renewal'),
        content: Text('${quote.name}\nUSD ${quote.price.toStringAsFixed(2)}\nRenew the same plan on the existing eSIM.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm payment')),
        ]));
      if (ok != true || !mounted) return;
      final random = Random.secure();
      _reference = 'renew-' + List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      _attempted = true;
      await _storage.savePendingActivation(_scope!, _reference!);
      final result = await _api.post<Map<String, dynamic>>('/api/v1/mobile/airhub/vodafone/renew/',
        data: {'provider_order_id': widget.esim.providerOrderId,
          'plan_code': quote.id, 'price': quote.price.toStringAsFixed(2),
          'client_order_id': _reference, 'customer_payment_method': _payment},
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      final order = result['order_id'];
      final price = double.tryParse('${result['price']}');
      final provider = result['provider_response'];
      if (result['success'] != true || result['wallet_charged'] != true ||
          order is! int || order <= 0 || result['client_order_id'] != _reference ||
          result['provider_order_id'].toString() != widget.esim.providerOrderId ||
          result['plan_code'].toString() != quote.id || price == null ||
          !price.isFinite || (price - quote.price).abs() >= .005 ||
          provider is! Map || provider['isSuccess'] != true) throw const FormatException('Unverified renewal');
      _order = order;
      await _storage.clearPendingActivation(_scope!);
    } catch (_) {
      _error = _attempted ? 'Renewal outcome requires review. Do not submit again.' : 'Price or renewal availability changed.';
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Vodafone Renewal')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Text(widget.esim.packageName), Text('ICCID: ${widget.esim.iccid}'),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_attempted) ...[
        Text('Reference: ${_reference ?? 'Unavailable'}'),
        if (_order != null) Text('Renewal confirmed · Order #$_order'),
        OutlinedButton(onPressed: _busy ? null : () => context.go('/orders'), child: const Text('View orders')),
      ] else ...[
        if (_plan != null) Text('${_plan!.name} · USD ${_plan!.price.toStringAsFixed(2)}'),
        DropdownButtonFormField<String>(initialValue: _payment,
          decoration: const InputDecoration(labelText: 'Customer payment'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
          ], onChanged: _busy ? null : (v) => setState(() => _payment = v)),
        FilledButton(onPressed: _busy || _plan == null || _payment == null ? null : _submit,
          child: const Text('Review renewal')),
        OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Refresh quote')),
      ],
    ]),
  );
}
, caseSensitive: false).hasMatch(p.validityLabel.trim())).toList();
      if (matches.length != 1) throw const FormatException('Current plan not released');
      return matches.single;
    });

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; _plan = null; });
    try {
      final line = widget.esim;
      if (line.providerKey.toLowerCase() != 'airhub' || line.id <= 0 ||
          !RegExp(r'^[0-9]+$').hasMatch(line.providerOrderId) ||
          !RegExp(r'^[0-9]+$').hasMatch(line.packageId)) {
        throw const FormatException('Verified provider order and plan required');
      }
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) throw const FormatException('Account unavailable');
      _scope = 'airhub-renew:$owner:${line.id}';
      _reference = await _storage.readPendingActivation(_scope!);
      if (_reference != null) { _attempted = true; return; }
      _plan = await _quote();
    } catch (_) { _error = 'Current plan or renewal price unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _submit() async {
    if (_busy || _attempted || _scope == null || _plan == null || _payment == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final quote = await _quote();
      if ((quote.price - _plan!.price).abs() >= .005) throw const FormatException('Price changed');
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Confirm Vodafone renewal'),
        content: Text('${quote.name}\nUSD ${quote.price.toStringAsFixed(2)}\nRenew the same plan on the existing eSIM.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm payment')),
        ]));
      if (ok != true || !mounted) return;
      final random = Random.secure();
      _reference = 'renew-' + List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      _attempted = true;
      await _storage.savePendingActivation(_scope!, _reference!);
      final result = await _api.post<Map<String, dynamic>>('/api/v1/mobile/airhub/vodafone/renew/',
        data: {'provider_order_id': widget.esim.providerOrderId,
          'plan_code': quote.id, 'price': quote.price.toStringAsFixed(2),
          'client_order_id': _reference, 'customer_payment_method': _payment},
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      final order = result['order_id'];
      final price = double.tryParse('${result['price']}');
      final provider = result['provider_response'];
      if (result['success'] != true || result['wallet_charged'] != true ||
          order is! int || order <= 0 || result['client_order_id'] != _reference ||
          result['provider_order_id'].toString() != widget.esim.providerOrderId ||
          result['plan_code'].toString() != quote.id || price == null ||
          !price.isFinite || (price - quote.price).abs() >= .005 ||
          provider is! Map || provider['isSuccess'] != true) throw const FormatException('Unverified renewal');
      _order = order;
      await _storage.clearPendingActivation(_scope!);
    } catch (_) {
      _error = _attempted ? 'Renewal outcome requires review. Do not submit again.' : 'Price or renewal availability changed.';
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Vodafone Renewal')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Text(widget.esim.packageName), Text('ICCID: ${widget.esim.iccid}'),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_attempted) ...[
        Text('Reference: ${_reference ?? 'Unavailable'}'),
        if (_order != null) Text('Renewal confirmed · Order #$_order'),
        OutlinedButton(onPressed: _busy ? null : () => context.go('/orders'), child: const Text('View orders')),
      ] else ...[
        if (_plan != null) Text('${_plan!.name} · USD ${_plan!.price.toStringAsFixed(2)}'),
        DropdownButtonFormField<String>(initialValue: _payment,
          decoration: const InputDecoration(labelText: 'Customer payment'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
          ], onChanged: _busy ? null : (v) => setState(() => _payment = v)),
        FilledButton(onPressed: _busy || _plan == null || _payment == null ? null : _submit,
          child: const Text('Review renewal')),
        OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Refresh quote')),
      ],
    ]),
  );
}
