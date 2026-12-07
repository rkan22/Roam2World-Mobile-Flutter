import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import 'esim_catalog.dart';

class TsimRenewalScreen extends StatefulWidget {
  const TsimRenewalScreen({super.key, required this.esim});
  final MobileEsim esim;
  @override
  State<TsimRenewalScreen> createState() => _TsimRenewalScreenState();
}

class _TsimRenewalScreenState extends State<TsimRenewalScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  List<Map<String, dynamic>> _plans = [];
  String? _sku, _payment, _error, _scope, _reference;
  bool _loading = true, _released = false, _attempted = false;
  int? _order;
  String? _status;
  static const _base = '/api/v1/tsim/';

  @override
  void initState() { super.initState(); _load(); }

  Map<String, dynamic> _parse(dynamic body) {
    if (body is! Map || body['success'] != true) throw const FormatException('Request not confirmed');
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>> _catalog() => _api.get<Map<String, dynamic>>(
    '${_base}esim-renewal-packages/',
    queryParameters: {'iccid': widget.esim.iccid}, parser: _parse);

  bool _valid(Map row) {
    final price = double.tryParse('${row['selling_price']}');
    return RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch('${row['channel_dataplan_id'] ?? ''}') &&
      row['price_status'] == 'server_pricing_quote' && row['selling_currency'] == 'USD' &&
      price != null && price.isFinite && price > 0;
  }

  bool _owned(Map data) => data['esim_id'] == widget.esim.id &&
    data['iccid'] == widget.esim.iccid && data['packages'] is List;

  Future<void> _load() async {
    setState(() { _loading = true; _released = false; _error = null; _sku = null; _plans = []; });
    try {
      if (widget.esim.providerKey.toLowerCase() != 'tsim' || widget.esim.id <= 0 ||
          !RegExp(r'^89[0-9]{17,20}$').hasMatch(widget.esim.iccid)) {
        throw const FormatException('Invalid line');
      }
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) throw const FormatException('Account unavailable');
      _scope = 'tsim-renew:$owner:${widget.esim.id}';
      _reference = await _storage.readPendingActivation(_scope!);
      if (_reference != null) { _attempted = true; return; }
      final data = await _catalog();
      if (!_owned(data)) throw const FormatException('Line mismatch');
      final unique = <String, Map<String, dynamic>>{};
      for (final row in (data['packages'] as List).whereType<Map>()) {
        if (_valid(row)) unique['${row['channel_dataplan_id']}'] = Map<String, dynamic>.from(row);
      }
      _plans = unique.values.toList();
      _released = data['paid_checkout_enabled'] == true;
    } catch (_) { _error = 'Owned line or renewal catalog unavailable.'; }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _submit() async {
    if (_loading || _attempted || !_released || _scope == null ||
        _sku == null || _payment == null) {
      return;
    }
    final chosen = _plans.firstWhere((p) => p['channel_dataplan_id'].toString() == _sku);
    final price = double.parse(chosen['selling_price'].toString());
    setState(() { _loading = true; _error = null; });
    try {
      final current = await _catalog();
      if (!_owned(current) || current['paid_checkout_enabled'] != true) throw const FormatException('Release unavailable');
      final matches = (current['packages'] as List).whereType<Map>().where((p) =>
        p['channel_dataplan_id'].toString() == _sku && _valid(p)).toList();
      if (matches.length != 1 || (double.parse(matches.single['selling_price'].toString()) - price).abs() >= .005) {
        throw const FormatException('Price changed');
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Confirm same-line renewal'),
        content: Text('${chosen['name']}\nUSD ${price.toStringAsFixed(2)}\nExisting eSIM will be retained.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm payment')),
        ],
      ));
      if (confirmed != true || !mounted) return;
      final random = Random.secure();
      _reference = 'renew-${List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join()}';
      _attempted = true;
      await _storage.savePendingActivation(_scope!, _reference!);
      final result = await _api.post<Map<String, dynamic>>('${_base}esim-renewal-checkout/',
        data: {'esim_id': widget.esim.id, 'channel_dataplan_id': _sku,
          'client_order_id': _reference, 'customer_payment_method': _payment}, parser: _parse);
      final order = result['financial_order_id'];
      if (order is! int || order <= 0 || result['do_not_retry'] != true) {
        throw const FormatException('Unverified receipt');
      }
      _order = order;
      _status = result['status']?.toString();
      if (_status == 'completed' && result['supplier_status'] == 'success') {
        await _storage.clearPendingActivation(_scope!);
      }
    } catch (_) {
      _error = _attempted ? 'Renewal outcome requires review. Do not submit again.' : 'Renewal release or price changed. Reload options.';
    } finally { if (mounted) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pluscell Renewal')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      Text(widget.esim.packageName),
      Text('ICCID: ${widget.esim.iccid}'),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_attempted) ...[
        Text('Reference: ${_reference ?? 'Unavailable'}'),
        if (_order != null) Text('Order #$_order · ${_status ?? 'Pending review'}'),
        const Text('Check Orders before any further renewal.'),
        OutlinedButton(onPressed: () => context.go('/orders'), child: const Text('View orders')),
      ] else ...[
        if (!_released) const Text('Paid renewal is not released by the server.'),
        DropdownButtonFormField<String>(
          key: ValueKey(_plans.length.toString() + (_sku ?? '')),
          initialValue: _sku, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Renewal package'),
          items: _plans.map((p) => DropdownMenuItem<String>(
            value: p['channel_dataplan_id'].toString(),
            child: Text('${p['name']} · USD ${p['selling_price']}', overflow: TextOverflow.ellipsis))).toList(),
          onChanged: _loading ? null : (v) => setState(() => _sku = v)),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _payment,
          decoration: const InputDecoration(labelText: 'Customer payment'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
          ],
          onChanged: _loading ? null : (v) => setState(() => _payment = v)),
        const SizedBox(height: 16),
        FilledButton(onPressed: _loading || !_released || _sku == null || _payment == null ? null : _submit,
          child: const Text('Review renewal')),
        OutlinedButton(onPressed: _loading ? null : _load, child: const Text('Reload packages')),
      ],
    ]),
  );
}
