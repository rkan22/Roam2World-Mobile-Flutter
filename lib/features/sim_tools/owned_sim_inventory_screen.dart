import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';

class OwnedSimInventoryScreen extends StatefulWidget {
  const OwnedSimInventoryScreen({super.key});
  @override
  State<OwnedSimInventoryScreen> createState() => _OwnedSimInventoryScreenState();
}

class _OwnedSimInventoryScreenState extends State<OwnedSimInventoryScreen> {
  final _api = ApiClient();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _counts = {};
  String _provider = '', _status = '';
  bool _loading = true, _hasMore = false;
  String? _error;
  int _page = 1, _generation = 0;
  bool _canTransfer = false, _transferring = false;
  final _selected = <String, String>{};
  static const _base = '/api/v1/inventory/items/';
  static const _providers = {
    '': 'All operators', 'tsim': 'Pluscell', 'worldmove': 'Orange / KPN',
    'llamaya': 'Llamaya', 'tiekom': 'MasOrange', 'cxtravel': 'Travel SIM',
    'tgt': 'Orange Balkans', 'airhub': 'Vodafone', 'flexnet': 'Masmovil',
  };
  @override
  void initState() { super.initState(); _load(); _loadRole(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _loadRole() async {
    try {
      final profile = await TokenStorage().readProfile();
      if (mounted) setState(() => _canTransfer =
          const ['admin', 'reseller', 'superadmin', 'super_admin'].contains(profile?['role']?.toString().toLowerCase()));
    } catch (_) {
      // Server authorization remains mandatory.
    }
  }

  Future<void> _transfer() async {
    if (!_canTransfer || _transferring || _loading || _selected.isEmpty) return;
    final iccids = _selected.keys.toList(growable: false);
    setState(() => _transferring = true);
    try {
      final response = await _api.get<Map<String, dynamic>>('${_base}transfer-recipients/',
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      if (response['success'] != true || response['recipients'] is! List) {
        throw const FormatException('Recipients unavailable.');
      }
      final recipients = (response['recipients'] as List).whereType<Map>()
        .where((row) => row['user_id'] is int && (row['user_id'] as int) > 0 &&
          const ['reseller', 'dealer'].contains(row['role'])).toList();
      if (!mounted) return;
      final recipient = await showDialog<Map>(context: context, builder: (ctx) => SimpleDialog(
        title: const Text('Select stock recipient'),
        children: [
          if (recipients.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No eligible recipients')),
          for (final row in recipients) SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, row),
            child: Text('${row['name']} · ${row['role']}')),
        ],
      ));
      if (!mounted || recipient == null) return;
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Confirm stock transfer'),
        content: Text('Transfer ${iccids.length} SIM(s) to ${recipient['name']}? Ownership changes. No payment or supplier operation.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Transfer')),
        ],
      ));
      if (!mounted || confirmed != true) return;
      final result = await _api.post<Map<String, dynamic>>('${_base}transfer-stock/',
        data: {'iccids': iccids, 'recipient_user_id': recipient['user_id']},
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      if (result['success'] != true || result['transferred'] != iccids.length ||
          result['recipient_user_id'] != recipient['user_id'] ||
          result['supplier_calls'] != 0 || result['wallet_debits'] != 0) {
        throw const FormatException('Transfer response not verified.');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stock transferred.')));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Transfer not confirmed. Refresh ownership before attempting another transfer.')));
    } finally {
      if (mounted) {
        _selected.clear();
        await _load();
        if (mounted) setState(() => _transferring = false);
      }
    }
  }

  Future<void> _load({bool more = false}) async {
    if (more && (_loading || !_hasMore)) return;
    final generation = ++_generation;
    final page = more ? _page + 1 : 1;
    final query = <String, dynamic>{
      if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
      if (_provider.isNotEmpty) 'provider': _provider,
      if (_status.isNotEmpty) 'status': _status,
    };
    setState(() { _loading = true; _error = null; if (!more) { _items = []; _hasMore = false; _counts = {}; _selected.clear(); } });
    try {
      final result = await _api.get<Map<String, dynamic>>(_base,
        queryParameters: {...query, 'page': page},
        parser: (raw) {
          if (raw is List) return {'results': raw, 'next': null};
          if (raw is! Map || raw['results'] is! List) throw const FormatException('Inventory unavailable');
          return Map<String, dynamic>.from(raw);
        });
      final counts = more ? _counts : await _api.get<Map<String, dynamic>>('${_base}dashboard/',
        queryParameters: query,
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      final rows = (result['results'] as List).whereType<Map>().map((row) {
        // Retain only displayed stock attributes; never expose metadata or secrets.
        return <String, dynamic>{for (final key in ['id','provider','iccid','status','client_name',
          'batch_code','warehouse','expires_at','activated_at','assigned_at','client']) key: row[key],
          'sim_type': row['metadata'] is Map ? row['metadata']['sim_type'] : null};
      }).toList();
      if (!mounted || generation != _generation) return;
      setState(() {
        final byId = <dynamic, Map<String, dynamic>>{
          for (final row in [..._items, ...rows]) if (row['id'] != null) row['id']: row,
        };
        _items = byId.values.toList();
        _counts = counts; _page = page; _hasMore = result['next'] != null;
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _error = 'Inventory could not be loaded.');
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  Widget _card(Map<String, dynamic> item) {
    final iccid = (item['iccid'] ?? '').toString();
    final type = item['sim_type'];
    final provider = (item['provider'] ?? '').toString();
    final expiry = DateTime.tryParse((item['expires_at'] ?? '').toString());
    final eligible = _canTransfer && type == 'physical' &&
        item['status'] == 'available' && item['client'] == null &&
        item['assigned_at'] == null && item['activated_at'] == null && item['expires_at'] == null &&
        const ['tsim', 'tiekom', 'cxtravel'].contains(provider) &&
        RegExp(r'^[0-9]{19,20}
      title: Text(_providers[provider] ?? 'SIM inventory'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText(iccid.isEmpty ? 'ICCID unavailable' : iccid),
        Text('Stock status: ${item['status'] ?? 'Unknown'}'),
        if (type == 'esim' || type == 'physical') Text(type == 'esim' ? 'eSIM' : 'Physical SIM'),
        if ((item['client_name'] ?? '').toString().isNotEmpty) Text('Customer: ${item['client_name']}'),
        if ((item['batch_code'] ?? '').toString().isNotEmpty) Text('Batch: ${item['batch_code']}'),
        if (expiry != null) Text('Recorded expiry: ${expiry.toLocal().toIso8601String().substring(0,10)}'),
        const Text('Stock record · live usage not verified'),
      ]),
      trailing: iccid.isEmpty ? null : IconButton(icon: const Icon(Icons.copy), tooltip: 'Copy ICCID',
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: iccid));
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ICCID copied')));
        }),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My SIM Inventory'), actions: [
      IconButton(onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh)),
    ]),
    body: RefreshIndicator(onRefresh: () => _load(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final key in ['total','available','assigned','activated'])
            Chip(label: Text('${key[0].toUpperCase()}${key.substring(1)}: ${_counts[key] ?? '—'}')),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _search, onSubmitted: (_) => _load(),
          decoration: InputDecoration(labelText: 'Search ICCID, customer or batch',
            suffixIcon: IconButton(onPressed: () => _load(), icon: const Icon(Icons.search)))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _provider,
          decoration: const InputDecoration(labelText: 'Operator'),
          items: _providers.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
          onChanged: (value) { setState(() => _provider = value ?? ''); _load(); }),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _status,
          decoration: const InputDecoration(labelText: 'Stock status'),
          items: const ['', 'available','reserved','assigned','activated','suspended','expired','lost']
            .map((s) => DropdownMenuItem(value: s, child: Text(s.isEmpty ? 'All statuses' : s))).toList(),
          onChanged: (value) { setState(() => _status = value ?? ''); _load(); }),
        if (_canTransfer) FilledButton.icon(onPressed: _transferring || _loading || _selected.isEmpty ? null : _transfer,
          icon: const Icon(Icons.swap_horiz), label: Text('Transfer selected (${_selected.length})')),
        if (_loading || _transferring) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (!_loading && _error == null && _items.isEmpty) const Padding(
          padding: EdgeInsets.all(20), child: Text('No inventory found')),
        ..._items.map(_card),
        if (_hasMore) OutlinedButton(onPressed: _loading ? null : () => _load(more: true),
          child: const Text('Load more')),
      ],
    )),
  );
}
).hasMatch(iccid);
    return Card(child: ListTile(
      leading: eligible ? Checkbox(value: _selected.containsKey(iccid),
        onChanged: _transferring || _loading ? null : (checked) {
          if (checked == true && (_selected.length >= 1000 ||
              (_selected.isNotEmpty && _selected.values.first != provider))) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Select up to 1,000 cards from one operator.')));
            return;
          }
          setState(() {
            if (checked == true) { _selected[iccid] = provider; }
            else { _selected.remove(iccid); }
          });
        }) : Icon(type == 'esim' ? Icons.qr_code : Icons.sim_card_outlined),
      title: Text(_providers[provider] ?? 'SIM inventory'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText(iccid.isEmpty ? 'ICCID unavailable' : iccid),
        Text('Stock status: ${item['status'] ?? 'Unknown'}'),
        if (type == 'esim' || type == 'physical') Text(type == 'esim' ? 'eSIM' : 'Physical SIM'),
        if ((item['client_name'] ?? '').toString().isNotEmpty) Text('Customer: ${item['client_name']}'),
        if ((item['batch_code'] ?? '').toString().isNotEmpty) Text('Batch: ${item['batch_code']}'),
        if (expiry != null) Text('Recorded expiry: ${expiry.toLocal().toIso8601String().substring(0,10)}'),
        const Text('Stock record · live usage not verified'),
      ]),
      trailing: iccid.isEmpty ? null : IconButton(icon: const Icon(Icons.copy), tooltip: 'Copy ICCID',
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: iccid));
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ICCID copied')));
        }),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My SIM Inventory'), actions: [
      IconButton(onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh)),
    ]),
    body: RefreshIndicator(onRefresh: () => _load(), child: ListView(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final key in ['total','available','assigned','activated'])
            Chip(label: Text('${key[0].toUpperCase()}${key.substring(1)}: ${_counts[key] ?? '—'}')),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _search, onSubmitted: (_) => _load(),
          decoration: InputDecoration(labelText: 'Search ICCID, customer or batch',
            suffixIcon: IconButton(onPressed: () => _load(), icon: const Icon(Icons.search)))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _provider,
          decoration: const InputDecoration(labelText: 'Operator'),
          items: _providers.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
          onChanged: (value) { setState(() => _provider = value ?? ''); _load(); }),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _status,
          decoration: const InputDecoration(labelText: 'Stock status'),
          items: const ['', 'available','reserved','assigned','activated','suspended','expired','lost']
            .map((s) => DropdownMenuItem(value: s, child: Text(s.isEmpty ? 'All statuses' : s))).toList(),
          onChanged: (value) { setState(() => _status = value ?? ''); _load(); }),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (!_loading && _error == null && _items.isEmpty) const Padding(
          padding: EdgeInsets.all(20), child: Text('No inventory found')),
        ..._items.map(_card),
        if (_hasMore) OutlinedButton(onPressed: _loading ? null : () => _load(more: true),
          child: const Text('Load more')),
      ],
    )),
  );
}
