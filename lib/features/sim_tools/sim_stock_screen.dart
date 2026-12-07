import 'dart:convert';
import 'package:file_picker/file_picker.dart';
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

  Future<void> _transfer() async {
    if (_role != 'reseller' || _busy) return;
    try {
      final result = await _api.get<Map<String, dynamic>>(
        '${_base}transfer-recipients/', parser: _map);
      final raw = result['recipients'];
      if (raw is! List) throw StateError('Recipients unavailable');
      final recipients = raw.whereType<Map>().where((row) =>
        row['role'] == 'dealer' && int.tryParse('${row['user_id']}') != null).toList();
      if (!mounted) return;
      if (recipients.isEmpty) {
        _notice('No eligible dealers.');
        return;
      }
      int? recipient;
      String input = '';
      String? error;
      final confirmed = await showDialog<bool>(context: context, builder: (context) =>
        StatefulBuilder(builder: (context, update) => AlertDialog(
          title: const Text('Transfer SIM stock'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<int>(isExpanded: true, value: recipient,
              hint: const Text('Select dealer'),
              items: recipients.map((row) => DropdownMenuItem<int>(
                value: int.parse('${row['user_id']}'), child: Text('${row['name']}',
                  overflow: TextOverflow.ellipsis))).toList(),
              onChanged: (value) => update(() => recipient = value)),
            TextField(maxLines: 4, decoration: const InputDecoration(labelText: 'ICCIDs (one per line)'),
              onChanged: (value) => input = value),
            const Text('Transfer only unassigned stock of one eligible provider. Ownership changes immediately.'),
            if (error != null) Text(error!),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              final rows = _iccids(input);
              if (recipient == null || rows == null) {
                update(() => error = 'Select dealer and enter 1–1000 unique valid ICCIDs.');
                return;
              }
              Navigator.pop(context, true);
            }, child: const Text('Confirm transfer')),
          ],
        )));
      if (confirmed != true || !mounted) return;
      final rows = _iccids(input)!;
      await _mutate(() async {
        final result = await _api.post<Map<String, dynamic>>(
          '${_base}transfer-stock/',
          data: {'recipient_user_id': recipient, 'iccids': rows}, parser: _map);
        if (result['success'] != true || result['transferred'] != rows.length) {
          throw StateError('Transfer not confirmed');
        }
      }, '${rows.length} SIMs transferred');
    } catch (_) {
      if (mounted) _notice('Eligible transfer recipients unavailable.');
    }
  }

  List<String>? _iccids(String input) {
    final rows = input.trim().split(RegExp(r'[\s,;]+'))
      .where((value) => value.isNotEmpty).toList();
    if (rows.isEmpty || rows.length > 1000 || rows.toSet().length != rows.length ||
        rows.any((value) => !RegExp(r'^[0-9]{19,20}$').hasMatch(value))) {
      return null;
    }
    return rows;
  }

  List<Map<String, String>> _parseStockCsv(String source) {
    final lines = source.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))
      .where((line) => line.trim().isNotEmpty).toList();
    if (lines.isEmpty) throw const FormatException('Empty CSV');
    final rows = <Map<String, String>>[];
    for (var index = 0; index < lines.length; index++) {
      final fields = lines[index].split(',').map((field) {
        final value = field.trim();
        if (value.startsWith('"') && value.endsWith('"') && value.length >= 2) {
          return value.substring(1, value.length - 1);
        }
        return value;
      }).toList();
      if (index == 0 && fields.first.toLowerCase() == 'iccid') continue;
      if (fields.length > 3 || fields.any((field) => field.contains('"')) ||
          !RegExp(r'^[0-9]{19,20}$').hasMatch(fields.first)) {
        throw const FormatException('Invalid CSV row');
      }
      rows.add({'iccid': fields.first,
        if (fields.length > 1) 'barcode': fields[1],
        if (fields.length > 2) 'provider_reference': fields[2]});
    }
    if (rows.isEmpty || rows.length > 1000 ||
        rows.map((row) => row['iccid']).toSet().length != rows.length) {
      throw const FormatException('Invalid or duplicate ICCIDs');
    }
    return rows;
  }

  Future<void> _importStock() async {
    if (_busy || !const ['reseller', 'dealer'].contains(_role)) return;
    String provider = 'tsim';
    String input = '';
    List<Map<String, String>>? csvRows;
    String? csvName;
    bool picking = false;
    String batch = 'MOBILE-${DateTime.now().millisecondsSinceEpoch}';
    String? error;
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Register SIM stock'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButton<String>(isExpanded: true, value: provider,
            items: const [
              DropdownMenuItem(value: 'tsim', child: Text('Pluscell')),
              DropdownMenuItem(value: 'tiekom', child: Text('MasOrange physical')),
              DropdownMenuItem(value: 'worldmove', child: Text('KPN / Turkcell')),
            ], onChanged: (value) => update(() => provider = value ?? 'tsim')),
          TextFormField(initialValue: batch, decoration: const InputDecoration(labelText: 'Batch code'),
            onChanged: (value) => batch = value),
          OutlinedButton.icon(
            onPressed: picking ? null : () async {
              update(() { picking = true; error = null; });
              try {
                final file = await FilePicker.platform.pickFiles(
                  type: FileType.custom, allowedExtensions: ['csv'], withData: true);
                if (!context.mounted || file == null) return;
                final selected = file.files.single;
                final bytes = selected.bytes;
                if (bytes == null || bytes.length > 1024 * 1024) {
                  throw const FormatException('CSV must be at most 1 MB');
                }
                final parsed = _parseStockCsv(utf8.decode(bytes));
                update(() { csvRows = parsed; csvName = selected.name; });
              } catch (_) {
                if (context.mounted) update(() {
                  csvRows = null; csvName = null;
                  error = 'Invalid CSV. Use ICCID, optional barcode and provider reference.';
                });
              } finally {
                if (context.mounted) update(() => picking = false);
              }
            },
            icon: const Icon(Icons.upload_file), label: const Text('Choose CSV')),
          if (csvRows != null) ListTile(
            title: Text(csvName ?? 'CSV'), subtitle: Text('${csvRows!.length} ICCIDs'),
            trailing: IconButton(onPressed: picking ? null : () =>
              update(() { csvRows = null; csvName = null; }),
              icon: const Icon(Icons.close))),
          if (csvRows == null)
            TextField(maxLines: 5, decoration: const InputDecoration(labelText: 'One ICCID or multiple ICCIDs'),
              onChanged: (value) => input = value),
          const Text('Registration does not activate a SIM or enable checkout.'),
          if (error != null) Text(error!),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (picking) return;
            final rows = csvRows?.map((row) => row['iccid']!).toList() ?? _iccids(input);
            if (rows == null || batch.trim().isEmpty ||
                (provider == 'tiekom' && rows.any((row) => row.length != 19))) {
              update(() => error = 'Enter valid unique ICCIDs and a batch code.');
              return;
            }
            Navigator.pop(context, true);
          }, child: const Text('Validate')),
        ],
      )));
    if (confirmed != true || !mounted) return;
    final rows = csvRows?.map((row) => row['iccid']!).toList() ?? _iccids(input)!;
    final data = <String, dynamic>{
      'provider': provider, 'batch_code': batch.trim(),
      'items': rows.map((iccid) => {
        'iccid': iccid,
        if (csvRows != null) ...csvRows!.firstWhere((row) => row['iccid'] == iccid),
        'metadata': {
          'sim_type': 'physical', 'checkout_enabled': false,
          if (provider == 'tsim') 'ota_verification': 'pending',
        },
      }).toList(),
    };
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final preview = await _api.post<Map<String, dynamic>>(
        '${_base}bulk-import/', data: {...data, 'validate_only': true}, parser: _map);
      if (preview['errors'] is! List || (preview['errors'] as List).isNotEmpty) {
        throw StateError('Validation rejected');
      }
      if (!mounted) return;
      final save = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Confirm stock registration'),
        content: Text('Server validation returned no errors. Register ${rows.length} SIMs in batch ${batch.trim()}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Register')),
        ],
      ));
      if (save != true || !mounted) return;
      final result = await _api.post<Map<String, dynamic>>(
        '${_base}bulk-import/', data: {...data, 'validate_only': false}, parser: _map);
      final summary = result['summary'];
      if (result['errors'] is! List || (result['errors'] as List).isNotEmpty ||
          summary is! Map || summary['created'] != rows.length) {
        throw StateError('Registration not fully confirmed');
      }
      if (mounted) _notice('${rows.length} SIMs registered');
    } catch (_) {
      if (mounted) _notice('Registration not confirmed. Review stock before retrying.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _load();
      }
    }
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
          Wrap(spacing: 8, children: [
            if (const ['reseller', 'dealer'].contains(_role))
              OutlinedButton.icon(onPressed: _busy ? null : _importStock,
                icon: const Icon(Icons.add), label: const Text('Register SIMs')),
            if (_role == 'reseller')
              OutlinedButton.icon(onPressed: _busy ? null : _transfer,
                icon: const Icon(Icons.swap_horiz), label: const Text('Transfer stock')),
          ]),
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
