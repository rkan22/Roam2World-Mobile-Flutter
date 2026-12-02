import 'package:material_ui/material_ui.dart';
import '../../core/currency/display_currency_controller.dart';

import '../../core/auth/auth_state.dart';

import 'kpn_daily_catalog.dart';
import 'kpn_daily_catalog_repository.dart';
import 'kpn_bulk_repository.dart';

class KpnBulkScreen extends StatefulWidget {
  const KpnBulkScreen({super.key});

  @override
  State<KpnBulkScreen> createState() => _KpnBulkScreenState();
}

class _KpnBulkScreenState extends State<KpnBulkScreen> {
  final _catalog = KpnDailyCatalogRepository();
  final _repository = KpnBulkRepository();
  final _controller = TextEditingController();

  final _revision = AuthState.instance.sessionRevision;

  List<KpnDailyOffer> _offers = [];

  String? _selected;
  String _payment = 'cash';

  bool _busy = false;
  String _message = '';

  KpnBulkQuote? _quote;
  Map<String, dynamic>? _pending;
  KpnBulkRecovery? _recovery;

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
    _controller.dispose();

    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _offers = [];
        _quote = null;
        _pending = null;
        _recovery = null;
        _selected = null;
        _controller.clear();
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!_valid || _busy) return;

    setState(() {
      _busy = true;
      _message = '';
    });

    try {
      await action();
    } catch (_) {
      if (_valid) {
        setState(() {
          _quote = null;
          _message = 'Operation unavailable. Check batch status.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _load() => _run(() async {
    final pending = await _repository.pendingBatch();

    if (!_valid) return;

    setState(() => _pending = pending);

    if (pending != null) return;

    final catalog = await _catalog.fetch();

    if (!_valid) return;

    setState(() {
      _offers = catalog.offers;
      _selected = null;
    });
  });

  Future<void> _recover() => _run(() async {
    setState(() => _recovery = null);

    final result = await _repository.recover();

    if (!_valid) return;

    setState(() => _recovery = result);
  });

  Future<void> _closeBatch() => _run(() async {
    final recovery = _recovery;

    if (recovery == null || !recovery.canClose) {
      return;
    }

    await _repository.closeVerifiedBatch(expectedBatchId: recovery.batchId);

    if (!_valid) return;

    setState(() {
      _pending = null;
      _recovery = null;
      _quote = null;
      _selected = null;
      _controller.clear();
      _offers = [];
    });

    final catalog = await _catalog.fetch();

    if (!_valid) return;

    setState(() => _offers = catalog.offers);
  });

  Future<void> _verify() => _run(() async {
    setState(() => _quote = null);

    final offer = _offers.firstWhere((item) => item.package.id == _selected);

    final iccids = _controller.text
        .split(RegExp(r'[\s,;]+'))
        .where((value) => value.isNotEmpty)
        .toList();

    final result = await _repository.quote(
      offer: offer,
      iccids: iccids,
      paymentMethod: _payment,
    );

    if (!_valid) return;

    setState(() => _quote = result);
  });

  Future<void> _pay() => _run(() async {
    final quote = _quote;

    if (quote == null || !quote.isFresh || !KpnBulkRepository.paymentEnabled) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm bulk payment'),
        content: Text(
          '${quote.iccids.length} SIMs\n'
          'Total USD ${quote.totalUsd}\n\n'
          'Do not repeat an uncertain transaction.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (!_valid || confirmed != true) return;

    try {
      await _repository.submit(
        quote: quote,
        confirmedUsd: quote.totalUsd,
        confirmed: true,
      );
    } finally {
      if (_valid) {
        final pending = await _repository.pendingBatch();

        if (_valid) {
          setState(() {
            _pending = pending;
            _quote = null;
          });
        }
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final pending = _pending;
    final recovery = _recovery;
    final quote = _quote;

    return Scaffold(
      appBar: AppBar(title: const Text('KPN Daily Bulk')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            '10GB/day • Physical SIM',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 16),

          if (_busy) const LinearProgressIndicator(),

          if (pending != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pending Batch',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text('${pending['batch_id']}'),
                    Text('USD ${pending['total_usd']}'),
                    const SizedBox(height: 12),
                    const Text(
                      'Previous submission requires '
                      'reconciliation. Do not repeat.',
                    ),
                  ],
                ),
              ),
            )
          else ...[
            DropdownButtonFormField<String>(
              key: ValueKey(_selected),
              initialValue: _selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Validity'),
              items: [
                for (final offer in _offers)
                  DropdownMenuItem(
                    value: offer.package.id,
                    enabled: offer.purchaseEnabled,

                    child: ListenableBuilder(
                      listenable: DisplayCurrencyController.changes,
                      builder: (context, _) => Text(
                        '${offer.package.days} Days • '
                        '${DisplayCurrencyController.formatUsd(double.parse(offer.amountUsd))}',
                      ),
                    ),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _selected = value;
                      _quote = null;
                    }),
            ),

            const SizedBox(height: 16),

            TextField(
              controller: _controller,
              enabled: !_busy,
              minLines: 5,
              maxLines: 10,
              decoration: const InputDecoration(
                labelText: 'SIM ICCIDs',
                hintText: 'One ICCID per line',
                helperText: 'Maximum 100 SIMs',
              ),
              onChanged: (_) => setState(() {
                _quote = null;
              }),
            ),

            const SizedBox(height: 16),

            DropdownButtonFormField<String>(
              initialValue: _payment,
              decoration: const InputDecoration(
                labelText: 'Customer payment method',
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(
                  value: 'bank_transfer',
                  child: Text('Bank Transfer'),
                ),
                DropdownMenuItem(
                  value: 'credit_card',
                  child: Text('Credit Card'),
                ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _payment = value ?? 'cash';
                      _quote = null;
                    }),
            ),

            const SizedBox(height: 16),

            FilledButton(
              onPressed: _busy || _selected == null ? null : _verify,
              child: const Text('Verify Batch'),
            ),

            if (quote != null) ...[
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Verified SIMs'),
                      trailing: Text('${quote.iccids.length}'),
                    ),
                    ListTile(
                      title: const Text('Total USD'),
                      trailing: Text(
                        quote.totalUsd,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 22,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              FilledButton(
                onPressed:
                    _busy || !KpnBulkRepository.paymentEnabled || !quote.isFresh
                    ? null
                    : _pay,
                child: const Text('Confirm Bulk Payment'),
              ),

              if (!KpnBulkRepository.paymentEnabled)
                const Text('Mobile bulk payment is not released.'),
            ],
          ],

          if (pending != null) ...[
            const SizedBox(height: 12),

            OutlinedButton(
              onPressed: _busy ? null : _recover,
              child: const Text('Check Batch Status'),
            ),

            if (recovery != null) ...[
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Completed'),
                      trailing: Text('${recovery.completed}'),
                    ),
                    ListTile(
                      title: const Text('Cancelled'),
                      trailing: Text('${recovery.cancelled}'),
                    ),
                    ListTile(
                      title: const Text('Requires Review'),
                      trailing: Text('${recovery.unresolved}'),
                    ),
                  ],
                ),
              ),

              for (final row in recovery.rows)
                Card(
                  child: ListTile(
                    leading: Icon(
                      row.canClose
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded,
                      color: row.canClose ? Colors.green : Colors.orange,
                    ),
                    title: Text(row.iccid),
                    subtitle: Text(
                      '${row.state} • '
                      'Order ${row.orderId ?? "-"}',
                    ),
                  ),
                ),

              FilledButton(
                onPressed: _busy || !recovery.canClose ? null : _closeBatch,
                child: const Text('Close Verified Batch'),
              ),
            ],
          ],

          if (_message.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(_message)),
        ],
      ),
    );
  }
}
