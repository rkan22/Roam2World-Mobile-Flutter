import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'esims_repository.dart';
import 'esim_catalog.dart';
import '../orders/orders_repository.dart';
import '../orders/order_history.dart';

class ActivationQueueScreen extends StatefulWidget {
  const ActivationQueueScreen({super.key});
  @override
  State<ActivationQueueScreen> createState() => _ActivationQueueScreenState();
}

class _ActivationQueueScreenState extends State<ActivationQueueScreen> {
  final _esims = EsimsRepository();
  final _orders = OrdersRepository();
  final _search = TextEditingController();
  List<MobileEsim> _lines = [];
  List<MobileOrderSummary> _pending = [];
  bool _loading = true, _partial = false;
  int _generation = 0;
  String _mode = 'pending';
  static const _waiting = {'pending','processing','provisioned','provisioning','issued','inactive','not_activated','not_downloaded','queued','submitted','awaiting','ready'};
  static const _attention = {'failed','expired','cancelled','canceled','suspended','error','terminated','activation_failed'};
  String _normalize(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'[ -]+'), '_');

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() { _loading = true; _partial = false; _lines = []; _pending = []; });
    var partial = false;
    var lines = <MobileEsim>[];
    final orders = <MobileOrderSummary>[];
    try {
      final result = await _esims.fetchEsims();
      lines = result.esims;
      if (result.count > lines.length) partial = true;
    } catch (_) { partial = true; }
    try {
      final seen = <int>{};
      var offset = 0;
      for (var page = 0; page < 20; page++) {
        final result = await _orders.fetchOrders(offset: offset, limit: 100);
        for (final order in result.orders) {
          if (order.id <= 0 || !seen.add(order.id)) { partial = true; continue; }
          orders.add(order);
        }
        if (!result.hasMore) {
          if (result.totalCount != null && result.totalCount != seen.length) partial = true;
          break;
        }
        if (result.orders.isEmpty || page == 19) { partial = true; break; }
        offset += result.orders.length;
      }
    } catch (_) { partial = true; }
    if (!mounted || generation != _generation) return;
    setState(() { _lines = lines; _pending = orders; _partial = partial; _loading = false; });
  }

  bool _lineMatch(MobileEsim line) {
    final status = _normalize(line.status);
    final install = _normalize(line.installStatus);
    final expires = line.expiresAt;
    final now = DateTime.now();
    if (_mode == 'attention') return _attention.contains(status) || (expires != null && expires.isBefore(now));
    if (_mode == 'expiring') return expires != null && !expires.isBefore(now) && expires.difference(now) <= const Duration(days: 14) && !_attention.contains(status);
    if (_attention.contains(status) || (expires != null && expires.isBefore(now))) return false;
    return _waiting.contains(status) || (!line.physical && install == 'not_downloaded');
  }

  bool _orderMatch(MobileOrderSummary order) {
    final status = _normalize(order.status);
    if (_mode == 'attention') return _attention.contains(status);
    if (_mode == 'expiring') return false;
    return _waiting.contains(status);
  }

  bool _matches(List<String> fields) {
    final term = _search.text.trim().toLowerCase();
    return term.isEmpty || fields.any((f) => f.toLowerCase().contains(term));
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines.where((line) => _lineMatch(line) && _matches([line.packageName,line.customerName,line.iccid,line.status])).toList();
    final orders = _pending.where((order) => _orderMatch(order) && _matches([order.packageName,order.customerName,order.orderNumber,order.status])).toList();
    return Scaffold(appBar: AppBar(title: const Text('Activation Queue'), actions: [
      IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
    ]), body: RefreshIndicator(onRefresh: _load, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
        const Text('Follow up existing SIM/eSIM records and orders. No automatic activation or repeat purchase.'),
        Wrap(spacing: 8, children: [
          for (final entry in const {'pending':'Pending','attention':'Needs attention','expiring':'Expiring in 14 days'}.entries)
            ChoiceChip(label: Text(entry.value), selected: _mode == entry.key,
              onSelected: (_) => setState(() => _mode = entry.key)),
        ]),
        TextField(controller: _search, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Search customer, package or identifier')),
        if (_loading) const LinearProgressIndicator(),
        if (_partial) const Text('Some records could not be loaded. Results are incomplete.'),
        if (!_loading) Text('${lines.length} inventory records · ${orders.length} orders'),
        if (!_loading && !_partial && lines.isEmpty && orders.isEmpty) const Text('No matching records.'),
        for (final line in lines) Card(child: ListTile(
          leading: Icon(line.physical ? Icons.sim_card : Icons.qr_code),
          title: Text(line.packageName),
          subtitle: Text([line.customerName,line.iccid,line.status].where((v) => v.isNotEmpty).join(' · ')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/esims/detail', extra: line),
        )),
        for (final order in orders) Card(child: ListTile(
          leading: const Icon(Icons.receipt_long),
          title: Text(order.packageName),
          subtitle: Text([order.customerName,order.orderNumber,order.status].where((v) => v.isNotEmpty).join(' · ')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/orders/detail', extra: order),
        )),
      ],
    )));
  }
}
