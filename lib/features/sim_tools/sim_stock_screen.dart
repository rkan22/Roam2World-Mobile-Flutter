import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';

class SimStockScreen extends StatefulWidget {
  const SimStockScreen({super.key});

  @override
  State<SimStockScreen> createState() => _SimStockScreenState();
}

class _SimStockScreenState extends State<SimStockScreen> {
  final _api = ApiClient();
  final _search = TextEditingController();
  static const _base = '/api/v1/inventory/items/';
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _summary = {};
  String _provider = '';
  String _status = '';
  String? _error;
  bool _busy = false;
  int _page = 1;
  bool _hasNext = false;
  String _role = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Map<String, dynamic> _map(dynamic value) =>
      Map<String, dynamic>.from(value as Map);

  List<Map<String, dynamic>> _rows(dynamic value) {
    final raw = value is Map ? value['results'] : value;
    if (raw is! List) throw StateError('Invalid inventory response');
    return raw.whereType<Map>().map(_map).toList();
  }

  Future<void> _load({int page = 1}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final profile = await TokenStorage().readProfile();
      final summary = await _api.get<Map<String, dynamic>>(
        '${_base}dashboard/', parser: _map);
      final result = await _api.get<dynamic>(_base,
        queryParameters: {
          'page': page,
          if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
          if (_provider.isNotEmpty) 'provider': _provider,
          if (_status.isNotEmpty) 'status': _status,
        }, parser: (value) => value);
      final rows = _rows(result);
      if (!mounted) return;
      setState(() {
        _role = '${profile?['role'] ?? ''}';
        _summary = summary;
        _items = rows;
        _page = page;
        _hasNext = result is Map && result['next'] != null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Stock could not be loaded.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showDetails(Map<String, dynamic> item) async {
    final id = int.tryParse('${item['id']}');
    if (id == null || id <= 0) return;
    final iccid = '${item['iccid'] ?? ''}';
    final provider = '${item['provider'] ?? ''}';
    final available = item['status'] == 'available' || item['status'] == 'reserved';
    final allowed = !const ['tgt', 'travelroam', 'llamaya'].contains(provider);
    final action = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
          Text('SIM details', style: Theme.of(context).textTheme.titleLarge),
          ListTile(title: const Text('ICCID'), subtitle: SelectableText(iccid)),
          ListTile(title: const Text('Status'), subtitle: Text('${item['status'] ?? ''}')),
          if (available && allowed)
            ListTile(title: const Text('Assign customer'), trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, 'assign')),
          if (provider == 'tsim')
            ListTile(title: const Text('Check OTA status'), trailing: const Icon(Icons.sync),
              onTap: () => Navigator.pop(context, 'ota')),
        ]),
      ));
    if (!mounted || action == null) return;
    if (action == 'assign') {
      final client = await _askId('Assign SIM', 'Registered customer ID');
      if (client == null || !mounted) return;
      await _mutate(() async {
        final result = await _api.post<Map<String, dynamic>>(
          '$_base$id/assign/', data: {'client_id': client}, parser: _map);
        if (result['status'] != 'assigned') throw StateError('Not confirmed');
      }, 'SIM assigned');
    } else if (action == 'ota') {
      try {
        final result = await _api.get<Map<String, dynamic>>(
          '$_base$id/tsim-ota-status/', parser: _map);
        if (!mounted) return;
        await showDialog<void>(context: context, builder: (context) => AlertDialog(
          title: const Text('OTA status'),
          content: Text(result['success'] == true
              ? 'Supplier lookup returned successfully. Status: ${result['supplier_lookup_state'] ?? 'Not reported'}'
              : 'Supplier status unavailable.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ));
      } catch (_) {
        if (mounted) _notice('OTA lookup unavailable.');
      }
    }
  }

  Future<int?> _askId(String title, String label) async {
    String value = '';
    return showDialog<int>(context: context, builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(keyboardType: TextInputType.number, decoration: InputDecoration(labelText: label),
        onChanged: (text) => value = text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          final id = int.tryParse(value.trim());
          if (id != null && id > 0) Navigator.pop(context, id);
        }, child: const Text('Confirm')),
      ],
    ));
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _mutate(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _notice(success);
    } catch (_) {
      if (mounted) _notice('Operation not confirmed. Refresh stock before trying again.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _load();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SIM Stock'), actions: [
        IconButton(onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Row(children: [
            for (final field in const [('Total', 'total'), ('Available', 'available'), ('Assigned', 'assigned')])
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                Text(field.$1),
                Text('${_summary[field.$2] ?? '—'}', style: Theme.of(context).textTheme.titleLarge),
              ])))),
          ]),
          TextField(controller: _search, enabled: !_busy,
            decoration: InputDecoration(labelText: 'ICCID, customer or barcode', suffixIcon:
              IconButton(onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.search))),
            onSubmitted: (_) => _load()),
          Row(children: [
            Expanded(child: DropdownButton<String>(isExpanded: true, value: _provider,
              items: const [
                DropdownMenuItem(value: '', child: Text('All providers')),
                DropdownMenuItem(value: 'tsim', child: Text('Pluscell')),
                DropdownMenuItem(value: 'worldmove', child: Text('KPN / Turkcell')),
                DropdownMenuItem(value: 'tiekom', child: Text('MasOrange')),
                DropdownMenuItem(value: 'llamaya', child: Text('Llamaya')),
                DropdownMenuItem(value: 'cxtravel', child: Text('Travel SIM')),
              ], onChanged: _busy ? null : (v) { setState(() => _provider = v ?? ''); _load(); })),
            const SizedBox(width: 12),
            Expanded(child: DropdownButton<String>(isExpanded: true, value: _status,
              items: const [
                DropdownMenuItem(value: '', child: Text('All statuses')),
                DropdownMenuItem(value: 'available', child: Text('Available')),
                DropdownMenuItem(value: 'reserved', child: Text('Reserved')),
                DropdownMenuItem(value: 'assigned', child: Text('Assigned')),
                DropdownMenuItem(value: 'activated', child: Text('Activated')),
              ], onChanged: _busy ? null : (v) { setState(() => _status = v ?? ''); _load(); })),
          ]),
          if (_role == 'reseller') const Text('Your dealer stock transfers are subject to server eligibility.'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text(_error!),
        ])),
        Expanded(child: ListView.separated(
          itemCount: _items.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final item = _items[i];
            return ListTile(
              leading: const Icon(Icons.sim_card_outlined),
              title: Text('${item['iccid'] ?? 'Unknown ICCID'}'),
              subtitle: Text('${item['status'] ?? ''}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => _showDetails(item),
            );
          },
        )),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: !_busy && _page > 1 ? () => _load(page: _page - 1) : null, icon: const Icon(Icons.chevron_left)),
          Text('Page $_page'),
          IconButton(onPressed: !_busy && _hasNext ? () => _load(page: _page + 1) : null, icon: const Icon(Icons.chevron_right)),
        ]),
      ])),
    );
  }
}
