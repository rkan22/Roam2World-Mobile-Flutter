import 'package:material_ui/material_ui.dart';
import 'movistar_secure_qr_dialog.dart';

import '../../core/auth/auth_state.dart';
import '../customers/customers_repository.dart';
import '../packages/package_catalog.dart';
import 'movistar_quote.dart';
import 'movistar_payment_repository.dart';
import 'movistar_recovery_repository.dart';
import 'movistar_recovery.dart';
import 'movistar_qr_repository.dart';
import 'movistar_close_repository.dart';
import 'movistar_history_qr_repository.dart';

import 'movistar_quote_repository.dart';

class MovistarCheckoutScreen extends StatefulWidget {
  const MovistarCheckoutScreen({super.key, required this.package});

  final MobilePackage package;

  @override
  State<MovistarCheckoutScreen> createState() => _MovistarCheckoutScreenState();
}

class _MovistarCheckoutScreenState extends State<MovistarCheckoutScreen> {
  final _customersRepository = CustomersRepository();
  final _quoteRepository = MovistarQuoteRepository();
  final _emailController = TextEditingController();

  List<CustomerDirectoryItem> _customers = [];
  CustomerDirectoryItem? _customer;

  MovistarQuote? _quote;

  final _paymentRepository = MovistarPaymentRepository();
  final _recoveryRepository = MovistarRecoveryRepository();

  MovistarRecovery? _existingOrder;

  bool _submitting = false;
  bool _recoveryBlocked = true;

  final _sessionRevision = AuthState.instance.sessionRevision;

  bool get _sessionValid =>
      AuthState.instance.sessionRevision == _sessionRevision;

