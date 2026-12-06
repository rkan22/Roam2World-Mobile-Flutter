import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../packages/package_catalog.dart';
import 'esim_catalog.dart';

class WorldmoveDailyRenewalScreen extends StatefulWidget {
  const WorldmoveDailyRenewalScreen({super.key, required this.esim});
  final MobileEsim esim;
  @override
  State<WorldmoveDailyRenewalScreen> createState() => _WorldmoveDailyRenewalScreenState();
}

class _WorldmoveDailyRenewalScreenState extends State<WorldmoveDailyRenewalScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  List<MobilePackage> _plans = [];
  String? _scope, _reference, _payment, _sku, _error;
  bool _busy = true, _resolved = false;
  int? _order;
  String? _status;
  bool get _turkey => widget.esim.packageId.toUpperCase().startsWith('WM-TR-');
  bool get _lite => widget.esim.packageId.toUpperCase().startsWith('WM-EU-C-');
  String get _prefix => _lite ? 'WM-EU-C-' : _turkey ? 'WM-TR-10MAX-' : 'WM-EU-B-10GB-';
  bool _eligible(MobilePackage p) => p.provider.toLowerCase() == 'worldmove' &&
      p.packageType == 'simcard' && p.canPurchase && p.currency == 'USD' &&
      p.price.isFinite && p.price > 0 && p.id.startsWith(_prefix) &&
      (_lite ? RegExp(r'^WM-EU-C-T(?:3|5|10|20|30|50)-30D
  @override
  void initState() { super.initState(); _load(); }

  Future<List<MobilePackage>> _quote() async {
    final result = await _api.get<PackageCatalog>(
      '/api/v1/mobile/worldmove/packages/',
      parser: PackageCatalog.fromWorldmoveResponse);
    final byId = <String, MobilePackage>{};
    final duplicate = <String>{};
    for (final p in result.packages) {
      if (!_eligible(p)) continue;
      if (byId.containsKey(p.id)) duplicate.add(p.id);
      byId[p.id] = p;
    }
    final options = byId.values.where((p) => !duplicate.contains(p.id)).toList();
    options.sort((a,b) => _lite ? (a.dataGb ?? 0).compareTo(b.dataGb ?? 0) : a.worldmoveDailyDays!.compareTo(b.worldmoveDailyDays!));
    return options;
  }

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; _plans = []; _sku = null; });
    try {
      final line = widget.esim;
      if (line.providerKey.toLowerCase() != 'worldmove' || !line.physical ||
          line.clientId == null || line.clientId! <= 0 ||
          !RegExp(r'^[0-9]{20}$').hasMatch(line.iccid) ||
          !(_lite || _turkey || line.packageId.toUpperCase().startsWith('WM-EU-B-'))) {
        throw const FormatException('Verified registered physical line required');
      }
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) throw const FormatException('Account unavailable');
      _scope = 'worldmove-daily:$owner:${line.iccid}';
      _reference = await _storage.readPendingActivation(_scope!);
      if (_reference != null) return;
      _plans = await _quote();
      if (_plans.isEmpty) _error = 'No released renewal package with verified USD price.';
    } catch (_) { _error = 'Physical line or account pricing unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _readStatus() async {
    if (_lite || _busy || _reference == null || _scope == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await _api.get<Map<String, dynamic>>('/api/v1/mobile/worldmove/daily-status/',
        queryParameters: {'client_order_id': _reference},
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      if (result['success'] != true) throw const FormatException('Unknown status');
      _order = int.tryParse('${result['order_id']}');
      _status = result['order_status']?.toString();
      if (result['unlock_allowed'] == true && (_order ?? 0) > 0 &&
          const ['completed','cancelled'].contains(_status)) {
        await _storage.clearPendingActivation(_scope!);
        _resolved = true;
      }
    } catch (_) { _error = 'Status unavailable. Do not repeat this payment.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _pay() async {
    if (_busy || _reference != null || _scope == null || _sku == null || _payment == null) return;
    final selected = _plans.singleWhere((p) => p.id == _sku);
    setState(() { _busy = true; _error = null; });
    try {
      final current = (await _quote()).where((p) => p.id == selected.id).toList();
      if (current.length != 1 || _amount(current.single) != _amount(selected)) {
        throw const FormatException('Price changed');
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Confirm physical SIM top-up'),
        content: Text('${selected.name}\nUSD ${_amount(selected).toStringAsFixed(2)}\nExisting registered SIM only.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context,false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context,true), child: const Text('Confirm payment')),
        ]));
      if (ok != true || !mounted) return;
      final random = Random.secure();
      _reference = (_lite ? 'worldmove-lite-' : 'daily-') + List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      await _storage.savePendingActivation(_scope!, _reference!);
      final result = await _api.post<Map<String,dynamic>>('/api/v1/mobile/worldmove/topup/',
        data: {'wmproductId': selected.id, 'simNum': widget.esim.iccid,
          if (!_lite) 'day': selected.worldmoveDailyDays, 'client_id': widget.esim.clientId,
          'customer_payment_method': _payment, 'client_order_id': _reference,
          if (!_lite) 'quoted_charge_usd': _amount(selected).toStringAsFixed(2),
          if (_lite) 'price': _amount(selected).toStringAsFixed(2)},
        parser: (raw) => Map<String,dynamic>.from(raw as Map));
      _order = int.tryParse('${result['order_id']}');
      _status = result['order_status']?.toString();
      if ((_order ?? 0) <= 0) throw const FormatException('Order not confirmed');
      if (_lite) {
        if (result['success'] != true || result['order_reconciliation_required'] != false ||
            result['wmproductId'] != selected.id || result['simNum'] != widget.esim.iccid ||
            double.tryParse('${result['charge_amount']}') != _amount(selected)) {
          throw const FormatException('Unverified fixed top-up result');
        }
        _status = 'Submitted · verify order in Orders';
      }
      // A supplier acknowledgement is not financial completion. Only status readback releases the lock.
    } catch (_) {
      _error = _reference == null ? 'Price or release changed. Reload packages.' :
        'Top-up outcome requires review. Do not pay again.';
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_lite ? 'Pluscell Lite' : _turkey ? 'Turkey Premium Daily' : 'KPN Europe Daily')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Text(widget.esim.customerName), Text('SIM: ${widget.esim.iccid}'),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_reference != null) ...[
        Text('Reference: $_reference'),
        if (_order != null) Text('Order #$_order · ${_status ?? 'Pending review'}'),
        Text(_resolved ? 'Previous order reconciled. Close and reopen to start a new renewal.' : 'Check status before any new payment.'),
        if (!_lite) OutlinedButton(onPressed: _busy || _resolved ? null : _readStatus, child: const Text('Check order status')),
        OutlinedButton(onPressed: _busy ? null : () => context.go('/orders'), child: const Text('View orders')),
      ] else ...[
        DropdownButtonFormField<String>(initialValue: _sku, isExpanded: true,
          decoration: InputDecoration(labelText: _lite ? 'Package' : 'Duration'),
          items: _plans.map((p) => DropdownMenuItem<String>(value: p.id,
            child: Text('${_lite ? p.dataLabel : '${p.worldmoveDailyDays} days'} · USD ${_amount(p).toStringAsFixed(2)}'))).toList(),
          onChanged: _busy ? null : (v) => setState(() => _sku = v)),
        DropdownButtonFormField<String>(initialValue: _payment,
          decoration: const InputDecoration(labelText: 'Customer payment'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
          ], onChanged: _busy ? null : (v) => setState(() => _payment = v)),
        FilledButton(onPressed: _busy || _sku == null || _payment == null ? null : _pay,
          child: const Text('Review top-up')),
        OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Reload packages')),
      ],
    ]),
  );
}
).hasMatch(p.id)
        : p.worldmoveDailyDays != null);
  double _amount(MobilePackage p) => _lite ? p.price : p.dailyQuoteUsd!;
  @override
  void initState() { super.initState(); _load(); }

  Future<List<MobilePackage>> _quote() async {
    final result = await _api.get<PackageCatalog>(
      '/api/v1/mobile/worldmove/packages/',
      parser: PackageCatalog.fromWorldmoveResponse);
    final byId = <String, MobilePackage>{};
    final duplicate = <String>{};
    for (final p in result.packages) {
      if (p.provider.toLowerCase() != 'worldmove' || !p.id.startsWith(_prefix) ||
          p.worldmoveDailyDays == null || !p.canPurchase) continue;
      if (byId.containsKey(p.id)) duplicate.add(p.id);
      byId[p.id] = p;
    }
    final options = byId.values.where((p) => !duplicate.contains(p.id)).toList();
    options.sort((a,b) => a.worldmoveDailyDays!.compareTo(b.worldmoveDailyDays!));
    return options;
  }

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; _plans = []; _sku = null; });
    try {
      final line = widget.esim;
      if (line.providerKey.toLowerCase() != 'worldmove' || !line.physical ||
          line.clientId == null || line.clientId! <= 0 ||
          !RegExp(r'^[0-9]{20}$').hasMatch(line.iccid) ||
          !(_turkey || line.packageId.toUpperCase().startsWith('WM-EU-B-'))) {
        throw const FormatException('Verified registered physical line required');
      }
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) throw const FormatException('Account unavailable');
      _scope = 'worldmove-daily:$owner:${line.iccid}';
      _reference = await _storage.readPendingActivation(_scope!);
      if (_reference != null) return;
      _plans = await _quote();
      if (_plans.isEmpty) _error = 'No released renewal package with verified USD price.';
    } catch (_) { _error = 'Physical line or account pricing unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _readStatus() async {
    if (_busy || _reference == null || _scope == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await _api.get<Map<String, dynamic>>('/api/v1/mobile/worldmove/daily-status/',
        queryParameters: {'client_order_id': _reference},
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      if (result['success'] != true) throw const FormatException('Unknown status');
      _order = int.tryParse('${result['order_id']}');
      _status = result['order_status']?.toString();
      if (result['unlock_allowed'] == true && (_order ?? 0) > 0 &&
          const ['completed','cancelled'].contains(_status)) {
        await _storage.clearPendingActivation(_scope!);
        _resolved = true;
      }
    } catch (_) { _error = 'Status unavailable. Do not repeat this payment.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _pay() async {
    if (_busy || _reference != null || _scope == null || _sku == null || _payment == null) return;
    final selected = _plans.singleWhere((p) => p.id == _sku);
    setState(() { _busy = true; _error = null; });
    try {
      final current = (await _quote()).where((p) => p.id == selected.id).toList();
      if (current.length != 1 || current.single.dailyQuoteUsd != selected.dailyQuoteUsd) {
        throw const FormatException('Price changed');
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Confirm physical SIM top-up'),
        content: Text('${selected.name}\nUSD ${_amount(selected).toStringAsFixed(2)}\nExisting registered SIM only.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context,false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context,true), child: const Text('Confirm payment')),
        ]));
      if (ok != true || !mounted) return;
      final random = Random.secure();
      _reference = 'daily-' + List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      await _storage.savePendingActivation(_scope!, _reference!);
      final result = await _api.post<Map<String,dynamic>>('/api/v1/mobile/worldmove/topup/',
        data: {'wmproductId': selected.id, 'simNum': widget.esim.iccid,
          'day': selected.worldmoveDailyDays, 'client_id': widget.esim.clientId,
          'customer_payment_method': _payment, 'client_order_id': _reference,
          'quoted_charge_usd': _amount(selected).toStringAsFixed(2)},
        parser: (raw) => Map<String,dynamic>.from(raw as Map));
      _order = int.tryParse('${result['order_id']}');
      _status = result['order_status']?.toString();
      if ((_order ?? 0) <= 0) throw const FormatException('Order not confirmed');
      // A supplier acknowledgement is not financial completion. Only status readback releases the lock.
    } catch (_) {
      _error = _reference == null ? 'Price or release changed. Reload packages.' :
        'Top-up outcome requires review. Do not pay again.';
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_turkey ? 'Turkey Premium Daily' : 'KPN Europe Daily')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Text(widget.esim.customerName), Text('SIM: ${widget.esim.iccid}'),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_reference != null) ...[
        Text('Reference: $_reference'),
        if (_order != null) Text('Order #$_order · ${_status ?? 'Pending review'}'),
        Text(_resolved ? 'Previous order reconciled. Close and reopen to start a new renewal.' : 'Check status before any new payment.'),
        OutlinedButton(onPressed: _busy || _resolved ? null : _readStatus, child: const Text('Check order status')),
        OutlinedButton(onPressed: _busy ? null : () => context.go('/orders'), child: const Text('View orders')),
      ] else ...[
        DropdownButtonFormField<String>(initialValue: _sku, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Duration'),
          items: _plans.map((p) => DropdownMenuItem<String>(value: p.id,
            child: Text('${p.worldmoveDailyDays} days · USD ${p.dailyQuoteUsd!.toStringAsFixed(2)}'))).toList(),
          onChanged: _busy ? null : (v) => setState(() => _sku = v)),
        DropdownButtonFormField<String>(initialValue: _payment,
          decoration: const InputDecoration(labelText: 'Customer payment'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
          ], onChanged: _busy ? null : (v) => setState(() => _payment = v)),
        FilledButton(onPressed: _busy || _sku == null || _payment == null ? null : _pay,
          child: const Text('Review top-up')),
        OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Reload packages')),
      ],
    ]),
  );
}
