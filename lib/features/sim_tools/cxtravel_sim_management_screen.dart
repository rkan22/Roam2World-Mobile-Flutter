import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/api_client.dart';
import '../../design_system/components/b2b_workspace_layout.dart';

class CxtravelSimManagementScreen extends StatefulWidget {
  const CxtravelSimManagementScreen({super.key});
  @override
  State<CxtravelSimManagementScreen> createState() => _CxtravelSimManagementScreenState();
}

class _CxtravelSimManagementScreenState extends State<CxtravelSimManagementScreen> {
  final _api = ApiClient();
  final _input = TextEditingController();
  static const _linesPath = '/api/v1/cxtravel/physical-sim/operator-lines/';
  static const _carriers = {'Orange-FR': 'Orange France', 'Vodafone-ES': 'Vodafone', 'Mtel-DE': 'MTEL'};
  String _kind = 'iccid';
  bool _searching = false, _loading = true, _checking = false;
  String? _error, _lineError, _feedback;
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _lines = [];
  final _usage = <int, Map<String, dynamic>>{};

  Map<String, dynamic> _map(dynamic value) => Map<String, dynamic>.from(value as Map);

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _input.dispose(); super.dispose(); }

  Future<void> _search() async {
    if (_searching) return;
    final value = _input.text.trim();
    final pattern = _kind == 'iccid' ? RegExp(r'^[0-9]{18,22}$') : RegExp(r'^[0-9]{6,15}$');
    setState(() { _result = null; _error = null; });
    if (!pattern.hasMatch(value)) {
      setState(() => _error = _kind == 'iccid' ? 'Enter 18–22 digits.' : 'Enter 6–15 digits.');
      return;
    }
    setState(() => _searching = true);
    try {
      final reply = await _api.post<Map<String, dynamic>>('/api/v1/cxtravel/sim-search/',
        data: {'search_type': _kind, 'value': value}, parser: _map);
      var data = _map(reply['data'] ?? reply);
      if (data['data'] is Map) data = _map(data['data']);
      final result = _map(data['result']);
      if (data['provider'] != 'cxtravel' || data['search_type'] != _kind ||
          data['read_only'] != true || data['checkout_enabled'] != false ||
          data['renew_enabled'] != false ||
          (_kind == 'iccid' && (result['supplier'] != 'cxtravel' ||
            result['checkout_enabled'] != false || result['renew_enabled'] != false)) ||
          (_kind == 'phone' && (result['operator'] != 'llamaya' || result['read_only'] != true))) {
        throw const FormatException('Unverified lookup.');
      }
      if (mounted) setState(() => _result = result);
    } catch (_) {
      if (mounted) setState(() => _error = 'Lookup unavailable. Check that the SIM or number belongs to your account.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _load() async {
    setState(() { _loading = true; _lineError = null; _lines = []; _usage.clear(); });
    try {
      final reply = await _api.get<Map<String, dynamic>>(_linesPath, parser: _map);
      final data = _map(reply['data'] ?? reply);
      if (data['read_only'] != true || data['supplier_requests'] != 0 || data['results'] is! List) {
        throw const FormatException('Unverified lines.');
      }
      final rows = (data['results'] as List).whereType<Map>()
          .map(_map).where((r) => r['inventory_id'] is int &&
            (r['inventory_id'] as int) > 0 && _carriers.containsKey(r['carrier'])).toList();
      if (mounted) setState(() => _lines = rows);
    } catch (_) {
      if (mounted) setState(() => _lineError = 'Physical SIM lines unavailable.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _check(Map<String, dynamic> row, {required bool usage}) async {
    if (_checking || _loading || row[usage ? 'can_query_usage' : 'can_readback'] != true) return;
    final id = row['inventory_id'] as int;
    setState(() { _checking = true; _feedback = null; _usage.remove(id); });
    try {
      final reply = await _api.post<Map<String, dynamic>>(
        '$_linesPath$id/${usage ? 'usage' : 'readback'}/', data: {}, parser: _map);
      final data = _map(reply['data'] ?? reply);
      if (usage) {
        if (data['inventory_id'] != id || data['read_only'] != true ||
            data['wallet_changed'] != false || data['order_changed'] != false) {
          throw const FormatException('Unverified usage.');
        }
        if (mounted) setState(() => _usage[id] = data);
      } else {
        if (data['order_id'] != row['order_id'] || data['activation_confirmed'] is! bool) {
          throw const FormatException('Unverified activation.');
        }
        if (!mounted) return;
        setState(() => _feedback = data['activation_confirmed'] == true
            ? 'Activation confirmed.' : 'Activation not confirmed. Do not reorder.');
        await _load();
      }
    } catch (_) {
      if (mounted) setState(() => _feedback = 'Status unavailable. Do not reorder or assume remaining data.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _remaining(Map<String, dynamic>? data) {
    final value = double.tryParse('${data?['remaining_gb']}');
    return data?['usage_verified'] == true && value != null && value.isFinite && value >= 0
        ? '${value.toStringAsFixed(2)} GB' : 'Unverified';
  }
  Widget _field(String label, dynamic value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Text('$label: ${value == null || value == '' ? 'Unavailable' : value}'),
  );

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('SIM Management')),
      body: ListView(padding: WorkspaceLayout.pagePadding(context, maxWidth: 900), children: [
        const WorkspaceSection(title: 'SIM lookup', icon: Icons.search,
          subtitle: 'Owned SIMs and approved Llamaya numbers. Read only.'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _kind,
          items: const [DropdownMenuItem(value: 'iccid', child: Text('ICCID')),
            DropdownMenuItem(value: 'phone', child: Text('Phone number'))],
          onChanged: _searching ? null : (v) => setState(() {
            _kind = v!; _input.clear(); _result = null; _error = null;
          })),
        TextField(controller: _input, enabled: !_searching,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(_kind == 'iccid' ? 22 : 15)],
          decoration: const InputDecoration(labelText: 'SIM identifier'),
          onChanged: (_) => setState(() { _result = null; _error = null; })),
        FilledButton(onPressed: _searching ? null : _search, child: const Text('Search')),
        if (_searching) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (result != null) Card(child: Padding(padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_kind == 'iccid') ...[
              _field('Status', result['status']), _field('Package', result['package_id']),
              _field('Start', result['start_time']), _field('End', result['end_time']),
              _field('Package change', result['can_edit_on_supplier'] == true ? 'Preview only' : 'Disabled'),
            ] else ...[
              _field('Status', result['supplier_status']), _field('Remaining data', _remaining(result)),
              _field('Expiry', result['expiry_date']), _field('Activation', result['activation_date']),
              _field('Plans', result['plan_ids'] is List ? (result['plan_ids'] as List).join(', ') : null),
            ],
          ]))),
        const SizedBox(height: 20),
        Row(children: [const Expanded(child: Text('Physical SIM Lines')),
          IconButton(onPressed: _loading || _checking ? null : _load, icon: const Icon(Icons.refresh))]),
        if (_loading || _checking) const LinearProgressIndicator(),
        if (_lineError != null) Text(_lineError!),
        if (_feedback != null) Text(_feedback!),
        if (!_loading && _lineError == null && _lines.isEmpty) const Text('No physical SIM sales yet.'),
        for (final row in _lines) Card(child: Padding(padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_carriers[row['carrier']]} · ${row['package_name'] ?? ''}'),
            _field('ICCID', '•••• ${row['iccid_last6'] ?? ''}'),
            _field('Customer', row['customer_name']), _field('Order', row['order_number']),
            _field('Activation', row['activation_date']), _field('Validity end', row['validity_end_date']),
            _field('Status', row['state'] == 'prepaid_sold' ? 'Sold; network activation not verified' :
              row['activation_confirmed'] == true && row['order_status'] == 'completed' ? 'Activation confirmed' :
              const ['outcome_unknown', 'submission_claimed'].contains(row['state']) ? 'Manual review' : 'Pending activation'),
            if (row['can_readback'] == true)
              OutlinedButton(onPressed: _checking || _loading ? null : () => _check(row, usage: false),
                child: const Text('Check activation')),
            if (row['carrier'] == 'Orange-FR') ...[
              _field('Remaining data', _remaining(_usage[row['inventory_id']])),
              if (row['can_query_usage'] == true)
                OutlinedButton(onPressed: _checking || _loading ? null : () => _check(row, usage: true),
                  child: const Text('Check usage')),
            ],
          ]))),
      ]),
    );
  }
}
