import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';

class ProviderBulkTopupScreen extends StatefulWidget {
  const ProviderBulkTopupScreen({super.key});
  @override
  State<ProviderBulkTopupScreen> createState() => _ProviderBulkTopupScreenState();
}

class _ProviderBulkTopupScreenState extends State<ProviderBulkTopupScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  final _input = TextEditingController();
  static const _tsim = {
    '388fa094057f45d78d938e4a3fa4675c', 'aac176aee32e49fc946e62d11285bf73',
    '4683e0dff9354c3d8ecd342458e09384', 'd1d95a0c62d04120854d08212962cfe5',
    'a33b46b283294c1d94b25b67328652f2', '7355e704a33c43989a9484f8fe133bd0',
    '0e2fd26eed3d479dab6fd06ab89ac819', 'b7e3f7e7bc9945b384df3fb99a6d3a66',
    'a62ddde30d4048579db9c247e1374125', '8888ec51d0b541d792487f85670fb601',
    'c48dd57a94df432aaf95ea1aec8e7bd7', '9b752b7278ae4e65a04011f1deb0714d',
    '75c79862611e4281b37863fcb9de7bb3', '594d53549960404f9d4b7731fed8785f',
    '0eccb6ea7fbc43b3a2e120372c52cfa3', 'f80cc03e90f24fe09b9cbf60937c03c3',
    'eaa25a42bc464b71835dd2a4649353f2', '7aba2dee9d7d4fb087f6b7d3aaf7d531',
    '84d2e94c9a5f475e988b90bb78641bf0',
  };
  static final _fixed = RegExp(r'^WM-(?:EU-[BC]|TR)-T(?:3|5|10|20|30|50)-30D$');
  static final _daily = RegExp(r'^(?:WM-EU-B-10GB-(?:7|10|15|20|30)D|WM-TR-10MAX-(?:5|10|15|20|30)D)$');
  String _provider = 'worldmove', _payment = 'cash';
  bool _busy = true;
  String? _scope, _pending, _batch, _validatedKey, _error, _quoteToken, _total;
  List<Map<String,dynamic>> _results = [];

  @override
  void initState() { super.initState(); _restore(); }
  @override
  void dispose() { _input.dispose(); super.dispose(); }

  Future<void> _restore() async {
    try {
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null) throw const FormatException('Account unavailable');
      _scope = 'provider-bulk:$owner';
      _pending = await _storage.readPendingActivation(_scope!);
    } catch (_) { _error = 'Account verification unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }
  void _invalidate() {
    _batch = null; _validatedKey = null; _quoteToken = null; _total = null;
    _results = []; _error = null;
  }
  List<Map<String,String>> _rows() {
    final rows = <Map<String,String>>[];
    final seen = <String>{};
    for (final raw in const LineSplitter().convert(_input.text)) {
      if (raw.trim().isEmpty) continue;
      final parts = raw.trim().split(',').map((s) => s.trim()).toList();
      if (parts.length != 2) throw const FormatException('Use one SIM identifier and SKU per row.');
      final id = parts[0], sku = parts[1];
      if (!seen.add(id)) throw const FormatException('Duplicate SIM identifier.');
      if (_provider == 'worldmove') {
        if (!RegExp(r'^\d{20}$').hasMatch(id) || (!_fixed.hasMatch(sku) && !_daily.hasMatch(sku))) {
          throw const FormatException('Invalid SIM or unsupported Worldmove SKU.');
        }
        rows.add({'simNum': id, 'wmproductId': sku});
      } else {
        if (!RegExp(r'^[A-Za-z0-9-]{6,128}$').hasMatch(id) || !_tsim.contains(sku)) {
          throw const FormatException('Invalid device or unapproved TSIM SKU.');
        }
        rows.add({'device_ids': id, 'channel_dataplan_id': sku});
      }
    }
    if (rows.isEmpty || rows.length > 100) throw const FormatException('Enter 1–100 rows.');
    return rows;
  }
  Map<String,dynamic> _body(dynamic raw) => Map<String,dynamic>.from(raw as Map);

  Future<void> _run(bool validateOnly) async {
    if (_busy || _scope == null || _pending != null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final rows = _rows();
      final dailyCount = rows.where((r) => _daily.hasMatch(r['wmproductId'] ?? '')).length;
      final daily = dailyCount > 0;
      if (daily && dailyCount != rows.length) throw const FormatException('Separate daily and fixed packages.');
      final key = jsonEncode([_provider,_payment,rows]);
      if (validateOnly) {
        _invalidate();
        final rand = Random.secure();
        _batch = 'mobile-' + List.generate(32, (_) => rand.nextInt(16).toRadixString(16)).join();
      } else {
        if (_validatedKey != key || _batch == null || (daily && _quoteToken == null)) {
          throw const FormatException('Validate these exact rows before submission.');
        }
        if (!mounted) return;
        final confirmed = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          title: const Text('Confirm batch submission'),
          content: Text(daily ? 'Submit ${rows.length} rows for USD $_total?' :
            'Submit ${rows.length} validated rows? Charges follow server pricing. Do not retry uncertain results.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c,false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c,true), child: const Text('Confirm')),
          ]));
        if (confirmed != true || !mounted) return;
        _pending = _batch;
        await _storage.savePendingActivation(_scope!, _pending!);
      }
      final result = await _api.post<Map<String,dynamic>>(
        _provider == 'worldmove' ? '/api/v1/mobile/worldmove/bulk-topup/' : '/api/v1/tsim/bulk-topup/',
        data: {'validate_only': validateOnly, 'batch_id': _batch, 'items': rows,
          if (daily) 'customer_payment_method': _payment,
          if (daily && !validateOnly) 'daily_quote_token': _quoteToken}, parser: _body);
      _results = (result['results'] as List).map((v) => Map<String,dynamic>.from(v as Map)).toList();
      if (validateOnly) {
        if (_results.length != rows.length || _results.any((v) => v['success'] != true)) {
          throw const FormatException('Some rows failed validation.');
        }
        if (daily) {
          final token = result['daily_quote_token'];
          final total = result['quoted_total_usd']?.toString();
          final amount = double.tryParse(total ?? '');
          if (token is! String || token.isEmpty || amount == null || !amount.isFinite || amount <= 0) {
            throw const FormatException('Daily batch quote not verified.');
          }
          _quoteToken = token; _total = total;
        }
        _validatedKey = key;
      } else {
        _validatedKey = null;
        // No automatic unlock: supplier acceptance does not establish financial reconciliation.
      }
    } catch (e) {
      if (validateOnly) { _validatedKey = null; _quoteToken = null; _total = null; }
      _error = _pending != null ? 'Batch outcome requires review. Do not resubmit. Reference: $_pending' :
        e is FormatException ? e.message : 'Server validation unavailable.';
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bulk Top-up')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      if (_busy) const LinearProgressIndicator(),
      if (_pending != null) Text('Submitted batch: $_pending. Review Orders and contact support before further submissions.'),
      DropdownButtonFormField<String>(initialValue: _provider,
        decoration: const InputDecoration(labelText: 'Operator family'),
        items: const [DropdownMenuItem(value: 'worldmove',child: Text('KPN / Turkcell / Pluscell Lite')),
          DropdownMenuItem(value: 'tsim',child: Text('Pluscell / Türk Telekom / Caucasus'))],
        onChanged: _busy || _pending != null ? null : (v) => setState(() { _provider = v!; _invalidate(); })),
      TextField(controller: _input, minLines: 6, maxLines: 12,
        enabled: !_busy && _pending == null,
        decoration: const InputDecoration(labelText: 'SIM identifier, package SKU (one per line)'),
        onChanged: (_) => setState(_invalidate)),
      DropdownButtonFormField<String>(initialValue: _payment,
        decoration: const InputDecoration(labelText: 'Daily batch customer payment'),
        items: const [DropdownMenuItem(value:'cash',child:Text('Cash')),
          DropdownMenuItem(value:'bank_transfer',child:Text('Bank transfer')),
          DropdownMenuItem(value:'credit_card',child:Text('Credit card'))],
        onChanged: _busy || _pending != null ? null : (v) => setState(() { _payment = v!; _invalidate(); })),
      if (_error != null) Text(_error!),
      if (_total != null) Text('Verified daily total: USD $_total'),
      OutlinedButton(onPressed: _busy || _pending != null ? null : () => _run(true), child: const Text('Dry run')),
      FilledButton(onPressed: _busy || _pending != null || _validatedKey == null ? null : () => _run(false),
        child: const Text('Submit verified batch')),
      for (var i = 0; i < _results.length; i++)
        ListTile(title: Text('Row ${i+1}'),
          subtitle: Text('${_results[i]['status'] ?? (_results[i]['success'] == true ? 'Accepted' : 'Review required')}')),
    ]),
  );
}
