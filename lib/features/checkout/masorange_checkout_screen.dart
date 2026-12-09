import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../packages/package_catalog.dart';

class MasOrangeCheckoutScreen extends StatefulWidget {
  const MasOrangeCheckoutScreen({
    super.key,
    required this.package,
    required this.clientId,
  });
  final MobilePackage package;
  final int clientId;

  @override
  State<MasOrangeCheckoutScreen> createState() =>
      _MasOrangeCheckoutScreenState();
}

class _MasOrangeCheckoutScreenState extends State<MasOrangeCheckoutScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  String _stage = 'review';
  String? _error, _scope, _reference;
  int? _order;
  double? _eur, _usd;
  bool _busy = false;
  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> data) =>
      _api.post<Map<String, dynamic>>(
        '/api/v1/tiekom/$path',
        data: data,
        parser: (body) => Map<String, dynamic>.from(body as Map),
      );
  int _id(dynamic value) => int.tryParse('$value') ?? 0;

  Future<void> _run() async {
    if (_busy || _stage == 'unknown' || _stage == 'submitted') return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sku = widget.package.id;
      final client = widget.clientId;
      if (!widget.package.canPurchase ||
          widget.package.provider != 'tiekom' ||
          widget.package.packageType != 'esim' ||
          !const ['ALV1eSIM', 'ALV2eSIM', 'ALV3eSIM'].contains(sku) ||
          client <= 0) {
        throw StateError('Package is unavailable.');
      }
      if (_stage == 'review') {
        final profile = await _storage.readProfile();
        final owner = profile?['id'] ?? profile?['user_id'];
        if (owner == null || owner.toString().isEmpty)
          throw StateError('Account unavailable.');
        _scope = 'tiekom:$owner:$client:$sku';
        final previous = await _storage.readPendingActivation(_scope!);
        if (previous != null) {
          _stage = 'unknown';
          throw StateError('Previous reference $previous requires review.');
        }
        final q = await _post('esim/checkout-preview/', {
          'client_id': client,
          'supplier_code': sku,
          'include_finance_preview': true,
        });
        final product = q['product'];
        final finance = q['finance_preview'];
        final eur = double.tryParse('${q['selling_price']}');
        final usd = finance is Map
            ? double.tryParse('${finance['proposed_wallet_charge_usd']}')
            : null;
        final blockers = finance is Map ? finance['blockers'] : null;
        if (q['success'] != true ||
            _id(q['client_id']) != client ||
            product is! Map ||
            product['supplier_code'] != sku ||
            q['currency'] != 'EUR' ||
            eur == null ||
            !eur.isFinite ||
            eur <= 0 ||
            (eur - widget.package.price).abs() >= .005 ||
            usd == null ||
            !usd.isFinite ||
            usd <= 0 ||
            blockers is! List ||
            blockers.any(
              (v) => !const [
                'financial_order_ledger_not_implemented',
                'supplier_paid_idempotency_not_approved',
              ].contains(v),
            ) ||
            q['wallet_charged'] == true ||
            q['funds_reserved'] != false ||
            q['order_created'] != false) {
          throw StateError('Price or balance verification failed.');
        }
        _eur = eur;
        _usd = usd;
        _stage = 'quoted';
      } else if (_stage == 'quoted') {
        final rng = Random.secure();
        _reference =
            'TIE-E-ORDER-' +
            List.generate(24, (_) => rng.nextInt(16).toRadixString(16)).join();
        _stage = 'unknown';
        await _storage.savePendingActivation(_scope!, _reference!);
        final draft = await _post('esim/draft/', {
          'client_id': client,
          'supplier_code': sku,
          'client_order_id': _reference,
        });
        final draftId = _id(draft['draft_id']);
        if (draft['success'] != true ||
            _id(draft['client_id']) != client ||
            draft['supplier_code'] != sku ||
            draftId <= 0)
          throw StateError('Draft unverified.');
        final order = await _post('esim/draft/$draftId/stage-checkout/', {});
        final id = _id(order['order_id']);
        if (order['success'] != true ||
            _id(order['draft_id']) != draftId ||
            id <= 0 ||
            order['order_status'] != 'pending' ||
            order['wallet_debited'] != false ||
            order['supplier_activation_sent'] != false) {
          throw StateError('Pending order unverified.');
        }
        _order = id;
        _stage = 'prepared';
      } else if (_stage == 'prepared') {
        _stage = 'unknown';
        final result = await _post('orders/owned/$_order/esim-fund/', {});
        if (result['success'] != true ||
            _id(result['order_id']) != _order ||
            result['funding_state'] != 'reserved' ||
            result['supplier_activation_sent'] != false) {
          throw StateError('Funding requires reconciliation.');
        }
        _stage = 'funded';
      } else if (_stage == 'funded') {
        _stage = 'unknown';
        final result = await _post(
          'orders/owned/$_order/esim-activate-once/',
          {},
        );
        if (result['success'] != true ||
            _id(result['order_id']) != _order ||
            result['supplier_submission_acknowledged'] != true) {
          throw StateError('Activation requires reconciliation.');
        }
        _stage = 'submitted';
        // Keep persistent reference until support reconciles the QR delivery.
      }
    } catch (_) {
      _error =
          'Request could not be verified. If an order was attempted, check Orders and contact support before retrying.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = switch (_stage) {
      'review' => 'Review price',
      'quoted' => 'Prepare order (no charge)',
      'prepared' => 'Confirm wallet payment',
      'funded' => 'Activate eSIM once',
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('MasOrange eSIM')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            widget.package.name,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (_eur != null)
            Text('Selling price: EUR ${_eur!.toStringAsFixed(2)}'),
          if (_usd != null)
            Text('Estimated wallet debit: USD ${_usd!.toStringAsFixed(2)}'),
          if (_order != null) Text('Order #$_order'),
          if (_reference != null) Text('Reference: $_reference'),
          const SizedBox(height: 16),
          Text(switch (_stage) {
            'prepared' =>
              'Pending payment. Server recalculates and validates funding.',
            'funded' => 'Payment reserved. Activation not submitted.',
            'submitted' =>
              'Activation acknowledged. QR delivery is pending verification.',
            'unknown' =>
              'Outcome requires review. Do not repeat payment or activation.',
            _ => 'Review the server quote before continuing.',
          }),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 20),
          if (action != null)
            FilledButton(onPressed: _busy ? null : _run, child: Text(action)),
          OutlinedButton(
            onPressed: _busy ? null : () => context.go('/orders'),
            child: const Text('View orders'),
          ),
        ],
      ),
    );
  }
}
