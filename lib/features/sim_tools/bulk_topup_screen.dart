import 'dart:convert';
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
  String? _pendingToken;
  int? _pendingCount;
  bool _busy = true;
  Map<String, dynamic>? _preview, _result;
  List<Map<String, String>>? _items;

  bool get _daily => _operator.endsWith('_daily');
  bool get _tsim => const ['pluscell', 'tt', 'caucasus'].contains(_operator);
  final Map<String, String> _liveTsimPlans = {};
  static const _pluscellIds = {
    '388fa094057f45d78d938e4a3fa4675c', 'aac176aee32e49fc946e62d11285bf73',
    '4683e0dff9354c3d8ecd342458e09384', 'd1d95a0c62d04120854d08212962cfe5',
    'a33b46b283294c1d94b25b67328652f2', '7355e704a33c43989a9484f8fe133bd0',
    '0e2fd26eed3d479dab6fd06ab89ac819', 'b7e3f7e7bc9945b384df3fb99a6d3a66',
  };
  static const _ttIds = {
    'a62ddde30d4048579db9c247e1374125', '8888ec51d0b541d792487f85670fb601',
    'c48dd57a94df432aaf95ea1aec8e7bd7', '9b752b7278ae4e65a04011f1deb0714d',
    '75c79862611e4281b37863fcb9de7bb3',
  };
  static const _caucasusIds = {
    '594d53549960404f9d4b7731fed8785f', '0eccb6ea7fbc43b3a2e120372c52cfa3',
    'f80cc03e90f24fe09b9cbf60937c03c3', 'eaa25a42bc464b71835dd2a4649353f2',
    '7aba2dee9d7d4fb087f6b7d3aaf7d531', '84d2e94c9a5f475e988b90bb78641bf0',
  };
  Set<String> get _approvedTsim => switch (_operator) {
    'pluscell' => _pluscellIds, 'tt' => _ttIds, 'caucasus' => _caucasusIds, _ => {},
  };
  String get _endpoint => _tsim ? '/api/v1/tsim/bulk-topup/'
      : '/api/v1/mobile/worldmove/bulk-topup/';
  Map<String, String> get _plans => switch (_operator) {
    'kpn_daily' => {for (final d in [7,10,15,20,30]) 'WM-EU-B-10GB-${d}D': '10 GB/day · $d days'},
    'turkey_daily' => {for (final d in [5,10,15,20,30]) 'WM-TR-10MAX-${d}D': 'Unlimited 10 Mbps · $d days'},
    'kpn' => {for (final g in [3,5,10,20,30,50]) 'WM-EU-B-T$g-30D': '$g GB · 30 days'},
    'turkey' => {for (final g in [3,5,10,20,30,50]) 'WM-TR-T$g-30D': '$g GB · 30 days'},
    'lite' => {for (final g in [3,5,10,20,30,50]) 'WM-EU-C-T$g-30D': '$g GB · 30 days'},
    _ => Map.fromEntries(_liveTsimPlans.entries.where((e) => _approvedTsim.contains(e.key))),
  };

  Future<void> _loadTsim() async {
    if (_busy || !_tsim || _pending != null) return;
    setState(() { _busy = true; _error = null; _liveTsimPlans.clear(); _sku = null; _invalidate(); });
    try {
      final found = <String, String>{};
      final seen = <String>{};
      for (var page = 1; page <= 30; page++) {
        final response = await _api.get<dynamic>('/api/v1/tsim/packages/',
          queryParameters: {'page': page, 'page_size': 500}, parser: (value) => value);
        if (response is Map && response['success'] == false) throw StateError('Catalog unavailable');
        dynamic raw = response;
        for (var i = 0; i < 4 && raw is Map; i++) {
          raw = raw['result'] ?? raw['data'] ?? raw['list'] ?? raw['records'] ?? raw['results'];
        }
        if (raw is! List) throw StateError('Invalid package response');
        final before = seen.length;
        for (final row in raw.whereType<Map>()) {
          final id = '${row['channel_dataplan_id'] ?? row['channelDataplanId'] ?? row['id'] ?? row['dataplan_id'] ?? ''}'.trim();
          if (id.isEmpty) continue;
          seen.add(id);
          if (!_approvedTsim.contains(id) || row['is_available'] == false || row['is_out_of_stock'] == true) continue;
          final mb = double.tryParse('${row['data_allowance'] ?? row['dataAllowance'] ?? row['data_total'] ?? row['dataTotal'] ?? ''}');
          final days = row['day'] ?? row['validity'] ?? row['validity_days'] ?? row['validityDays'];
          final name = '${row['channel_dataplan_name'] ?? row['channelDataplanName'] ?? row['name'] ?? 'Data package'}';
          found[id] = [name, if (mb != null && mb.isFinite && mb > 0) '${(mb / 1024).toStringAsFixed(1)} GB', if (days != null) '$days days'].join(' · ');
        }
        if (raw.length < 500 || seen.length == before || _approvedTsim.every(found.containsKey)) break;
        if (page == 30) throw StateError('Catalog incomplete');
      }
      if (!mounted) return;
      setState(() { _liveTsimPlans.addAll(found); if (found.isEmpty) _error = 'No approved packages available.'; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Live package catalog unavailable.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
      String? batch = pending;
      String? token;
      int? count;
      if (pending != null) {
        try {
          final record = jsonDecode(pending);
          if (record is Map && record['batch'] is String &&
              record['token'] is String && record['count'] is int) {
            batch = record['batch'] as String;
            token = record['token'] as String;
            count = record['count'] as int;
          }
        } catch (_) {
          // Legacy reference has no signed row manifest: keep locked.
        }
      }
      if (mounted) setState(() {
        _scope = scope;
        _pending = batch;
        _pendingToken = token;
        _pendingCount = count;
      });
      if (mounted && token != null) {
        await _checkPending(allowBusy: true);
      }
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
          if (fields.length != 1 || !_plans.containsKey(_sku)) throw const FormatException();
          items.add({'device_ids': sim, 'channel_dataplan_id': _sku!});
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
      final token = p['daily_quote_token'] as String;
      await _storage.savePendingActivation(scope, jsonEncode({
        'batch': batch, 'token': token, 'count': items.length,
      }));
      if (!mounted) return;
      setState(() {
        _pending = batch;
        _pendingToken = token;
        _pendingCount = items.length;
      });
      final result = await _api.post<Map<String,dynamic>>(_endpoint, data: {
        'validate_only': false, 'batch_id': batch, 'items': items,
        'customer_payment_method': _payment, 'daily_quote_token': p['daily_quote_token'],
      }, parser: _map);
      if (mounted) setState(() => _result = result);
      if (mounted) await _checkPending(allowBusy: true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Outcome unconfirmed. Check Orders; do not resubmit.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkPending({bool allowBusy = false}) async {
    final batch = _pending;
    final token = _pendingToken;
    final count = _pendingCount;
    final scope = _scope;
    if ((!allowBusy && _busy) || batch == null || token == null ||
        count == null || count < 1 || count > 100 || scope == null) return;
    if (!allowBusy) setState(() => _busy = true);
    try {
      final status = await _api.post<Map<String, dynamic>>(
        '/api/v1/mobile/worldmove/daily-bulk-status/',
        data: {'batch_id': batch, 'daily_quote_token': token}, parser: _map);
      final rows = status['results'];
      if (status['success'] == true && status['batch_id'] == batch &&
          status['unlock_allowed'] == true && rows is List &&
          rows.length == count && rows.asMap().entries.every((entry) =>
            entry.value is Map && entry.value['index'] == entry.key &&
            entry.value['unlock_allowed'] == true &&
            const ['completed', 'cancelled'].contains(entry.value['order_status']))) {
        await _storage.clearPendingActivation(scope);
        if (mounted) setState(() {
          _pending = null;
          _pendingToken = null;
          _pendingCount = null;
          _invalidate();
          _result = status;
        });
      } else if (mounted) {
        setState(() => _result = status);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Reconciliation unavailable. Batch remains locked.');
    } finally {
      if (!allowBusy && mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && _pending == null && _scope != null;
    final rows = (_result ?? _preview)?['results'];
    return Scaffold(appBar: AppBar(title: const Text('Bulk Top-up')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_pending != null) ...[
          Text('Batch locked: $_pending. Check reconciliation before further purchases.'),
          OutlinedButton(onPressed: !_busy && _pendingToken != null ? () => _checkPending() : null, child: const Text('Check batch status')),
          if (_pendingToken == null) const Text('Legacy batch: contact support.'),
        ],
        DropdownButton<String>(isExpanded: true, value: _operator, items: const [
          DropdownMenuItem(value: 'kpn_daily', child: Text('KPN daily')),
          DropdownMenuItem(value: 'turkey_daily', child: Text('Turkcell daily')),
          DropdownMenuItem(value: 'kpn', child: Text('KPN fixed data')),
          DropdownMenuItem(value: 'turkey', child: Text('Turkcell fixed data')),
          DropdownMenuItem(value: 'lite', child: Text('Pluscell Lite')),
          DropdownMenuItem(value: 'pluscell', child: Text('Pluscell')),
          DropdownMenuItem(value: 'tt', child: Text('Türk Telekom')),
          DropdownMenuItem(value: 'caucasus', child: Text('Caucasus')),
        ], onChanged: enabled ? (v) { setState(() { _operator = v!; _sku = null; _invalidate(); }); if (_tsim) _loadTsim(); } : null),
        if (_tsim) OutlinedButton(onPressed: enabled ? _loadTsim : null, child: const Text('Refresh live packages')),
        DropdownButton<String>(isExpanded: true, value: _sku,
          hint: const Text('Select package'),
          items: _plans.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
          onChanged: enabled ? (v) => setState(() { _sku = v; _invalidate(); }) : null),
        if (_daily) DropdownButton<String>(isExpanded: true, value: _payment, items: const [
          DropdownMenuItem(value: 'cash', child: Text('Cash')),
          DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
          DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
        ], onChanged: enabled ? (v) => setState(() { _payment = v!; _invalidate(); }) : null),
        TextField(controller: _input, enabled: enabled, maxLines: 8,
          decoration: const InputDecoration(labelText: 'SIM numbers, one per line'),
          onChanged: (_) => setState(_invalidate)),
        OutlinedButton(onPressed: enabled ? _validate : null, child: const Text('Dry run')),
        if (!_daily) const Text('Preview only. Paid submission needs a verified total price contract.'),
        if (_preview?['quoted_total_usd'] != null) Text('Quoted total: USD ${_preview!['quoted_total_usd']}'),
        if (_daily) FilledButton(onPressed: _canPay ? _submit : null, child: const Text('Confirm and pay')),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (rows is List) for (final row in rows.whereType<Map>())
          ListTile(title: Text('${row['simNum'] ?? row['device_ids'] ?? row['order_id'] ?? 'SIM'}'),
            subtitle: Text('${row['status'] ?? row['order_status'] ?? 'Unknown'}'),
            trailing: row['success'] == true || row['unlock_allowed'] == true ? const Icon(Icons.check) : const Icon(Icons.info_outline)),
      ])));
  }
}
