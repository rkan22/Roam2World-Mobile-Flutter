import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import '../customers/customers_repository.dart';

import 'pluscell_operations.dart';
import 'pluscell_line_catalog.dart';
import 'pluscell_line_repository.dart';

class PluscellLinePaymentScreen extends StatefulWidget {
  const PluscellLinePaymentScreen({
    super.key,
    required this.operation,
    required this.targetId,
    required this.offer,
    this.iccid,
  });

  final PluscellOperation operation;
  final int targetId;
  final PluscellLineOffer offer;
  final String? iccid;

  @override
  State<PluscellLinePaymentScreen> createState() =>
      _PluscellLinePaymentScreenState();
}

class _PluscellLinePaymentScreenState extends State<PluscellLinePaymentScreen> {
  final _operations = PluscellOperations();
  final _repository = PluscellLineRepository();
  final _revision = AuthState.instance.sessionRevision;

  List<CustomerDirectoryItem> _customers = [];

  int? _customerId;

  String _payment = 'cash';
  String? _amount;
  String? _reference;
  DateTime? _quotedAt;

  bool _busy = false;
  bool _confirmed = false;
  bool _locked = true;

  String _message = '';

  Map<String, dynamic>? _result;

  bool get _ota => widget.operation == PluscellOperation.ota;

  bool get _valid =>
      mounted &&
      AuthState.instance.isAuthenticated &&
      AuthState.instance.sessionRevision == _revision;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_sessionChanged);
    _initialize();
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _locked = true;
        _customers = [];
        _result = null;
        _resetQuote();
      });
    }
  }

  void _resetQuote() {
    _amount = null;
    _reference = null;
    _quotedAt = null;
    _confirmed = false;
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
          _locked = true;
          _resetQuote();
          _message =
              'Operation could not be verified. '
              'Check existing order.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _initialize() => _run(() async {
    if (_ota) {
      final directory = await CustomersRepository().fetchCustomers();

      if (!_valid) return;

      final customers = <int, CustomerDirectoryItem>{};

      for (final item in directory.customers) {
        final id = item.id;

        if (id != null && id > 0 && item.isActive == true) {
          customers[id] = item;
        }
      }

      setState(() {
        _customers = customers.values.toList();
      });
    }

    await _recover();
  });

  Future<void> _recover() async {
    final result = await _operations.recover(
      operation: widget.operation,
      target: '${widget.targetId}',
    );

    if (!_valid) return;

    setState(() {
      _locked = result['pending'] != false;
      _result = _locked ? result : null;
      _resetQuote();
    });
  }

  Future<void> _verifyPrice() => _run(() async {
    if (_locked || (_ota && _customerId == null)) {
      throw StateError('Select customer first.');
    }

    final offers = await _repository.offers(
      operation: widget.operation,
      targetId: widget.targetId,
      iccid: widget.iccid,
    );

    final matches = offers
        .where((offer) => offer.sku == widget.offer.sku)
        .toList();

    if (matches.length != 1 || !matches.single.purchaseEnabled) {
      throw StateError('Package unavailable.');
    }

    final amount = matches.single.amountUsd;

    PluscellOperations.cents(amount);

    if (!_valid) return;

    setState(() {
      _amount = amount;
      _reference = PluscellOperations.newReference();
      _quotedAt = DateTime.now().toUtc();
      _confirmed = false;
    });
  });

  Future<void> _pay() => _run(() async {
    if (!PluscellOperations.paymentEnabled ||
        !_confirmed ||
        _locked ||
        _amount == null ||
        _reference == null ||
        _quotedAt == null ||
        (_ota && _customerId == null)) {
      throw StateError('Payment unavailable.');
    }

    setState(() => _locked = true);

    final result = await _operations.submit(
      operation: widget.operation,
      sku: widget.offer.sku,
      amountUsd: _amount!,
      reference: _reference!,
      paymentMethod: _payment,
      quotedAt: _quotedAt!,
      confirmed: true,
      clientId: _ota ? _customerId : null,
      inventoryId: _ota ? widget.targetId : null,
      esimId: _ota ? null : widget.targetId,
    );

    if (!_valid) return;

    setState(() {
      _result = result;
      _resetQuote();
    });
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final result = _result;

    return Scaffold(
      appBar: AppBar(
        title: Text(_ota ? 'Physical SIM Top-up' : 'eSIM Renewal'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.sim_card_outlined,
                color: Color(0xFF03A9F4),
              ),
              title: Text(widget.offer.name),
              trailing: Text('USD ${widget.offer.amountUsd}'),
            ),
          ),
          const SizedBox(height: 16),

          if (_ota)
            DropdownButtonFormField<int>(
              initialValue: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              isExpanded: true,
              items: [
                for (final customer in _customers)
                  DropdownMenuItem(
                    value: customer.id,
                    child: Text(customer.name),
                  ),
              ],
              onChanged: _busy || _locked
                  ? null
                  : (value) => setState(() {
                      _customerId = value;
                      _resetQuote();
                    }),
            ),

          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            initialValue: _payment,
            decoration: const InputDecoration(labelText: 'Payment Method'),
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
            onChanged: _busy || _locked
                ? null
                : (value) => setState(() {
                    _payment = value!;
                    _resetQuote();
                  }),
          ),

          const SizedBox(height: 16),

          OutlinedButton(
            onPressed: _busy ? null : () => _run(_recover),
            child: const Text('Check Existing Order'),
          ),

          FilledButton(
            onPressed: _busy || _locked || (_ota && _customerId == null)
                ? null
                : _verifyPrice,
            child: const Text('Verify Current Price'),
          ),

          if (_amount != null && !_locked)
            Card(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  const Text('Wallet charge'),
                  Text(
                    'USD $_amount',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  CheckboxListTile(
                    value: _confirmed,
                    title: const Text('I confirm this USD charge'),
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _confirmed = value == true;
                          }),
                  ),
                  FilledButton(
                    onPressed:
                        !_busy &&
                            _confirmed &&
                            PluscellOperations.paymentEnabled
                        ? _pay
                        : null,
                    child: const Text('Confirm Payment'),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),

          if (result != null)
            Card(
              child: ListTile(
                title: Text('Order #${result['financial_order_id']}'),
                subtitle: Text('${result['order_status']}'),
              ),
            ),

          if (_busy) const LinearProgressIndicator(),

          if (_message.isNotEmpty) Text(_message),

          if (!PluscellOperations.paymentEnabled)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Live payment is disabled.',
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}
