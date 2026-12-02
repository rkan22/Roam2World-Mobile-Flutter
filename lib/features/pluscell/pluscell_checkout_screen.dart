import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/auth/auth_state.dart';
import '../customers/customers_repository.dart';

import 'pluscell_catalog.dart';
import 'pluscell_operations.dart';

class PluscellCheckoutScreen extends StatefulWidget {
  const PluscellCheckoutScreen({super.key, required this.offer});

  final PluscellOffer offer;

  @override
  State<PluscellCheckoutScreen> createState() => _PluscellCheckoutScreenState();
}

class _PluscellCheckoutScreenState extends State<PluscellCheckoutScreen> {
  final _operations = PluscellOperations();
  final _revision = AuthState.instance.sessionRevision;

  List<CustomerDirectoryItem> _customers = [];

  int? _customer;
  String _payment = 'cash';
  String? _reference;
  String? _amount;
  DateTime? _quotedAt;
  Map<String, dynamic>? _result;

  bool _busy = false;
  bool _confirmed = false;
  bool _locked = true;

  String _message = '';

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
      setState(() {
        _customers = [];
        _customer = null;
        _result = null;
        _locked = true;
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
              'Check the existing order.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _load() => _run(() async {
    final directory = await CustomersRepository().fetchCustomers();

    if (!_valid) return;

    final customers = <int, CustomerDirectoryItem>{};

    for (final item in directory.customers) {
      if (item.id != null && item.id! > 0 && item.isActive == true) {
        customers[item.id!] = item;
      }
    }

    setState(() {
      _customers = customers.values.toList();
    });
  });

  Future<void> _recoverCustomer(int id) async {
    final result = await _operations.recover(
      operation: PluscellOperation.esim,
      target: '$id',
    );

    if (!_valid || _customer != id) return;

    setState(() {
      if (result['pending'] == false) {
        _locked = false;
        _result = null;
      } else {
        _locked = true;
        _result = result;
      }
    });
  }

  Future<void> _recover() => _run(() async {
    final id = _customer;
    if (id == null) return;

    setState(() {
      _locked = true;
      _result = null;
      _resetQuote();
    });

    await _recoverCustomer(id);
  });

  Future<void> _quote() => _run(() async {
    final id = _customer;

    if (id == null || _locked || !widget.offer.purchaseEnabled) {
      throw StateError('Checkout unavailable.');
    }

    final reference = PluscellOperations.newReference();

    final amount = await _operations.quoteEsim(
      sku: widget.offer.id,
      clientId: id,
      reference: reference,
      paymentMethod: _payment,
    );

    if (!_valid) return;

    setState(() {
      _reference = reference;
      _amount = amount;
      _quotedAt = DateTime.now().toUtc();
      _confirmed = false;
    });
  });

  Future<void> _pay() => _run(() async {
    if (!_confirmed ||
        _locked ||
        _customer == null ||
        _amount == null ||
        _reference == null ||
        _quotedAt == null ||
        !widget.offer.purchaseEnabled) {
      throw StateError('Payment not confirmed.');
    }

    setState(() => _locked = true);

    final result = await _operations.submit(
      operation: PluscellOperation.esim,
      sku: widget.offer.id,
      amountUsd: _amount!,
      reference: _reference!,
      paymentMethod: _payment,
      quotedAt: _quotedAt!,
      confirmed: true,
      clientId: _customer,
    );

    if (!_valid) return;

    setState(() {
      _result = result;
      _resetQuote();
    });
  });

  Future<void> _close() => _run(() async {
    final result = _result;
    final customer = _customer;

    if (result == null ||
        customer == null ||
        !PluscellOperations.canClose(PluscellOperation.esim, result)) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start new order?'),
        content: const Text('The previous eSIM remains in order history.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );

    if (!_valid || confirmed != true) return;

    await _operations.close(
      operation: PluscellOperation.esim,
      target: '$customer',
      orderId: result['financial_order_id'] as int,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() {
      _locked = false;
      _result = null;
      _resetQuote();
    });
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final result = _result;
    final delivered =
        result != null &&
        PluscellOperations.canClose(PluscellOperation.esim, result);

    return Scaffold(
      appBar: AppBar(title: const Text('Pluscell Checkout')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.sim_card_outlined),
              title: Text(widget.offer.name),
              subtitle: Text('${widget.offer.validityDays} Days'),
              trailing: Text('USD ${widget.offer.amountUsd}'),
            ),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<int>(
            initialValue: _customer,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer'),
            items: [
              for (final customer in _customers)
                DropdownMenuItem(
                  value: customer.id,
                  child: Text(customer.name),
                ),
            ],
            onChanged: _busy
                ? null
                : (id) {
                    setState(() {
                      _customer = id;
                      _locked = true;
                      _result = null;
                      _resetQuote();
                    });

                    _recover();
                  },
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: _busy || _customer == null ? null : _recover,
            child: const Text('Check Existing Order'),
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
          const SizedBox(height: 20),
          FilledButton(
            onPressed:
                _busy ||
                    _locked ||
                    _customer == null ||
                    !widget.offer.purchaseEnabled
                ? null
                : _quote,
            child: const Text('Verify Price'),
          ),
          if (_amount != null && !_locked) ...[
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  const Text('Verified wallet charge'),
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
          ],
          if (result != null)
            Card(
              child: ListTile(
                title: Text('Order #${result['financial_order_id']}'),
                subtitle: Text('${result['order_status']}'),
                trailing: Icon(
                  delivered ? Icons.check_circle_outline : Icons.lock_outline,
                ),
              ),
            ),
          if (delivered) ...[
            Card(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  const Text('Verified eSIM QR'),
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(
                      data: '${result['activation_code']}',
                      size: 220,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : _close,
                    child: const Text('Start New Order'),
                  ),
                ],
              ),
            ),
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_message.isNotEmpty) Text(_message),
          if (!PluscellOperations.paymentEnabled)
            const Padding(
              padding: EdgeInsets.all(12),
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
