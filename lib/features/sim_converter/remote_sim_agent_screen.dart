import 'package:flutter/material.dart';
import '../esims/esim_catalog.dart';
import '../esims/esims_repository.dart';
import 'sim_agent_repository.dart';
import 'sim_agent_credits_screen.dart';

class RemoteSimAgentScreen extends StatefulWidget {
  const RemoteSimAgentScreen({super.key});

  @override
  State<RemoteSimAgentScreen> createState() => _RemoteSimAgentScreenState();
}

class _RemoteSimAgentScreenState extends State<RemoteSimAgentScreen> {
  final _repo = SimAgentRepository();
  final _esims = EsimsRepository();
  List<Map<String, dynamic>> _devices = [], _jobs = [];
  List<MobileEsim> _profiles = [];
  Map<String, dynamic> _credits = {}, _stats = {};
  String? _device;
  int? _profile;
  String _status = 'all';
  int _page = 0;
  bool _loading = true, _busy = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait<Object>([
        _repo.devices(), _repo.jobs(), _repo.credits(), _repo.statistics(), _esims.fetchEsims(),
      ]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _devices = (results[0] as List<Map<String, dynamic>>).where((d) =>
            d['is_active'] == true && '${d['device_id'] ?? ''}'.isNotEmpty).toList();
        _jobs = results[1] as List<Map<String, dynamic>>;
        _credits = results[2] as Map<String, dynamic>;
        _stats = results[3] as Map<String, dynamic>;
        _profiles = (results[4] as EsimCatalog).esims.where((e) =>
            e.id > 0 && !e.physical && e.activationCode.trim().isNotEmpty).toList();
        if (!_devices.any((d) => d['device_id'] == _device)) _device = null;
        if (!_profiles.any((e) => e.id == _profile)) _profile = null;
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _error = 'SIM Agent workspace unavailable. Refresh before submitting a request.');
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  bool get _ready => !_loading && !_busy && _error == null;
  bool get _canQueue => _ready && _device != null && _profile != null &&
      SimAgentRepository.canQueue(_credits) &&
      !SimAgentRepository.pendingForEsim(_jobs, _profile!);

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(title), content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
        ],
      )) == true;

  void _notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _queue() async {
    if (!_canQueue) return;
    final device = _device!;
    final profile = _profile!;
    final fee = _money(_credits['provisioning_fee']);
    if (!await _confirm('Queue physical SIM provisioning?', 'eSIM #$profile will be sent for local approval. EUR $fee is reserved and charged only after a successful write.')) return;
    if (!mounted || !_canQueue || _device != device || _profile != profile) return;
    setState(() => _busy = true);
    try {
      final result = await _repo.queue(device, profile);
      if (result['status'] != 'queued' || '${result['job_id'] ?? ''}'.isEmpty) throw const FormatException();
      if (mounted) setState(() => _profile = null);
      _notice('Request queued. Local card-reader approval required.');
    } catch (_) {
      _notice('Request outcome uncertain. Check history before trying again.');
      if (mounted) setState(() => _profile = null);
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _cancel(Map<String, dynamic> job) async {
    final id = '${job['job_id'] ?? ''}';
    if (!_ready || id.isEmpty || job['status'] != 'queued') return;
    if (!await _confirm('Cancel queued request?', 'The request will be cancelled only if it is still queued on the server.')) return;
    if (!mounted || !_ready) return;
    setState(() => _busy = true);
    try {
      await _repo.cancel(id);
      _notice('Cancellation accepted.');
    } catch (_) {
      _notice('Cancellation not confirmed. Check current job status.');
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  String _money(dynamic value) => SimAgentRepository.euro(value)?.toStringAsFixed(2) ?? '—';
  String _ending(dynamic value) {
    final text = '${value ?? ''}';
    return text.length > 6 ? text.substring(text.length - 6) : text;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _jobs.where((j) => _status == 'all' || j['status'] == _status).toList();
    final pages = filtered.isEmpty ? 1 : (filtered.length / 10).ceil();
    final page = _page >= pages ? pages - 1 : _page;
    return Scaffold(
      appBar: AppBar(title: const Text('Remote SIM Agent'), actions: [
        IconButton(onPressed: _busy || _loading ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Physical eUICC provisioning requires approval on the connected shop computer.'),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (!_loading && _error == null) ...[
          Text('Attempts: ${_stats['total'] ?? '—'} · Success: ${_stats['success_rate'] ?? '—'}% · Failed: ${_stats['failed'] ?? '—'} · Today: ${_stats['today'] ?? '—'}'),
          const SizedBox(height: 12),
          Text('Agent Credits: EUR ${_money(_credits['available_balance'])} available'),
          Text('Reserved: EUR ${_money(_credits['reserved_balance'])} · Fee: EUR ${_money(_credits['provisioning_fee'])}'),
          OutlinedButton.icon(onPressed: _ready ? () async {
            await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const SimAgentCreditsScreen()));
            if (mounted) await _load();
          } : null, icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('Credits & requests')),
          const SizedBox(height: 12),
          if (_devices.isEmpty) const Text('No registered active card reader. Connect the desktop SIM Agent first.'),
          DropdownButton<String>(
            isExpanded: true, value: _device, hint: const Text('Select card reader'),
            items: [for (final d in _devices) DropdownMenuItem(value: '${d['device_id']}', child: Text('${d['label'] ?? 'Card reader'} · EID …${_ending(d['eid'])}', overflow: TextOverflow.ellipsis))],
            onChanged: _ready ? (value) => setState(() => _device = value) : null,
          ),
          DropdownButton<int>(
            isExpanded: true, value: _profile, hint: const Text('Select eSIM profile'),
            items: [for (final e in _profiles) DropdownMenuItem(value: e.id, child: Text('#${e.id} · ${e.packageName}', overflow: TextOverflow.ellipsis))],
            onChanged: _ready ? (value) => setState(() => _profile = value) : null,
          ),
          if (_profiles.isEmpty) const Text('No eligible eSIM in the loaded inventory.'),
          if (_profile != null && SimAgentRepository.pendingForEsim(_jobs, _profile!))
            const Text('This eSIM already has a pending request.'),
          FilledButton(onPressed: _canQueue ? _queue : null, child: const Text('Queue for local approval')),
          const SizedBox(height: 16),
          const Text('Recent Agent Credit activity'),
          if (_credits['ledger'] is List)
            for (final entry in (_credits['ledger'] as List).whereType<Map>())
              ListTile(dense: true, title: Text('${entry['entry_type'] ?? 'Activity'}'), trailing: Text('EUR ${entry['amount'] ?? '—'}')),
          const SizedBox(height: 16),
          const Text('Operation history'),
          DropdownButton<String>(value: _status, items: [
            for (final status in ['all','queued','claimed','succeeded','failed','cancelled','expired'])
              DropdownMenuItem(value: status, child: Text(status)),
          ], onChanged: (value) => setState(() { _status = value ?? 'all'; _page = 0; })),
          for (final job in filtered.skip(page * 10).take(10))
            ListTile(title: Text('${job['package_name'] ?? 'eSIM'} · #${job['esim_id'] ?? ''}'),
              subtitle: Text('${job['status'] ?? 'unknown'} · ${job['device_label'] ?? 'Card reader'}\n${job['requested_at'] ?? ''}'),
              trailing: job['status'] == 'queued' ? TextButton(onPressed: _ready ? () => _cancel(job) : null, child: const Text('Cancel')) : null),
          if (filtered.isEmpty) const Text('No matching remote jobs.'),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            TextButton(onPressed: page > 0 ? () => setState(() => _page = page - 1) : null, child: const Text('Previous')),
            Text('${page + 1} / $pages'),
            TextButton(onPressed: page + 1 < pages ? () => setState(() => _page = page + 1) : null, child: const Text('Next')),
          ]),
        ],
      ]),
    );
  }
}
