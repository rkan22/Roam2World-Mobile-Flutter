import 'package:flutter/material.dart';

import '../../core/auth/auth_state.dart';
import '../customers/customers_repository.dart';

import 'kpn_daily_catalog.dart';
import 'kpn_daily_catalog_repository.dart';
import 'kpn_daily_package.dart';
import 'kpn_daily_quote.dart';
import 'kpn_daily_quote_repository.dart';
import 'kpn_daily_payment_repository.dart';
import 'kpn_daily_storage.dart';
import 'kpn_daily_status.dart';

class KpnDailyScreen extends StatefulWidget {
  const KpnDailyScreen({super.key});

  @override
  State<KpnDailyScreen> createState() => _KpnDailyScreenState();
}

class _KpnDailyScreenState extends State<KpnDailyScreen> {
  final _iccid = TextEditingController();
  final _storage = KpnDailyStorage();

  final _revision = AuthState.instance.sessionRevision;

  List<KpnDailyOffer> _offers = [];
  List<CustomerDirectoryItem> _customers = [];

  KpnDailyOffer? _offer;
  KpnDailyQuote? _quote;
  KpnDailyStatus? _status;

  int? _customer;
  String _payment = 'cash';
  String _message = '';

  bool _busy = false;
  bool _confirmed = false;
  bool _locked = false;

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
    _iccid.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _iccid.clear();
        _customers = [];
        _offers = [];
        _customer = null;
        _offer = null;
        _quote = null;
        _status = null;
        _confirmed = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !_valid) return;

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
              'Operation could not be verified. '
              'Check the existing order before trying again.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  void _resetQuote() {
    _quote = null;
    _confirmed = false;
  }

  Future<void> _load() => _run(() async {
    final catalog = await KpnDailyCatalogRepository().fetch();

    if (!_valid) return;

    final directory = await CustomersRepository().fetchCustomers();

    if (!_valid) return;

    final unique = <int, CustomerDirectoryItem>{};

    for (final item in directory.customers) {
      if (item.id != null && item.id! > 0 && item.isActive == true) {
        unique[item.id!] = item;
      }
    }

    setState(() {
      _offers = catalog.offers;
      _customers = unique.values.toList();
      _offer = null;
      _customer = null;
      _resetQuote();
    });
  });

  Future<void> _checkStatus() => _run(() async {
    final iccid = _iccid.text.trim();

    if (!KpnDailyPackage.validIccid(iccid)) {
      throw StateError('Invalid ICCID.');
    }

    setState(() {
      _locked = true;
      _status = null;
      _resetQuote();
    });

    final status = await _storage.recover(iccid);

    if (!_valid) return;

    setState(() {
      _status = status;
      _locked = status != null;
      _message = status == null
          ? 'No local pending order.'
          : 'Existing order #${status.orderId}';
    });
  });

  Future<void> _getQuote() => _run(() async {
    final offer = _offer;
    final customer = _customer;
    final iccid = _iccid.text.trim();

    if (offer == null ||
        !offer.purchaseEnabled ||
        customer == null ||
        !KpnDailyPackage.validIccid(iccid)) {
      throw StateError('Invalid selection.');
    }

    setState(() {
      _locked = true;
      _status = null;
      _resetQuote();
    });

    final existing = await _storage.read(iccid);

    if (!_valid) return;

    if (existing != null) {
      final status = await _storage.recover(iccid);

      if (!_valid) return;

      setState(() => _status = status);

      return;
    }

    final quote = await KpnDailyQuoteRepository().fetch(
      KpnDailyQuoteInput(
        packageId: offer.package.id,
        iccid: iccid,
        clientId: customer,
        reference: KpnDailyStorage.newReference(),
        paymentMethod: _payment,
      ),
    );

    if (!_valid) return;

    setState(() {
      _quote = quote;
      _locked = false;
      _confirmed = false;
    });
  });

  Future<void> _submit() => _run(() async {
    final quote = _quote;

    if (quote == null ||
        !_confirmed ||
        _locked ||
        !quote.isFresh ||
        !KpnDailyPaymentRepository.paymentEnabled) {
      throw StateError('Payment unavailable.');
    }

    setState(() {
      _locked = true;
      _confirmed = false;
      _status = null;
    });

    final status = await KpnDailyPaymentRepository().submit(
      quote: quote,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() {
      _status = status;
      _quote = null;
    });
  });

  Future<void> _close() => _run(() async {
    final status = _status;

    if (status == null || !status.canClose) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start new top-up?'),
        content: const Text('The previous order remains in order history.'),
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

    await _storage.close(
      iccid: _iccid.text.trim(),
      orderId: status.orderId,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() {
      _status = null;
      _locked = false;
      _resetQuote();
      _message = 'Ready for a new top-up.';
    });
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final quote = _quote;
    final status = _status;

    return Scaffold(
      appBar: AppBar(
        title: const Text('KPN Daily Top-up'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Card(
            child: ListTile(
              leading: Icon(Icons.sim_card_outlined),
              title: Text('KPN Europe'),
              subtitle: Text('Physical SIM • 10 GB/day • 128 Kbps after quota'),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _iccid,
            enabled: !_busy,
            maxLength: 20,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Physical SIM ICCID',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {
              _status = null;
              _locked = false;
              _resetQuote();
            }),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _checkStatus,
            icon: const Icon(Icons.history),
            label: const Text('Check existing order'),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            initialValue: _customer,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer'),
            items: [
              for (final customer in _customers)
                DropdownMenuItem(
                  value: customer.id,
                  child: Text(customer.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy || _locked
                ? null
                : (value) => setState(() {
                    _customer = value;
                    _resetQuote();
                  }),
          ),
          const SizedBox(height: 20),
          for (final offer in _offers)
            Card(
              child: ListTile(
                enabled: !_busy && !_locked && offer.purchaseEnabled,
                selected: _offer == offer,
                onTap: _busy || _locked || !offer.purchaseEnabled
                    ? null
                    : () => setState(() {
                        _offer = offer;
                        _resetQuote();
                      }),
                leading: Icon(
                  _offer == offer
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                ),
                title: Text('${offer.package.days} Days • 10 GB/day'),
                subtitle: Text(
                  offer.purchaseEnabled
                      ? 'Physical SIM Top-up'
                      : 'Currently unavailable',
                ),
                trailing: Text(
                  'USD ${offer.amountUsd}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          const SizedBox(height: 20),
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
            onChanged: _busy || _locked
                ? null
                : (value) => setState(() {
                    _payment = value!;
                    _resetQuote();
                  }),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy || _locked ? null : _getQuote,
            child: const Text('Verify SIM & Get Quote'),
          ),
          if (quote != null && !_locked) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const Text('Verified wallet charge'),
                    Text(
                      'USD ${quote.amountUsd}',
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
                              quote.isFresh &&
                              KpnDailyPaymentRepository.paymentEnabled
                          ? _submit
                          : null,
                      child: const Text('Confirm Top-up'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (status != null)
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text('Order #${status.orderId}'),
                    subtitle: Text(status.state.toUpperCase()),
                    trailing: Icon(
                      status.canClose
                          ? Icons.check_circle_outline
                          : Icons.lock_outline,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: !_busy && status.canClose ? _close : null,
                    child: const Text('Start New Top-up'),
                  ),
                ],
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_message.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(_message)),
          if (!KpnDailyPaymentRepository.paymentEnabled)
            const Text('Live top-up is disabled.', textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
