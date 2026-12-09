import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../packages/package_catalog.dart';

const cxtravelPhysicalSkus = {
  'Ps_6afbfc0892b9a': 25,
  'Ps_6afbfc089461c': 50,
  'Ps_6afbfc089611c': 80,
};

class CxtravelPhysicalScreen extends StatefulWidget {
  const CxtravelPhysicalScreen({
    super.key,
    required this.package,
    required this.clientId,
  });
  final MobilePackage package;
  final int clientId;
  @override
  State<CxtravelPhysicalScreen> createState() => _CxtravelPhysicalScreenState();
}

class _CxtravelPhysicalScreenState extends State<CxtravelPhysicalScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  final _iccid = TextEditingController();
  DateTime? _date;
  Map<String, dynamic>? _quote;
  String? _scope, _error, _reference;
  bool _busy = false, _attempted = false;
  int? _order;
  static const _base = '/api/v1/cxtravel/physical-sim/';
  @override
  void dispose() {
    _iccid.dispose();
    super.dispose();
  }

  Map<String, dynamic> _parse(dynamic raw) =>
      Map<String, dynamic>.from(raw as Map);
  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> data) =>
      _api.post<Map<String, dynamic>>(
        '$_base$path',
        data: data,
        parser: _parse,
      );
  String _day(DateTime date) => date.toIso8601String().substring(0, 10);
  String _uuid() {
    final r = Random.secure();
    final bytes = List.generate(16, (_) => r.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final h = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _review() async {
    if (_busy || _attempted) return;
    final p = widget.package;
    final client = widget.clientId;
    final iccid = _iccid.text.trim();
    final date = _date;
    if (p.provider != 'cxtravel' ||
        p.packageType != 'simcard' ||
        !cxtravelPhysicalSkus.containsKey(p.id) ||
        !p.canPurchase ||
        client <= 0 ||
        !RegExp(r'^[0-9]{18,22}$').hasMatch(iccid) ||
        date == null ||
        _day(date).compareTo(_day(DateTime.now())) < 0) {
      setState(() => _error = 'Check ICCID and activation date.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _quote = null;
    });
    try {
      final profile = await _storage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty)
        throw StateError('Account unavailable');
      // Account-wide pending scope prevents a different SKU or customer retry.
      _scope = 'cxtravel-physical:$owner';
      final previous = await _storage.readPendingActivation(_scope!);
      if (previous != null) {
        _attempted = true;
        _reference = previous;
        throw StateError('Previous request requires review');
      }
      final stock = await _post('readiness/', {
        'iccid': iccid,
        'client_id': client,
        'package_id': p.id,
      });
      final id = stock['inventory_id'];
      if (id is! int ||
          id <= 0 ||
          id == 2152 ||
          stock['stock_verified'] != true ||
          stock['checkout_enabled'] != false ||
          stock['iccid_last6'] != iccid.substring(iccid.length - 6) ||
          stock['customer_id'] != client ||
          stock['package_id'] != p.id) {
        throw StateError('Owned unused stock not verified');
      }
      final quote = await _post('readiness/', {
        'inventory_id': id,
        'client_id': client,
        'package_id': p.id,
        'activation_date': _day(date),
      });
      final usd = quote['wallet_quote_usd'];
      final eur = double.tryParse('${quote['price_eur']}');
      if (quote['inventory_id'] != id ||
          quote['customer_id'] != client ||
          quote['package_id'] != p.id ||
          quote['activation_date'] != _day(date) ||
          quote['wallet_debited'] != false ||
          quote['order_created'] != false ||
          usd is! String ||
          !RegExp(r'^[0-9]+\.[0-9]{2}$').hasMatch(usd) ||
          double.parse(usd) <= 0 ||
          !double.parse(usd).isFinite ||
          eur == null ||
          !eur.isFinite ||
          p.currency != 'EUR' ||
          (eur - p.price).abs() >= .005) {
        throw StateError('Quote identity or price changed');
      }
      _quote = quote;
      if (!_released)
        _error = 'Purchase not released by server or insufficient funds.';
    } catch (_) {
      _error =
          'SIM or quote unavailable. Check existing orders before retrying.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _released =>
      _quote?['checkout_enabled'] == true &&
      _quote?['supplier_cost_certified'] == true &&
      _quote?['wallet_sufficient'] == true &&
      _quote?['allocation_sufficient'] == true;
  Future<void> _pay() async {
    if (_busy || _attempted || !_released || _scope == null) return;
    final q = _quote!;
    setState(() {
      _busy = true;
      _attempted = true;
      _error = null;
    });
    try {
      _reference = _uuid();
      await _storage.savePendingActivation(_scope!, _reference!);
      final result = await _post('checkout/', {
        'inventory_id': q['inventory_id'],
        'client_id': widget.clientId,
        'package_id': widget.package.id,
        'activation_date': q['activation_date'],
        'expected_usd': q['wallet_quote_usd'],
        'request_id': _reference,
        'confirm': true,
      });
      final order = result['order_id'];
      if (order is! int ||
          order <= 0 ||
          result['activation_confirmed'] != false ||
          result['automatic_retry_allowed'] != false)
        throw StateError('Receipt unverified');
      _order = order;
      // Supplier completion is not confirmed; keep reference for reconciliation.
    } catch (_) {
      _error = 'Payment outcome requires review. Do not submit again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Llamaya Physical SIM')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          widget.package.name,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _iccid,
          enabled: !_busy && !_attempted,
          keyboardType: TextInputType.number,
          maxLength: 22,
          onChanged: (_) => setState(() {
            _quote = null;
            _error = null;
          }),
          decoration: const InputDecoration(labelText: 'SIM ICCID'),
        ),
        OutlinedButton.icon(
          onPressed: _busy || _attempted
              ? null
              : () async {
                  final now = DateUtils.dateOnly(DateTime.now());
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: _date ?? now,
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 365)),
                  );
                  if (mounted && selected != null)
                    setState(() {
                      _date = selected;
                      _quote = null;
                      _error = null;
                    });
                },
          icon: const Icon(Icons.calendar_today),
          label: Text(_date == null ? 'Activation date' : _day(_date!)),
        ),
        if (_quote != null) ...[
          Text('Verified wallet charge: USD ${_quote!['wallet_quote_usd']}'),
          Text('Price: EUR ${_quote!['price_eur']}'),
        ],
        if (_reference != null) Text('Reference: $_reference'),
        if (_order != null)
          Text('Order #$_order — pending supplier activation'),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 16),
        if (!_attempted)
          OutlinedButton(
            onPressed: _busy ? null : _review,
            child: const Text('Verify SIM and price'),
          ),
        if (!_attempted && _released)
          FilledButton(
            onPressed: _busy ? null : _pay,
            child: const Text('Confirm payment and activate SIM'),
          ),
        OutlinedButton(
          onPressed: _busy ? null : () => context.go('/orders'),
          child: const Text('View orders'),
        ),
      ],
    ),
  );
}
