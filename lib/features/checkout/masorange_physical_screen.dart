import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../packages/package_catalog.dart';

class MasOrangePhysicalScreen extends StatefulWidget {
  const MasOrangePhysicalScreen({
    super.key,
    required this.package,
    required this.clientId,
    this.initialIccid,
    this.preRegistrationProof,
  });
  final String? initialIccid, preRegistrationProof;
  final MobilePackage package;
  final int clientId;
  @override
  State<MasOrangePhysicalScreen> createState() =>
      _MasOrangePhysicalScreenState();
}

class _MasOrangePhysicalScreenState extends State<MasOrangePhysicalScreen> {
  final _api = ApiClient();
  final _storage = TokenStorage();
  final _iccid = TextEditingController();
  bool _busy = false;
  String _stage = 'verify';
  String? _proof, _scope, _message, _reference;
  int? _inventory, _draft;
  DateTime? _verifiedAt;
  double? _price;
  String? _preRegistrationProof;

  @override
  void initState() {
    super.initState();
    _iccid.text = widget.initialIccid ?? '';
    _preRegistrationProof = widget.preRegistrationProof;
    if (_preRegistrationProof != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _run(); });
    }
  }

  @override
  void dispose() {
    _iccid.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> data) =>
      _api.post<Map<String, dynamic>>(
        '/api/v1/tiekom/physical-sim/$path',
        data: data,
        parser: (body) => Map<String, dynamic>.from(body as Map),
      );

  int _id(dynamic value) => int.tryParse('$value') ?? 0;

  Future<void> _run() async {
    if (_busy || !const ['verify', 'review'].contains(_stage)) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final p = widget.package;
      final client = widget.clientId;
      if (!p.canPurchase ||
          p.provider != 'tiekom' ||
          p.packageType != 'simcard' ||
          !const ['ALV1', 'ALV2', 'ALV3'].contains(p.id) ||
          client <= 0) {
        throw StateError('Unavailable package.');
      }
      if (_stage == 'verify') {
        final iccid = _iccid.text.trim();
        if (!RegExp(r'^[0-9]{19}$').hasMatch(iccid)) {
          _message = 'Enter exactly 19 digits.';
          return;
        }
        final profile = await _storage.readProfile();
        final owner = profile?['id'] ?? profile?['user_id'];
        if (owner == null || owner.toString().isEmpty)
          throw StateError('Account unavailable.');
        _scope = 'tiekom-physical:$owner:$client:${p.id}';
        final previous = await _storage.readPendingActivation(_scope!);
        if (previous != null) {
          _reference = previous;
          _stage = 'unknown';
          return;
        }
        final preProof = _preRegistrationProof;
        _preRegistrationProof = null;
        final registration = await _post('iccid-verifica/', {
          'iccid': iccid,
          'client_id': client,
          'supplier_code': p.id,
          if (preProof != null) 'registration_proof': preProof,
        });
        final inventory = _id(registration['inventory_id']);
        final proof = registration['registration_proof'];
        if (registration['success'] != true ||
            registration['registration_checked'] != true ||
            registration['supplier_code'] != p.id ||
            inventory <= 0 ||
            registration['checkout_enabled'] != false ||
            registration['supplier_activation_sent'] != false ||
            registration['supplier_registered'] != false ||
            registration['can_continue_to_checkout'] != true ||
            proof is! String ||
            proof.isEmpty) {
          _message =
              'SIM registration or ownership could not be verified. No activation sent.';
          return;
        }
        if (preProof != null) {
          final seconds = int.tryParse('${registration['verification_checked_at']}');
          if (seconds == null) throw StateError('Verification timestamp missing.');
          final checked = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
          final age = DateTime.now().difference(checked);
          if (age.isNegative || age.inSeconds >= 300) throw StateError('Verification expired.');
          _verifiedAt = checked;
        } else {
          _verifiedAt = DateTime.now();
        }
        final quote = await _post('checkout-preview/', {
          'inventory_id': inventory,
          'client_id': client,
          'supplier_code': p.id,
        });
        final product = quote['product'];
        final price = double.tryParse('${quote['selling_price']}');
        if (quote['success'] != true ||
            quote['checkout_enabled'] != false ||
            quote['supplier_activation_sent'] != false ||
            _id(quote['inventory_id']) != inventory ||
            _id(quote['client_id']) != client ||
            product is! Map ||
            product['type'] != 'simcard' ||
            quote['currency'] != 'EUR' ||
            price == null ||
            !price.isFinite ||
            price <= 0 ||
            p.currency != 'EUR' ||
            (price - p.price).abs() >= .005) {
          throw StateError('Price or ownership not verified.');
        }
        _inventory = inventory;
        _proof = proof;
        _price = price;
        _stage = 'review';
      } else {
        if (_verifiedAt == null ||
            DateTime.now().difference(_verifiedAt!).inSeconds >= 300) {
          _stage = 'verify';
          _proof = null;
          _message = 'Verification expired. Verify again.';
          return;
        }
        final random = Random.secure();
        _reference =
            'TIE-C-' +
            List.generate(
              24,
              (_) => random.nextInt(16).toRadixString(16),
            ).join();
        _stage = 'unknown';
        await _storage.savePendingActivation(_scope!, _reference!);
        final result = await _post('draft/', {
          'inventory_id': _inventory,
          'client_id': client,
          'supplier_code': p.id,
          'client_order_id': _reference,
          'registration_proof': _proof,
        });
        final draft = _id(result['draft_id']);
        if (result['success'] != true ||
            draft <= 0 ||
            result['checkout_enabled'] != false ||
            result['funds_reserved'] != false) {
          throw StateError('Draft outcome unknown.');
        }
        _draft = draft;
        _stage = 'saved';
      }
    } catch (_) {
      _message =
          'Verification failed or request outcome is uncertain. Check existing drafts before retrying.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('MasOrange Physical SIM')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          widget.package.name,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _iccid,
          enabled: !_busy && _stage == 'verify',
          keyboardType: TextInputType.number,
          maxLength: 19,
          decoration: const InputDecoration(labelText: 'SIM ICCID (19 digits)'),
        ),
        if (_price != null)
          Text('Verified price: EUR ${_price!.toStringAsFixed(2)}'),
        if (_reference != null) Text('Reference: $_reference'),
        if (_draft != null) Text('Draft #$_draft'),
        const SizedBox(height: 12),
        Text(switch (_stage) {
          'review' =>
            'SIM ownership and registration checked. Create a draft only; no payment.',
          'saved' =>
            'Draft saved. No wallet debit or supplier activation was submitted.',
          'unknown' => 'Check existing drafts with support before retrying.',
          _ => 'Verify the registered physical SIM before creating a draft.',
        }),
        if (_message != null)
          Text(
            _message!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 16),
        if (const ['verify', 'review'].contains(_stage))
          FilledButton(
            onPressed: _busy ? null : _run,
            child: Text(
              _stage == 'verify' ? 'Check ICCID' : 'Create order draft',
            ),
          ),
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Back to catalog'),
        ),
      ],
    ),
  );
}
