import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import '../../design_system/components/b2b_sim_icon.dart';
import '../../design_system/components/b2b_surface.dart';
import 'sim_stock_repository.dart';

class SimStockScreen extends StatefulWidget {
  const SimStockScreen({super.key});

  @override
  State<SimStockScreen> createState() => _SimStockScreenState();
}

class _SimStockScreenState extends State<SimStockScreen> {
  final _repository = SimStockRepository();
  final _revision = AuthState.instance.sessionRevision;

  SimStockSnapshot? _snapshot;
  bool _loading = false;
  bool _error = false;

  String _provider = 'All';
  String _status = 'All';
  String _search = '';

  bool get _valid =>
      mounted &&
      AuthState.instance.isAuthenticated &&
      AuthState.instance.sessionRevision == _revision;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_sessionChanged);
    _load();
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() => _snapshot = null);
    }
  }

  Future<void> _load() async {
    if (!_valid || _loading) return;

    setState(() {
      _loading = true;
      _error = false;
      _snapshot = null;
      _provider = 'All';
      _status = 'All';
    });

    try {
      final result = await _repository.fetch();

      if (!_valid) return;

      setState(() => _snapshot = result);
    } catch (_) {
      if (_valid) {
        setState(() => _error = true);
      }
    } finally {
      if (_valid) {
        setState(() => _loading = false);
      }
    }
  }

  String _brand(String provider) {
    return switch (provider.toLowerCase()) {
      'tsim' => 'Pluscell',
      'activationsim' => 'Llamaya',
      'tiekom' => 'MasOrange',
      'worldmove' => 'Worldmove SIM',
      'cxtravel' => 'CXTravel',
      _ => provider,
    };
  }

  Widget _metric(String name, int number) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Text(
                '$number',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF03A9F4),
                ),
              ),
              Text(name),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final items = _snapshot?.items ?? const <SimStockItem>[];

    final filtered = items
        .where(
          (item) =>
              (_provider == 'All' || item.provider == _provider) &&
              (_status == 'All' || item.status == _status) &&
              item.iccid.contains(_search),
        )
        .toList();

    final providers = {'All', ...items.map((item) => item.provider)};

    return Scaffold(
      appBar: AppBar(
        title: const Text('SIM Stock'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading) const LinearProgressIndicator(),

          if (_error) const Text('SIM stock unavailable.'),

          if (_snapshot != null) ...[
            Row(
              children: [
                _metric('Total loaded', items.length),
                _metric(
                  'Available',
                  items
                      .where(
                        (item) =>
                            item.status == 'available' && item.clientId == null,
                      )
                      .length,
                ),
                _metric(
                  'Assigned',
                  items.where((item) => item.clientId != null).length,
                ),
              ],
            ),

            if (_snapshot!.truncated)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Showing up to 500 stock records.'),
              ),

            const SizedBox(height: 12),

            TextField(
              decoration: const InputDecoration(
                labelText: 'Search ICCID',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() {
                _search = value.trim();
              }),
            ),

            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              key: ValueKey('provider-$_provider'),
              initialValue: _provider,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Operator'),
              items: [
                for (final provider in providers)
                  DropdownMenuItem(
                    value: provider,
                    child: Text(_brand(provider)),
                  ),
              ],
              onChanged: (value) => setState(() {
                _provider = value ?? 'All';
              }),
            ),

            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              key: ValueKey('status-$_status'),
              initialValue: _status,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                for (final status in [
                  'All',
                  'available',
                  'reserved',
                  'assigned',
                  'activated',
                  'expired',
                  'suspended',
                  'lost',
                ])
                  DropdownMenuItem(value: status, child: Text(status)),
              ],
              onChanged: (value) => setState(() {
                _status = value ?? 'All';
              }),
            ),

            const SizedBox(height: 16),

            Text('${filtered.length} SIM cards'),

            for (final item in filtered)
              B2BSurface(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const B2BSimIcon(physical: true),
                  title: Text(
                    item.iccid,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${_brand(item.provider)}'
                    ' • ${item.status}',
                  ),
                  trailing: item.clientId == null
                      ? null
                      : Text('#${item.clientId}'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
