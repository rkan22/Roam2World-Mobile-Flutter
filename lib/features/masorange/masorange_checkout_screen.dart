import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import '../customers/customers_repository.dart';

import 'masorange_catalog.dart';
import 'masorange_repository.dart';
import 'masorange_physical_repository.dart';
import 'masorange_drafts.dart';
import 'masorange_finance_screen.dart';

class MasOrangeCheckoutScreen extends StatefulWidget {
  const MasOrangeCheckoutScreen({super.key, required this.offer});

  final MasOrangeOffer offer;

  @override
  State<MasOrangeCheckoutScreen> createState() =>
      _MasOrangeCheckoutScreenState();
}

class _MasOrangeCheckoutScreenState extends State<MasOrangeCheckoutScreen> {
  final _repository = MasOrangeRepository();
  final _physicalRepository = MasOrangePhysicalRepository();
  final _drafts = MasOrangeDrafts();

  final _iccidController = TextEditingController();
  final _revision = AuthState.instance.sessionRevision;

  List<CustomerDirectoryItem> _customers = [];

  int? _customerId;

  String? _priceEur;
  String? _estimatedUsd;
  DateTime? _quotedAt;

  MasOrangePhysicalQuote? _physicalQuote;

  Map<String, dynamic>? _draft;

  bool _busy = false;
  bool _locked = true;
  bool _confirmed = false;

  String _message = '';

  bool get _physical => widget.offer.physical;

  bool get _valid =>
      mounted &&
      AuthState.instance.isAuthenticated &&
      AuthState.instance.sessionRevision == _revision;

