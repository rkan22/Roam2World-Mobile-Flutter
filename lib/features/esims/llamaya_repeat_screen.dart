import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import 'esim_catalog.dart';

class LlamayaRepeatScreen extends StatefulWidget {
  const LlamayaRepeatScreen({super.key, required this.esim});
  final MobileEsim esim;
  @override
  State<LlamayaRepeatScreen> createState() => _LlamayaRepeatScreenState();
}

class _LlamayaRepeatScreenState extends State<LlamayaRepeatScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  static const _catalog = {25: 6, 50: 2, 80: 4};
  int _gb = 25;
  bool _busy = true, _ready = false;
  String? _error, _scope, _pending, _message;
  Map<String,dynamic>? _quote;
  List<Map<String,dynamic>> _drafts = [], _offers = [], _legacy = [];
  final _statuses = <int,Map<String,dynamic>>{};
  String get _base => '/api/v1/activationsim/sales/lines/${Uri.encodeComponent(widget.esim.activationSimReference)}/';
  Map<String,dynamic> _parse(dynamic body) {
    var m = Map<String,dynamic>.from(body as Map);
    for (var i = 0; i < 2 && m['data'] is Map; i++) {
      m = Map<String,dynamic>.from(m['data'] as Map);
    }
    return m;
  }
  Future<Map<String,dynamic>> _get(String path, {Map<String,dynamic>? query}) =>
    _api.get(_base + path, queryParameters: query, parser: _parse);
  List<Map<String,dynamic>> _list(Map<String,dynamic> m, String key) =>
    (m[key] as List).map((v) => Map<String,dynamic>.from(v as Map)).toList();
  String? _price(Map<String,dynamic>? q) {
    final v = q?['partner_price_usd'];
    if (q?['partner_price_available'] != true || v is! String ||
        !RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(v)) {
      return null;
    }
    final n = double.tryParse(v);
    return n != null && n.isFinite && n > 0 ? v : null;
  }

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _busy = true; _ready = false; _error = null; _quote = null; });
    try {
      if (widget.esim.providerKey.toLowerCase() != 'activationsim' ||
          widget.esim.physical || widget.esim.activationSimReference.trim().isEmpty) {
        throw const FormatException('Owned eSIM required');
      }
      final p = await _storage.readProfile();
      final owner = p?['id'] ?? p?['user_id'];
      if (owner == null) throw const FormatException('Account unavailable');
      _scope = 'llamaya-repeat:$owner:${widget.esim.activationSimReference}';
      _pending = await _storage.readPendingActivation(_scope!);
      final results = await Future.wait([
        _get('esim-topup-preflight/'), _get('esim-repeat-drafts/'),
        _get('esim-topup-drafts/'),
      ]);
      if (results[0]['mode'] != 'one_time_bonus_preview') throw const FormatException('Unverified catalog');
      _offers = _list(results[0], 'available_bonuses').where((o) =>
        o['purchase_enabled'] == false && (o['unlimited_label'] == true ||
          (o['data_gb'] is num && (o['data_gb'] as num) > 0))).toList();
      _drafts = _list(results[1], 'drafts');
      _legacy = _list(results[2], 'drafts');
      _ready = true;
    } catch (_) { _error = 'Could not verify existing line and transaction history.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<Map<String,dynamic>> _freshQuote() async {
    final q = await _get('esim-repeat-quote/', query: {'gb': _gb});
    if (q['mode'] != 'repeat_${_gb}gb_price_preview' ||
        q['catalog_product_id'] != _catalog[_gb] || _price(q) == null) {
      throw const FormatException('Unverified quote');
    }
    return q;
  }
  Future<void> _checkQuote() async {
    setState(() { _busy = true; _quote = null; _error = null; });
    try { _quote = await _freshQuote(); }
    catch (_) { _error = 'Partner quote unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<bool> _confirm(String title, String detail) async =>
    await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(title), content: Text(detail), actions: [
        TextButton(onPressed: () => Navigator.pop(c,false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c,true), child: const Text('Confirm')),
      ])) == true;

  Future<void> _prepare() async {
    if (_busy || !_ready || _pending != null || _quote == null ||
        _drafts.any((d) => d['status'] == 'draft_unfunded')) {
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final latest = _list(await _get('esim-repeat-drafts/'), 'drafts');
      if (latest.any((d) => d['status'] == 'draft_unfunded')) throw const FormatException('Open draft');
      final fresh = await _freshQuote();
      if (_price(fresh) != _price(_quote) || !mounted) throw const FormatException('Quote changed');
      if (!await _confirm('Prepare unpaid draft', 'Add $_gb GB to this existing eSIM. No wallet debit or supplier submission.')) return;
      final rand = Random.secure();
      final key = 'llamaya-repeat-${List.generate(32, (_) => rand.nextInt(16).toRadixString(16)).join()}';
      _pending = 'draft:$key';
      await _storage.savePendingActivation(_scope!, _pending!);
      await _api.post('${_base}esim-repeat-drafts/', data: {
        'client_key': key, 'confirm_unfunded_draft': true, 'gb': _gb,
      }, parser: _parse);
      _drafts = _list(await _get('esim-repeat-drafts/'), 'drafts');
      if (!_drafts.any((d) => d['status'] == 'draft_unfunded' && d['catalog_product_id'] == _catalog[_gb])) {
        throw const FormatException('Draft not verified');
      }
      await _storage.clearPendingActivation(_scope!);
      _pending = null;
      _quote = null;
    } catch (_) { _error = 'Draft or quote needs review. Do not repeat an uncertain request.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _status(int id) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final s = await _get('esim-repeat-drafts/$id/status/');
      if (s['draft_id'] != id || s['payment_recorded'] is! bool ||
          s['supplier_fulfillment_confirmed'] != false) {
        throw const FormatException('Unverified status');
      }
      _statuses[id] = s;
      _drafts = _list(await _get('esim-repeat-drafts/'), 'drafts');
      if (_pending == 'pay:$id' && s['payment_recorded'] == true && s['wallet_debit_verified'] == true) {
        await _storage.clearPendingActivation(_scope!);
        _pending = null;
        _quote = null;
      }
    } catch (_) { _error = 'Payment or delivery status unavailable.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  bool _mayPay(Map<String,dynamic> d, Map<String,dynamic>? q) =>
    _pending == null && d['status'] == 'draft_unfunded' &&
    d['draft_id'] is int && (d['draft_id'] as int) > 0 &&
    q?['approved_pilot_draft_id'] == d['draft_id'] &&
    d['catalog_product_id'] == _catalog[_gb] &&
    q?['catalog_product_id'] == _catalog[_gb] &&
    q?['purchase_enabled'] == true && q?['payment_authorized'] == true &&
    _statuses[d['draft_id']]?['payment_recorded'] == false && _price(q) != null;

  Future<void> _pay(Map<String,dynamic> d) async {
    if (_busy || !_mayPay(d, _quote)) return;
    setState(() { _busy = true; _error = null; });
    final id = d['draft_id'] as int;
    try {
      final q = await _freshQuote();
      final s = await _get('esim-repeat-drafts/$id/status/');
      if (s['draft_id'] != id || s['payment_recorded'] != false ||
          !_mayPay(d,q) || _price(q) != _price(_quote) || !mounted) {
        throw const FormatException('Authorization changed');
      }
      if (!await _confirm('Confirm one-time payment', 'Pay ${_price(q)} USD for $_gb GB. Supplier delivery requires separate verification.')) return;
      _pending = 'pay:$id';
      await _storage.savePendingActivation(_scope!, _pending!);
      final result = await _api.post('${_base}esim-repeat-drafts/$id/pilot-checkout/',
        data: {'confirm_payment': true, 'confirmed_amount_usd': _price(q)}, parser: _parse);
      _message = result['status'] == 'funded_pending_supplier' && result['payment_id'] is int
        ? 'Payment recorded. Supplier delivery pending.' : 'Payment response needs review. Do not retry.';
    } catch (_) { _error = _pending == null ? 'Payment approval changed.' : 'Payment outcome uncertain. Do not retry.'; }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Llamaya Renewal & Top-up')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text(widget.esim.iccid),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_message != null) Text(_message!),
      if (_pending != null) const Text('Unresolved transaction. Check status or contact support before another payment.'),
      for (final o in _offers) ListTile(
        title: Text(o['unlimited_label'] == true ? 'Unlimited' : '${o['data_gb']} GB'),
        subtitle: Text('${o['duration_days'] ?? 28} days · ${_price(o) == null ? 'Contact admin' : '${_price(o)} USD'}'),
        trailing: const Text('Preview')),
      DropdownButton<int>(value: _gb, isExpanded: true,
        items: _catalog.keys.map((v) => DropdownMenuItem(value: v, child: Text('$v GB repeat'))).toList(),
        onChanged: _busy || !_ready ? null : (v) => setState(() { _gb = v!; _quote = null; })),
      OutlinedButton(onPressed: _busy || !_ready ? null : _checkQuote, child: const Text('Check price')),
      if (_quote != null) ...[
        Text('USD ${_price(_quote)} · Projected ${_quote!['projected_total_gib'] ?? 'Unknown'} GB'),
        FilledButton(onPressed: _busy || _pending != null || _drafts.any((d) => d['status'] == 'draft_unfunded') ? null : _prepare,
          child: const Text('Prepare unpaid draft')),
      ],
      const Text('Previous transactions'),
      for (final d in _drafts.where((d) => d['draft_id'] is int && (d['draft_id'] as int) > 0)) ...[
        ListTile(title: Text('Repeat #${d['draft_id']}'),
          subtitle: Text('${d['status']} · ${_statuses[d['draft_id']]?['payment_recorded'] == true ? 'Payment recorded' : 'Check payment status'}'),
          trailing: TextButton(onPressed: _busy ? null : () => _status(d['draft_id'] as int), child: const Text('Check'))),
        if (_mayPay(d,_quote)) FilledButton(onPressed: _busy ? null : () => _pay(d), child: Text('Pay ${_price(_quote)} USD')),
      ],
      for (final d in _legacy) ListTile(title: Text('Top-up #${d['intent_id']}'), subtitle: Text('${d['status']}')),
      OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Refresh history')),
      const Text('Projected data is not delivered data. Only an explicitly approved draft may be paid.'),
    ]),
  );
}
