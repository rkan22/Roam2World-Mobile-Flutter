import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';

class BulkTopupScreen extends StatefulWidget {
  const BulkTopupScreen({super.key});
  @override
  State<BulkTopupScreen> createState() => _BulkTopupScreenState();
}

class _BulkTopupScreenState extends State<BulkTopupScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  final _input = TextEditingController();
  String _operator = 'kpn_daily';
  String? _sku, _batch, _scope, _pending, _error;
  String _payment = 'cash';
  bool _busy = true;
  Map<String, dynamic>? _preview, _result;
  List<Map<String, String>>? _items;

  bool get _daily => _operator.endsWith('_daily');
  bool get _tsim => _operator == 'pluscell';
  String get _endpoint => _tsim ? '/api/v1/tsim/bulk-topup/'
      : '/api/v1/mobile/worldmove/bulk-topup/';
  Map<String, String> get _plans => switch (_operator) {
    'kpn_daily' => {for (final d in [7,10,15,20,30]) 'WM-EU-B-10GB-${d}D': '10 GB/day · $d days'},
    'turkey_daily' => {for (final d in [5,10,15,20,30]) 'WM-TR-10MAX-${d}D': 'Unlimited 10 Mbps · $d days'},
    'kpn' => {for (final g in [3,5,10,20,30,50]) 'WM-EU-B-T$g-30D': '$g GB · 30 days'},
    'turkey' => {for (final g in [3,5,10,20,30,50]) 'WM-TR-T$g-30D': '$g GB · 30 days'},
    'lite' => {for (final g in [3,5,10,20,30,50]) 'WM-EU-C-T$g-30D': '$g GB · 30 days'},
    _ => {},
  };

  @override
  void initState() { super.initState(); _restore(); }
  @override
  void dispose() { _input.dispose(); super.dispose(); }
  Future<void> _restore() async {
    try {
      final profile = await _storage.readProfile();
      final id = int.tryParse('${profile?['id']}');
      if (id == null || id <= 0 || !const ['reseller','dealer'].contains(profile?['role'])) {
        throw StateError('Partner identity unavailable');
      }
      final scope = 'bulk_topup_$id';
      final pending = await _storage.readPendingActivation(scope);
      if (mounted) setState(() { _scope = scope; _pending = pending; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Account or pending batch could not be verified.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _invalidate() { _preview = null; _result = null; _items = null; _batch = null; _error = null; }
  Map<String, dynamic> _map(dynamic v) => Map<String, dynamic>.from(v as Map);

  Future<void> _validate() async {
    if (_busy || _pending != null || _scope == null) return;
    final rows = _input.text.trim().split(RegExp(r'\r?\n')).where((v) => v.trim().isNotEmpty).toList();
    final items = <Map<String,String>>[];
    final seen = <String>{};
    try {
      if (rows.isEmpty || rows.length > 100) throw const FormatException();
      for (final row in rows) {
        final fields = row.split(',').map((v) => v.trim()).toList();
        final sim = fields.first;
        if (!seen.add(sim) || !RegExp(r'^[0-9]{20}$').hasMatch(sim)) throw const FormatException();
        if (_tsim) {
          if (fields.length != 2 || !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(fields[1])) {
            throw const FormatException();
          }
          items.add({'device_ids': sim, 'channel_dataplan_id': fields[1]});
        } else {
          if (fields.length != 1 || !_plans.containsKey(_sku)) throw const FormatException();
          items.add({'simNum': sim, 'wmproductId': _sku!});
        }
      }
    } catch (_) {
      setState(() => _error = 'Enter 1–100 unique 20-digit SIM numbers and valid packages.');
      return;
    }
    final batch = 'panel-${_tsim ? 'tsim' : 'worldmove'}-${DateTime.now().millisecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
    setState(() { _invalidate(); _busy = true; });
    try {
      final preview = await _api.post<Map<String,dynamic>>(_endpoint, data: {
        'validate_only': true, 'batch_id': batch, 'items': items,
        if (_daily) 'customer_payment_method': _payment,
      }, parser: _map);
      if (mounted) setState(() { _batch = batch; _items = items; _preview = preview; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Dry run failed. No paid request submitted.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _canPay {
    final p = _preview, items = _items;
    if (!_daily || _busy || _pending != null || _scope == null ||
        p == null || items == null || _batch == null ||
        p['success'] != true || p['batch_id'] != _batch) return false;
    final summary = p['summary'], rows = p['results'], token = p['daily_quote_token'];
    final total = double.tryParse('${p['quoted_total_usd']}');
    return summary is Map && summary['validate_only'] == true &&
        summary['valid'] == items.length && summary['failed'] == 0 &&
        rows is List && rows.length == items.length &&
        rows.asMap().entries.every((e) => e.value is Map &&
          e.value['success'] == true && e.value['status'] == 'valid' &&
          e.value['simNum'] == items[e.key]['simNum'] &&
          e.value['wmproductId'] == items[e.key]['wmproductId']) &&
        token is String && token.isNotEmpty && total != null && total.isFinite && total > 0;
  }

  Future<void> _submit() async {
    if (!_canPay) return;
    final p = _preview!, batch = _batch!, items = _items!, scope = _scope!;
    final approved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Confirm paid batch'),
      content: Text('Charge USD ${p['quoted_total_usd']} for ${items.length} SIMs?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm and pay')),
      ],
    ));
    if (!mounted || approved != true || !_canPay || _batch != batch) return;
    setState(() { _busy = true; _error = null; });
    try {
      final previous = await _storage.readPendingActivation(scope);
      if (previous != null) {
        if (mounted) setState(() => _pending = previous);
        return;
      }
      await _storage.savePendingActivation(scope, batch);
      if (!mounted) return;
      setState(() => _pending = batch);
      final result = await _api.post<Map<String,dynamic>>(_endpoint, data: {
        'validate_only': false, 'batch_id': batch, 'items': items,
        'customer_payment_method': _payment, 'daily_quote_token': p['daily_quote_token'],
      }, parser: _map);
      if (mounted) setState(() => _result = result);
      // Keep reference until authoritative reconciliation is available.
    } catch (_) {
      if (mounted) setState(() => _error = 'Outcome unconfirmed. Check Orders; do not resubmit.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && _pending == null && _scope != null;
    final rows = (_result ?? _preview)?['results'];
    return Scaffold(appBar: AppBar(title: const Text('Bulk Top-up')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_pending != null) Text('Batch locked: $_pending. Contact support for reconciliation before further purchases.'),
        DropdownButton<String>(isExpanded: true, value: _operator, items: const [
          DropdownMenuItem(value: 'kpn_daily', child: Text('KPN daily')),
          DropdownMenuItem(value: 'turkey_daily', child: Text('Turkcell daily')),
          DropdownMenuItem(value: 'kpn', child: Text('KPN fixed data')),
          DropdownMenuItem(value: 'turkey', child: Text('Turkcell fixed data')),
          DropdownMenuItem(value: 'lite', child: Text('Pluscell Lite')),
          DropdownMenuItem(value: 'pluscell', child: Text('Pluscell')),
        ], onChanged: enabled ? (v) => setState(() { _operator = v!; _sku = null; _invalidate(); }) : null),
        if (!_tsim) DropdownButton<String>(isExpanded: true, value: _sku,
          hint: const Text('Select package'),
          items: _plans.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
          onChanged: enabled ? (v) => setState(() { _sku = v; _invalidate(); }) : null),
        if (_daily) DropdownButton<String>(isExpanded: true, value: _payment, items: const [
          DropdownMenuItem(value: 'cash', child: Text('Cash')),
          DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
          DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
        ], onChanged: enabled ? (v) => setState(() { _payment = v!; _invalidate(); }) : null),
        TextField(controller: _input, enabled: enabled, maxLines: 8,
          decoration: InputDecoration(labelText: _tsim ? 'SIM number, package ID per line' : 'SIM numbers, one per line'),
          onChanged: (_) => setState(_invalidate)),
        OutlinedButton(onPressed: enabled ? _validate : null, child: const Text('Dry run')),
        if (!_daily) const Text('Preview only. Paid submission needs a verified total price contract.'),
        if (_preview?['quoted_total_usd'] != null) Text('Quoted total: USD ${_preview!['quoted_total_usd']}'),
        if (_daily) FilledButton(onPressed: _canPay ? _submit : null, child: const Text('Confirm and pay')),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (rows is List) for (final row in rows.whereType<Map>())
          ListTile(title: Text('${row['simNum'] ?? row['device_ids'] ?? 'SIM'}'),
            subtitle: Text('${row['status'] ?? 'Unknown'}'),
            trailing: row['success'] == true ? const Icon(Icons.check) : const Icon(Icons.info_outline)),
      ])));
  }
}
