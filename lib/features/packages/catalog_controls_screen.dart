import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import 'packages_repository.dart';

class CatalogControlsScreen extends StatefulWidget {
  const CatalogControlsScreen({super.key});
  @override
  State<CatalogControlsScreen> createState() => _CatalogControlsScreenState();
}

class _CatalogControlsScreenState extends State<CatalogControlsScreen> {
  final _api = ApiClient();
  final _repository = PackagesRepository();
  final _search = TextEditingController();
  final _rules = <String, Map<String, dynamic>>{};
  final _names = <String, String>{};
  bool _loading = true, _saving = false, _editable = false, _dirty = false;
  String? _message;
  static const _own = '/api/v1/resellers/catalog-controls/';
  static const _effective = '/api/v1/catalog-governance/effective/';

  static Map<String, Map<String, dynamic>> parseRules(dynamic raw) {
    if (raw is! Map || raw['success'] != true || raw['rules'] is! List) {
      throw const FormatException('Catalog rules unavailable.');
    }
    final rules = <String, Map<String, dynamic>>{};
    for (final row in raw['rules'] as List) {
      if (row is! Map || row['package_id'] is! String ||
          (row['package_id'] as String).trim().isEmpty) {
        throw const FormatException('Invalid catalog rule.');
      }
      final id = row['package_id'] as String;
      if (rules.containsKey(id)) throw const FormatException('Duplicate catalog rule.');
      rules[id] = {'package_id': id, 'hidden': row['hidden'] == true,
        'available': row['available'] != false, 'featured': row['featured'] == true,
        'recommended': row['recommended'] == true};
    }
    return rules;
  }

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _message = null; _editable = false; });
    try {
      final profile = await TokenStorage().readProfile();
      final role = profile?['role']?.toString().toLowerCase();
      if (role != 'reseller' && role != 'dealer') throw const FormatException('Partner access required.');
      final rules = await _api.get<Map<String, Map<String, dynamic>>>(
        role == 'reseller' ? _own : _effective, parser: parseRules);
      final names = <String, String>{};
      try {
        final catalog = await _repository.fetchPackages(forceRefresh: true, forCatalogControls: true);
        for (final plan in catalog.packages) {
          if (plan.id.isNotEmpty) names[plan.id] = '${plan.name} · ${plan.displayProvider}';
        }
      } catch (_) {
        // Previously saved rules remain editable even if a catalog source is unavailable.
      }
      if (!mounted) return;
      setState(() {
        _rules..clear()..addAll(rules);
        _names..clear()..addAll(names);
        _editable = role == 'reseller'; _dirty = false;
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Catalog controls could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _rule(String id) => _rules[id] ?? {
    'package_id': id, 'hidden': false, 'available': true,
    'featured': false, 'recommended': false,
  };

  Future<void> _save() async {
    if (!_editable || !_dirty || _saving || _loading) return;
    final payload = _rules.values.map((r) => Map<String, dynamic>.from(r)).toList();
    setState(() { _saving = true; _message = null; });
    try {
      final saved = await _api.post<Map<String, Map<String, dynamic>>>(_own,
        data: {'rules': payload}, parser: parseRules);
      if (saved.length != payload.length || payload.any((r) {
        final actual = saved[r['package_id']];
        return actual == null || r.keys.any((key) => actual[key] != r[key]);
      })) throw const FormatException('Saved rules do not match.');
      _repository.invalidateCache();
      if (mounted) setState(() { _dirty = false; _message = 'Catalog controls saved.'; });
    } catch (_) {
      if (mounted) setState(() => _message = 'Save not confirmed. Reload server rules before retrying.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ids = {..._names.keys, ..._rules.keys}.where((id) =>
      '$id ${_names[id] ?? ''}'.toLowerCase().contains(_search.text.trim().toLowerCase())).toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Catalog Controls'), actions: [
        IconButton(onPressed: _loading || _saving || _dirty ? null : _load,
          icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        const Padding(padding: EdgeInsets.all(12),
          child: Text('Admin restrictions remain in force. Dealer rules are read-only.')),
        if (_loading || _saving) const LinearProgressIndicator(),
        if (_message != null) Padding(padding: const EdgeInsets.all(12), child: Text(_message!)),
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          controller: _search, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Search package', prefixIcon: Icon(Icons.search)))),
        if (_editable) FilledButton(onPressed: _dirty && !_saving ? _save : null,
          child: const Text('Save controls')),
        Expanded(child: ListView.builder(itemCount: ids.length, itemBuilder: (context, index) {
          final id = ids[index]; final rule = _rule(id);
          return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(title: Text(_names[id] ?? id), subtitle: Text(id)),
            for (final field in ['hidden', 'available', 'featured', 'recommended'])
              SwitchListTile(title: Text(field[0].toUpperCase() + field.substring(1)),
                value: rule[field] == true,
                onChanged: !_editable || _saving || _loading ? null : (value) => setState(() {
                  _rules[id] = {...rule, field: value}; _dirty = true;
                })),
          ]));
        })),
      ]),
    );
  }
}