  bool _loading = true;
  bool _accepted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_onSessionChanged);

    _load();
  }

  void _onSessionChanged() {
    if (!mounted || _sessionValid) return;

    setState(() {
      _existingOrder = null;
      _customers = [];
      _customer = null;
      _quote = null;
      _emailController.clear();
      _accepted = false;
      _recoveryBlocked = true;
      _loading = false;
    });
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_onSessionChanged);

    _emailController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final revision = AuthState.instance.sessionRevision;

    setState(() {
      _loading = true;
      _recoveryBlocked = true;
      _existingOrder = null;
      _accepted = false;
      _quote = null;
      _customer = null;
      _customers = [];
      _emailController.clear();
      _error = null;
    });

    try {
      if (!_sessionValid) {
        throw StateError('Checkout session changed.');
      }

      final existing = await _recoveryRepository.recover(widget.package.id);

      if (!mounted || !_sessionValid) return;

      if (existing != null) {
        setState(() => _existingOrder = existing);
        return;
      }

      setState(() => _recoveryBlocked = false);

      final directory = await _customersRepository.fetchCustomers();

      if (!mounted || AuthState.instance.sessionRevision != revision) {
        return;
      }

      final quote = await _quoteRepository.fetchQuote(widget.package.id);

      if (!mounted || AuthState.instance.sessionRevision != revision) {
        return;
      }

      final seen = <int>{};

      setState(() {
        _customers = directory.customers.where((item) {
          final id = item.id;

          return id != null && id > 0 && item.isActive == true && seen.add(id);
        }).toList();

        _quote = quote;
      });
    } catch (_) {
      if (mounted && AuthState.instance.sessionRevision == revision) {
        setState(() {
          _error = 'Customer list or verified price unavailable.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  bool get _emailValid => RegExp(
    r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
  ).hasMatch(_emailController.text.trim());

  bool get _canReview =>
      !_loading &&
      !_submitting &&
      !_closingOrder &&
      !_recoveryBlocked &&
      _sessionValid &&
      _existingOrder == null &&
      MovistarPaymentRepository.paymentEnabled &&
      _customer != null &&
      _emailValid &&
      _accepted &&
      (_quote?.canConfirm ?? false);

  void _selectCustomer(CustomerDirectoryItem? customer) {
    setState(() {
      _customer = customer;
      _emailController.text = customer?.email ?? '';
      _accepted = false;
    });
  }

  Future<void> _review() async {
    if (!_canReview) return;

    final quote = _quote!;
    final clientId = _customer!.id!;
    final email = _emailController.text.trim();

    setState(() {
      _submitting = true;
      _recoveryBlocked = true;
      _error = null;
    });

    try {
      final result = await _paymentRepository.checkout(
        quote: quote,
        clientId: clientId,
        deliveryEmail: email,
        confirmed: true,
      );

      if (!mounted || !_sessionValid) return;

      setState(() {
        _existingOrder = result;
        _accepted = false;
      });
    } catch (_) {
      if (mounted && _sessionValid) {
        setState(() {
          _accepted = false;
          _error =
              'Payment could not be confirmed. '
              'Check the existing order. Do not purchase again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  bool _qrLoading = false;

  Future<void> _showQr() async {
    if (_qrLoading ||
        !_sessionValid ||
        !(_existingOrder?.isDelivered ?? false)) {
      return;
    }

    setState(() => _qrLoading = true);

    try {
      final code = await MovistarQrRepository().fetchQr(widget.package.id);

      if (!mounted || !_sessionValid) return;

      await showDialog<void>(
        context: context,
        builder: (context) => MovistarSecureQrDialog(
          code: code,
          sessionRevision: _sessionRevision,
        ),
      );
    } catch (_) {
      if (mounted && _sessionValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Installation QR unavailable.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _qrLoading = false);
      }
    }
  }

  bool _closingOrder = false;

  Future<void> _startNewOrder() async {
    final order = _existingOrder;

    if (_closingOrder ||
        _loading ||
        _submitting ||
        _qrLoading ||
        !_sessionValid ||
        order == null ||
        !MovistarCloseRepository.canClose(order)) {
      return;
    }

    setState(() => _closingOrder = true);

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Start new order?'),
          content: const Text(
            'The existing order will remain in order history. '
            'Only the completed checkout reference will be cleared.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );

      if (!mounted || !_sessionValid || confirmed != true) {
        return;
      }

      if (order.isDelivered) {
        await MovistarHistoryQrRepository().fetch(order.orderId!);
      }

      if (!mounted || !_sessionValid) return;

      await MovistarCloseRepository().close(
        packageId: widget.package.id,
        executionId: order.executionId!,
        confirmed: true,
      );

      if (!mounted || !_sessionValid) return;

      await _load();
    } catch (_) {
      if (mounted && _sessionValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Order could not be safely closed. '
              'The existing reference has been retained.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _closingOrder = false);
      }
    }
  }

  Widget _orderStatusCard(MovistarRecovery order) {
    final status = switch (order.state) {
      'delivered' => 'Delivered',
      'paid_pending_submit' => 'Paid - awaiting activation',
      'submitting' => 'Activation in progress',
      'uncertain' => 'Manual reconciliation required',
      'intent_only' => 'Payment not confirmed',
      'refunded' => 'Refunded',
      _ => 'Order under review',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Existing Movistar order'),
            const SizedBox(height: 12),
            Text(
              status,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            if (order.orderNumber != null) Text('Order: ${order.orderNumber}'),
            if (order.executionId != null)
              Text('Execution: ${order.executionId}'),
            const SizedBox(height: 12),
            Text(
              order.isDelivered
                  ? 'Check the registered delivery email.'
                  : 'Do not submit another payment.',
            ),
            const SizedBox(height: 12),

            if (MovistarCloseRepository.canClose(order) && _sessionValid)
              OutlinedButton.icon(
                onPressed:
                    _closingOrder || _loading || _submitting || _qrLoading
                    ? null
                    : _startNewOrder,
                icon: const Icon(Icons.add_shopping_cart),
                label: Text(
                  _closingOrder ? 'Checking order...' : 'Start New Order',
                ),
              ),
            if (order.isDelivered && _sessionValid)
              FilledButton.icon(
                onPressed: _qrLoading || _closingOrder ? null : _showQr,
                icon: const Icon(Icons.qr_code_2),
                label: Text(_qrLoading ? 'Loading...' : 'Show eSIM QR'),
              ),
            OutlinedButton.icon(
              onPressed: _loading || _submitting || _qrLoading || _closingOrder
                  ? null
                  : _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Check order status'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionValid || !AuthState.instance.isAuthenticated) {
      return Scaffold(
        appBar: AppBar(title: const Text('Movistar checkout')),
        body: const Center(child: Text('Session expired. Sign in again.')),
      );
    }

    const primary = Color(0xFF03A9F4);
    final quote = _quote;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Movistar checkout'),
        actions: [
          IconButton(
            onPressed: _loading || _submitting || _closingOrder || _qrLoading
                ? null
                : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Movistar', style: TextStyle(color: primary)),
                  const SizedBox(height: 8),
                  Text(
                    widget.package.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Unlimited · '
                    '${widget.package.validityLabel} · eSIM',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
          if (_existingOrder != null) _orderStatusCard(_existingOrder!),
          if (_submitting) const LinearProgressIndicator(),
          if (!_loading &&
              _error == null &&
              _existingOrder == null &&
              !_recoveryBlocked &&
              _sessionValid) ...[
            Text('Customer', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            DropdownButtonFormField<CustomerDirectoryItem>(
              initialValue: _customer,
              isExpanded: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Select customer',
              ),
              items: _customers.map((customer) {
                return DropdownMenuItem(
                  value: customer,
                  child: Text(customer.name, overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: _submitting ? null : _selectCustomer,
            ),
            if (_customers.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('No active customers available.'),
              ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _emailController,
              enabled: !_submitting,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Delivery email',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) {
                setState(() => _accepted = false);
              },
            ),
            const SizedBox(height: 20),
            if (quote != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Contract price'),
                      Text(
                        'EUR ${quote.priceEur}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Divider(height: 30),
                      const Text('USD wallet charge'),
                      Text(
                        'USD ${quote.amountUsd}',
                        style: const TextStyle(
                          fontSize: 30,
                          color: primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        quote.sufficientBalance
                            ? 'Sufficient wallet balance'
                            : 'Insufficient wallet balance',
                        style: TextStyle(
                          color: quote.sufficientBalance
                              ? Colors.green
                              : Colors.red,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Verified FX. Price and stock '
                        'must be checked again before payment.',
                      ),
                    ],
                  ),
                ),
              ),
            CheckboxListTile(
              value: _accepted,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'I confirm the customer, email '
                'and USD wallet charge.',
              ),
              onChanged: _submitting
                  ? null
                  : (value) {
                      setState(() => _accepted = value == true);
                    },
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _canReview ? _review : null,
              child: Text(
                _submitting
                    ? 'Processing...'
                    : 'Confirm & Pay USD ${quote?.amountUsd ?? ""}',
              ),
            ),
            const SizedBox(height: 12),
            if (!MovistarPaymentRepository.paymentEnabled)
              const Text(
                'Mobile payment is not enabled yet.',
                textAlign: TextAlign.center,
              ),
          ],
        ],
      ),
    );
  }
}
