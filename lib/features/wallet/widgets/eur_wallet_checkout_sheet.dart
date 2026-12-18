import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../eur_wallet_checkout.dart';

enum EurFundingResult { manual, completed }

Future<EurFundingResult?> showEurWalletCheckoutSheet(BuildContext context) =>
    showModalBottomSheet<EurFundingResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => const _EurWalletCheckoutSheet(),
    );

class _EurWalletCheckoutSheet extends StatefulWidget {
  const _EurWalletCheckoutSheet();

  @override
  State<_EurWalletCheckoutSheet> createState() => _EurWalletCheckoutSheetState();
}

class _EurWalletCheckoutSheetState extends State<_EurWalletCheckoutSheet> {
  final _repository = EurWalletCheckoutRepository();
  final _amount = TextEditingController();
  WalletGateway _gateway = WalletGateway.revolut;
  EurWalletCheckout? _pending;
  bool _loading = true;
  bool _busy = false;
  bool _loadFailed = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final pending = await _repository.pending();
      if (!mounted) return;
      setState(() {
        _pending = pending;
        _loadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _message = 'Could not recover payment status. Close and try again.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _launch(EurWalletCheckout checkout) async {
    final opened = await launchUrl(checkout.url, mode: LaunchMode.externalApplication);
    if (!opened) throw StateError('Checkout browser could not be opened.');
  }

  Future<void> _create() async {
    if (_busy || _loading || _loadFailed || _pending != null) return;
    int cents;
    try {
      cents = parseEurTopUpCents(_amount.text);
    } on FormatException catch (error) {
      setState(() => _message = error.message);
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final checkout = await _repository.create(_gateway, cents);
      if (!mounted) return;
      setState(() => _pending = checkout);
      await _launch(checkout);
    } catch (_) {
      if (mounted) {
        // A checkout may have been created before a transport/storage failure.
        // Never retry or mark funds credited automatically.
        setState(() => _message = _pending == null
            ? 'Could not start checkout. Check your wallet or contact support before retrying.'
            : 'Checkout was created, but the browser could not be opened. Use Open checkout.');
        if (_pending == null) {
          setState(() => _loadFailed = true);
          try {
            final recovered = await _repository.pending();
            if (mounted && recovered != null) setState(() {
              _pending = recovered;
              _loadFailed = false;
            });
          } catch (_) {}
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopen() async {
    final checkout = _pending;
    if (checkout == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _launch(checkout);
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not open the checkout browser.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final checkout = _pending;
    if (checkout == null || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final state = await _repository.verify(checkout);
      if (!mounted) return;
      switch (state) {
        case EurWalletPaymentState.completed:
          Navigator.of(context).pop(EurFundingResult.completed);
          return;
        case EurWalletPaymentState.terminalFailure:
          setState(() {
            _pending = null;
            _message = 'Payment was not completed. You can start a new checkout.';
          });
          break;
        case EurWalletPaymentState.pending:
          setState(() => _message = 'Payment is not confirmed yet. Check again after checkout.');
          break;
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'Payment is not confirmed. Check again later; do not pay twice.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _provider(WalletGateway gateway, String image, String label) {
    return ChoiceChip(
      selected: _gateway == gateway,
      onSelected: _busy ? null : (_) => setState(() => _gateway = gateway),
      label: Semantics(
        label: label,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5)),
          child: Image.asset(image, width: 76, height: 23, fit: BoxFit.contain,
            excludeFromSemantics: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final checkout = _pending;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text('Top up EUR wallet', style: theme.textTheme.titleLarge)),
              IconButton(onPressed: _busy ? null : () => Navigator.of(context).pop(),
                tooltip: 'Close', icon: const Icon(Icons.close)),
            ]),
            if (_loading) const Center(child: CircularProgressIndicator())
            else if (checkout != null) ...[
              Text('Payment #${checkout.paymentId} · €${formatEurTopUpCents(checkout.cents)}',
                style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text('Complete payment in the browser, return here, then check payment. Your balance updates only after server verification.'),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _busy ? null : _verify,
                icon: const Icon(Icons.verified_outlined), label: const Text('Check payment')),
              OutlinedButton.icon(onPressed: _busy ? null : _reopen,
                icon: const Icon(Icons.open_in_new), label: const Text('Open checkout')),
            ] else if (!_loadFailed) ...[
              const Text('Choose a payment provider and amount. Checkout opens in your browser.'),
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: [
                _provider(WalletGateway.revolut, 'assets/images/dashboard/payment_revolut.png', 'Revolut Pay'),
                _provider(WalletGateway.stripe, 'assets/images/dashboard/payment_stripe.png', 'Stripe'),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: [
                for (final amount in [50, 100, 200, 500])
                  ActionChip(label: Text('€$amount'), onPressed: _busy ? null : () {
                    _amount.text = '$amount';
                    setState(() => _message = null);
                  }),
              ]),
              const SizedBox(height: 12),
              TextField(controller: _amount, enabled: !_busy,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount', prefixText: '€ ')),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _busy ? null : _create,
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF03A9F4),
                  foregroundColor: const Color(0xFF092B40)),
                icon: const Icon(Icons.open_in_new), label: const Text('Continue to payment')),
              TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(EurFundingResult.manual),
                child: const Text('Manual funding request')),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_message != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_message!, style: theme.textTheme.bodyMedium),
            ),
          ],
        ),
      ),
    );
  }
}
