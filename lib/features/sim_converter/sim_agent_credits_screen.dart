import 'package:flutter/material.dart';
import '../admin/admin_partners_data.dart';
import '../admin/admin_partners_repository.dart';
import '../auth/auth_repository.dart';
import 'sim_agent_repository.dart';

class SimAgentCreditsScreen extends StatefulWidget {
  const SimAgentCreditsScreen({super.key});

  @override
  State<SimAgentCreditsScreen> createState() => _SimAgentCreditsScreenState();
}

class _SimAgentCreditsScreenState extends State<SimAgentCreditsScreen> {
  final _repo = SimAgentRepository();
  final _amount = TextEditingController();
  Map<String, dynamic> _credit = {};
  List<Map<String, dynamic>> _requests = [];
  List<AdminPartnerItem> _dealers = [];
  String _role = '', _email = '';
  int? _dealer;
  int _quantity = 10, _page = 0;
  bool _loading = true, _busy = false, _uncertain = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      final profile = await AuthRepository().readStoredProfile();
      final role = profile?.role.toLowerCase() ?? '';
      if (!const ['admin', 'reseller', 'dealer'].contains(role)) throw StateError('Business account required');
      final results = await Future.wait<Object>([
        _repo.credits(), _repo.creditRequests(),
        if (role == 'reseller') AdminPartnersRepository().fetchDealers(),
      ]);
      if (!mounted) return;
      setState(() {
        _role = role;
        _email = profile?.email.toLowerCase() ?? '';
        _credit = results[0] as Map<String, dynamic>;
        _requests = results[1] as List<Map<String, dynamic>>;
        _dealers = role == 'reseller'
            ? (results[2] as AdminPartnerList).items.where((d) => d.id > 0 && d.isActive && !d.isSuspended).toList()
            : [];
        if (!_dealers.any((d) => d.id == _dealer)) _dealer = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Credit workspace unavailable. Refresh to retry.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _ready => !_loading && !_busy && !_uncertain && _error == null;
  bool get _pending => _requests.any((r) => r['status'] == 'pending' &&
      '${r['owner_email'] ?? ''}'.toLowerCase() == _email);
  String _money(dynamic value) => SimAgentRepository.euro(value)?.toStringAsFixed(2) ?? '—';

  Future<void> _mutate(String title, String message, Future<void> Function() action) async {
    if (!_ready) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(title), content: Text(message), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
      ],
    ));
    if (!mounted || confirmed != true || !_ready) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Server confirmed the operation.')));
    } catch (_) {
      if (mounted) setState(() => _uncertain = true);
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _request() async {
    final quantity = _quantity;
    await _mutate('Request Agent Credits', 'Request $quantity credits (EUR $quantity). Credits are added only after payment review.', () async {
      final row = await _repo.requestCredits(quantity);
      if ('${row['request_id'] ?? ''}'.isEmpty || row['status'] != 'pending') throw const FormatException();
    });
  }

  Future<void> _transfer() async {
    final dealer = _dealer;
    final amount = _amount.text.trim();
    if (dealer == null || !SimAgentRepository.canTransfer(_credit, amount)) return;
    final target = _dealers.firstWhere((d) => d.id == dealer);
    await _mutate('Transfer Agent Credits', 'Transfer EUR $amount from your available Agent Credits to ${target.companyName} (${target.email})?', () async {
      final result = await _repo.transferCredits(dealer, amount);
      if ('${result['dealer_id']}' != '$dealer' || result['entry_id'] == null) throw const FormatException();
      if (mounted) { _amount.clear(); setState(() => _dealer = null); }
    });
  }

  Future<void> _review(Map<String, dynamic> row, bool approve) async {
    final id = '${row['request_id'] ?? ''}';
    if (id.isEmpty || row['can_review'] != true || row['status'] != 'pending') return;
    await _mutate(approve ? 'Confirm payment received' : 'Reject request',
        approve ? 'Confirm that payment of EUR ${row['credits']} from ${row['owner_email']} has been received. Approving funds the requested Agent Credits.' : 'Reject this pending request?', () async {
      final result = await _repo.reviewCredit(id, approve: approve);
      if (result['request_id'] != id || result['status'] != (approve ? 'approved' : 'rejected')) throw const FormatException();
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = _requests.isEmpty ? 1 : (_requests.length / 10).ceil();
    final page = _page >= pages ? pages - 1 : _page;
    return Scaffold(
      appBar: AppBar(title: const Text('SIM Agent Credits'), actions: [
        IconButton(onPressed: _busy || _loading ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (_uncertain) ...[
          const Text('Operation not confirmed. Review current requests, balances and ledger before submitting again.'),
          OutlinedButton(onPressed: _loading || _busy || _error != null ? null : () => setState(() { _uncertain = false; _dealer = null; _amount.clear(); }), child: const Text('I reviewed the server records')),
        ],
        if (!_loading && _error == null) ...[
          Text('Available: EUR ${_money(_credit['available_balance'])}'),
          Text('Reserved: EUR ${_money(_credit['reserved_balance'])}'),
          const SizedBox(height: 16),
          if (const ['reseller', 'dealer'].contains(_role)) ...[
            const Text('Request credits'),
            DropdownButton<int>(value: _quantity, items: [
              for (final quantity in [10,25,50,100]) DropdownMenuItem(value: quantity, child: Text('$quantity credits · EUR $quantity')),
            ], onChanged: _ready ? (value) => setState(() => _quantity = value ?? 10) : null),
            FilledButton(onPressed: _ready && !_pending ? _request : null, child: Text(_pending ? 'Request already pending' : 'Request credits')),
          ],
          if (_role == 'reseller') ...[
            const SizedBox(height: 16),
            const Text('Transfer available Agent Credits to dealer'),
            DropdownButton<int>(isExpanded: true, value: _dealer, hint: const Text('Select dealer'), items: [
              for (final d in _dealers) DropdownMenuItem(value: d.id, child: Text(d.companyName, overflow: TextOverflow.ellipsis)),
            ], onChanged: _ready ? (value) => setState(() => _dealer = value) : null),
            TextField(controller: _amount, enabled: _ready, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'EUR amount'), onChanged: (_) => setState(() {})),
            FilledButton(onPressed: _ready && _dealer != null && SimAgentRepository.canTransfer(_credit, _amount.text.trim()) ? _transfer : null, child: const Text('Transfer credits')),
          ],
          const SizedBox(height: 16),
          const Text('Credit requests'),
          if (_requests.isEmpty) const Text('No credit requests.'),
          for (final row in _requests.skip(page * 10).take(10)) ...[
            ListTile(title: Text('${row['owner_company_name'] ?? row['owner_email'] ?? ''}'),
              subtitle: Text('${row['owner_email'] ?? ''} · ${row['status'] ?? ''}'),
              trailing: Text('EUR ${row['credits'] ?? '—'}')),
            if (row['can_review'] == true && row['status'] == 'pending')
              Wrap(spacing: 8, children: [
                OutlinedButton(onPressed: _ready ? () => _review(row, false) : null, child: const Text('Reject')),
                FilledButton(onPressed: _ready ? () => _review(row, true) : null, child: const Text('Approve payment')),
              ]),
          ],
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            TextButton(onPressed: page > 0 ? () => setState(() => _page = page - 1) : null, child: const Text('Previous')),
            Text('${page + 1} / $pages'),
            TextButton(onPressed: page + 1 < pages ? () => setState(() => _page = page + 1) : null, child: const Text('Next')),
          ]),
          const Text('Recent Agent Credit activity'),
          if (_credit['ledger'] is List)
            for (final row in (_credit['ledger'] as List).whereType<Map>())
              ListTile(dense: true, title: Text('${row['entry_type'] ?? ''}'), subtitle: Text('${row['created_at'] ?? ''}'), trailing: Text('EUR ${row['amount'] ?? '—'}')),
        ],
      ]),
    );
  }
}
