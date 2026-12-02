import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import 'masorange_finance_repository.dart';
import 'masorange_operations.dart';
import 'masorange_delivery_screen.dart';

class MasOrangeFinanceScreen extends StatefulWidget {
  const MasOrangeFinanceScreen({
    super.key,
    required this.draft,
    required this.physical,
  });

  final Map<String, dynamic> draft;
  final bool physical;

  @override
  State<MasOrangeFinanceScreen> createState() => _MasOrangeFinanceScreenState();
}

class _MasOrangeFinanceScreenState extends State<MasOrangeFinanceScreen> {
  final _repository = MasOrangeFinanceRepository();
  final _operations = MasOrangeOperations();

  bool _fundAttempted = false;
  bool _activationAttempted = false;

  final _revision = AuthState.instance.sessionRevision;

  Map<String, dynamic>? _finance;

  bool _busy = false;
  bool _attempted = false;

  String _message = '';

  bool get _valid =>
      mounted &&
      AuthState.instance.isAuthenticated &&
      AuthState.instance.sessionRevision == _revision;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _finance = null;
        _attempted = true;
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
          _message =
              'Order could not be verified. '
              'Check the existing financial order.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _recover() => _run(() async {
    final result = await _repository.recover(
      draft: widget.draft,
      physical: widget.physical,
    );

    if (!_valid) return;

    setState(() {
      _finance = result;
      _attempted = true;
    });
  });

  Future<void> _prepare() => _run(() async {
    if (_attempted || _finance != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Prepare financial order?'),
        content: const Text(
          'This creates an unpaid order. '
          'No wallet debit or supplier activation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Prepare'),
          ),
        ],
      ),
    );

    if (!_valid || confirmed != true) return;

    setState(() => _attempted = true);

    final result = await _repository.prepare(
      draft: widget.draft,
      physical: widget.physical,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() => _finance = result);
  });

  Future<bool> _confirmOperation(String title, String message) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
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
        ) ==
        true;
  }

  Future<void> _fund() => _run(() async {
    final finance = _finance;

    if (finance == null ||
        _fundAttempted ||
        !MasOrangeOperations.paymentEnabled ||
        !MasOrangeOperations.canFund(finance)) {
      return;
    }

    final id = MasOrangeOperations.orderId(finance);
    final usd = '${finance['wallet_charge_usd']}';

    if (!await _confirmOperation(
      'Confirm payment',
      'Wallet and provider allocation: USD $usd',
    )) {
      return;
    }

    if (!_valid) return;

    setState(() => _fundAttempted = true);

    final result = await _operations.fund(
      draft: widget.draft,
      physical: widget.physical,
      expectedOrderId: id,
      confirmedUsd: usd,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() => _finance = result);
  });

  Future<void> _activate() => _run(() async {
    final finance = _finance;

    if (finance == null ||
        _activationAttempted ||
        !MasOrangeOperations.activationEnabled ||
        !MasOrangeOperations.canActivate(finance)) {
      return;
    }

    final id = MasOrangeOperations.orderId(finance);

    if (!await _confirmOperation(
      'Activate MasOrange',
      'Submit this order once. '
          'An uncertain supplier response requires review.',
    )) {
      return;
    }

    if (!_valid) return;

    setState(() => _activationAttempted = true);

    final result = await _operations.activate(
      draft: widget.draft,
      physical: widget.physical,
      expectedOrderId: id,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() => _finance = result);
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final finance = _finance;

    return Scaffold(
      appBar: AppBar(title: const Text('MasOrange Order')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.description_outlined,
                    color: Color(0xFF03A9F4),
                  ),
                  title: Text("Draft #${widget.draft['draft_id']}"),
                  subtitle: Text("${widget.draft['supplier_code']}"),
                ),
                ListTile(
                  title: const Text('Selling price'),
                  trailing: Text("€${widget.draft['selling_price_eur']}"),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          OutlinedButton.icon(
            onPressed: _busy ? null : _recover,
            icon: const Icon(Icons.history),
            label: const Text('Check Financial Order'),
          ),

          FilledButton(
            onPressed:
                _busy ||
                    _attempted ||
                    finance != null ||
                    !MasOrangeFinanceRepository.prepareEnabled
                ? null
                : _prepare,
            child: const Text('Prepare Unpaid Order'),
          ),

          if (finance != null)
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text("Order #${finance['order_id']}"),
                    subtitle: Text("${finance['order_status']}"),
                  ),
                  const Divider(),

                  if (!widget.physical)
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => MasOrangeDeliveryScreen(
                                  orderId: finance['order_id'] as int,
                                ),
                              ),
                            ),
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('QR / PIN / PUK'),
                    ),
                  const Text('Locked USD order amount'),
                  Text(
                    "USD ${finance['wallet_charge_usd']}",
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Order amount verified. '
                      'Payment is not confirmed.',
                    ),
                  ),

                  ListTile(
                    title: const Text('Financial status'),
                    trailing: Text(
                      '${finance['ledger_state'] ?? 'unverified'}',
                    ),
                  ),

                  if (finance['exact_debit_pair'] == true)
                    const ListTile(
                      leading: Icon(
                        Icons.check_circle_outline,
                        color: Colors.green,
                      ),
                      title: Text('Wallet and allocation verified'),
                    ),

                  FilledButton(
                    onPressed:
                        _busy ||
                            _fundAttempted ||
                            !MasOrangeOperations.paymentEnabled ||
                            !MasOrangeOperations.canFund(finance)
                        ? null
                        : _fund,
                    child: const Text('Confirm Payment'),
                  ),

                  OutlinedButton(
                    onPressed:
                        _busy ||
                            _activationAttempted ||
                            !MasOrangeOperations.activationEnabled ||
                            !MasOrangeOperations.canActivate(finance)
                        ? null
                        : _activate,
                    child: const Text('Activate Once'),
                  ),

                  if (finance['manual_review_required'] == true)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Manual reconciliation required. Do not retry.',
                      ),
                    ),

                  const SizedBox(height: 12),
                ],
              ),
            ),

          if (_busy) const LinearProgressIndicator(),

          if (_message.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(_message)),
        ],
      ),
    );
  }
}