  String? get _target {
    if (_physical) {
      final iccid = _iccidController.text.trim();

      return RegExp(r'^[0-9]{19}$').hasMatch(iccid) ? iccid : null;
    }

    return _customerId?.toString();
  }

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_sessionChanged);
    _loadCustomers();
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    _iccidController.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _customers = [];
        _customerId = null;
        _draft = null;
        _iccidController.clear();
        _locked = true;
        _resetQuote();
      });
    }
  }

  void _resetQuote() {
    _priceEur = null;
    _estimatedUsd = null;
    _quotedAt = null;
    _physicalQuote = null;
    _confirmed = false;
  }

  void _resetSelection() {
    _locked = true;
    _draft = null;
    _message = '';
    _resetQuote();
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
              'Check existing draft before continuing.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _loadCustomers() => _run(() async {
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
  });

  Future<void> _recover() => _run(() async {
    final target = _target;

    if (target == null) {
      throw StateError('Invalid checkout target.');
    }

    setState(() {
      _locked = true;
      _draft = null;
      _resetQuote();
    });

    final result = await _drafts.recover(physical: _physical, target: target);

    if (!_valid || target != _target) return;

    setState(() {
      _locked = result['pending'] != false;
      _draft = _locked ? result : null;
    });
  });

  Future<void> _quote() => _run(() async {
    final clientId = _customerId;
    final target = _target;

    if (_locked || clientId == null || target == null) {
      throw StateError('Verify checkout identity first.');
    }

    final started = DateTime.now().toUtc();

    if (_physical) {
      final result = await _physicalRepository.verify(
        offer: widget.offer,
        clientId: clientId,
        iccid: target,
      );

      if (!_valid || _customerId != clientId || _target != target) return;

      setState(() {
        _physicalQuote = result;
        _priceEur = result.priceEur;
        _quotedAt = result.receivedAt;
        _confirmed = false;
      });
    } else {
      final result = await _repository.quoteEsim(
        offer: widget.offer,
        clientId: clientId,
      );

      if (!_valid || _customerId != clientId) return;

      final finance = result['finance_preview'] as Map;

      final price = '${result['selling_price']}';
      final charge = '${finance['proposed_wallet_charge_usd']}';

      if (finance['wallet_charged'] != false ||
          finance['supplier_submitted'] != false ||
          finance['purchase_enabled'] != false ||
          MasOrangeCatalog.cents('${finance['selling_price_eur']}') !=
              MasOrangeCatalog.cents(price)) {
        throw StateError('Finance preview mismatch.');
      }

      MasOrangeCatalog.cents(charge);

      setState(() {
        _priceEur = price;
        _estimatedUsd = charge;
        _quotedAt = started;
        _confirmed = false;
      });
    }
  });

  Future<void> _createDraft() => _run(() async {
    if (_locked ||
        !_confirmed ||
        _customerId == null ||
        _priceEur == null ||
        _quotedAt == null ||
        !MasOrangeDrafts.draftEnabled) {
      throw StateError('Draft not confirmed.');
    }

    setState(() => _locked = true);

    final result = await _drafts.create(
      offer: widget.offer,
      clientId: _customerId!,
      priceEur: _priceEur!,
      quotedAt: _quotedAt!,
      confirmed: true,
      physicalQuote: _physicalQuote,
    );

    if (!_valid) return;

    setState(() {
      _draft = result;
      _resetQuote();
    });
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final draft = _draft;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _physical ? 'MasOrange SIM Checkout' : 'MasOrange eSIM Checkout',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.sim_card_outlined,
                color: Color(0xFF03A9F4),
                size: 36,
              ),
              title: Text('${widget.offer.dataGb} GB'),
              subtitle: Text(
                '${widget.offer.days} Days'
                ' • ${widget.offer.type}',
              ),
              trailing: Text(
                '€${widget.offer.priceEur}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          DropdownButtonFormField<int>(
            initialValue: _customerId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Customer',
              prefixIcon: Icon(Icons.person_outline),
            ),
            items: [
              for (final customer in _customers)
                DropdownMenuItem(
                  value: customer.id,
                  child: Text(customer.name),
                ),
            ],
            onChanged: _busy
                ? null
                : (id) => setState(() {
                    _customerId = id;
                    _resetSelection();
                  }),
          ),

          if (_physical) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _iccidController,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              maxLength: 19,
              decoration: const InputDecoration(
                labelText: 'SIM ICCID',
                prefixIcon: Icon(Icons.sim_card_outlined),
              ),
              onChanged: (_) {
                setState(_resetSelection);
              },
            ),
          ],

          const SizedBox(height: 16),

          OutlinedButton.icon(
            onPressed: _busy || _target == null ? null : _recover,
            icon: const Icon(Icons.history),
            label: const Text('Check Existing Draft'),
          ),

          FilledButton.icon(
            onPressed:
                _busy || _locked || _customerId == null || _target == null
                ? null
                : _quote,
            icon: const Icon(Icons.verified_user_outlined),
            label: Text(_physical ? 'Verify ICCID & Price' : 'Verify Price'),
          ),

          if (_priceEur != null && !_locked) ...[
            const SizedBox(height: 16),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const Text('Verified draft price'),

                    Text(
                      '€$_priceEur',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),

                    if (_estimatedUsd != null)
                      Text(
                        'Estimated wallet charge: '
                        'USD $_estimatedUsd',
                      ),

                    if (_physicalQuote != null)
                      const ListTile(
                        leading: Icon(
                          Icons.check_circle_outline,
                          color: Colors.green,
                        ),
                        title: Text('ICCID registration verified'),
                      ),

                    CheckboxListTile(
                      value: _confirmed,
                      title: const Text('I confirm the EUR draft price'),
                      subtitle: const Text('No payment or activation.'),
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                              _confirmed = value == true;
                            }),
                    ),

                    FilledButton(
                      onPressed:
                          !_busy && _confirmed && MasOrangeDrafts.draftEnabled
                          ? _createDraft
                          : null,
                      child: const Text('Create Draft'),
                    ),
                  ],
                ),
              ),
            ),
          ],

          if (draft != null)
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.description_outlined,
                      color: Color(0xFF03A9F4),
                    ),
                    title: Text('Draft #${draft['draft_id']}'),
                    subtitle: const Text('Saved • Pending review'),
                  ),

                  ListTile(
                    title: const Text('Product'),
                    trailing: Text('${draft['supplier_code']}'),
                  ),

                  ListTile(
                    title: const Text('Draft price'),
                    trailing: Text("€${draft['selling_price_eur']}"),
                  ),

                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => MasOrangeFinanceScreen(
                                draft: draft,
                                physical: _physical,
                              ),
                            ),
                          ),
                    child: const Text('View Financial Order'),
                  ),
                  if (draft['financial_order_id'] is int)
                    ListTile(
                      title: const Text('Financial order'),
                      trailing: Text("#${draft['financial_order_id']}"),
                    ),

                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Draft confirmation does not '
                      'verify payment or activation.',
                    ),
                  ),
                ],
              ),
            ),

          if (_busy) const LinearProgressIndicator(),

          if (_message.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(_message)),

          if (!MasOrangeDrafts.draftEnabled)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Live draft creation is disabled.',
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}
