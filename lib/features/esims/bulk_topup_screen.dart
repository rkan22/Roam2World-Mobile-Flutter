import 'package:flutter/material.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../packages/package_catalog.dart';
import '../packages/packages_repository.dart';
import '../checkout/tsim_ota_repository.dart';

class BulkTopupScreen extends StatefulWidget {
  const BulkTopupScreen({super.key});

  @override
  State<BulkTopupScreen> createState() => _BulkTopupScreenState();
}

class _BulkTopupScreenState extends State<BulkTopupScreen> {
  final _api = ApiClient();
  final _catalog = PackagesRepository();
  final _rows = TextEditingController();
  final _customer = TextEditingController();
  List<MobilePackage> _packages = [];
  MobilePackage? _package;
  String _provider = 'worldmove';
  String? _message;
  bool _busy = false;
  List<String> _validated = [];
  String? _batch;
  String? _dailyToken;
  String? _dailyTotal;
  DateTime? _dailyQuotedAt;
  bool get _daily => _provider == 'kpn_daily' || _provider == 'turkey_daily';
  static const _dailyPendingKey = 'worldmove_daily_bulk_unconfirmed_v1';
  bool _submitted = false;
  List<TsimOtaQuote> _otaQuotes = [];
  String _paymentMethod = 'cash';
  static const _pendingKey = 'pluscell_bulk_unconfirmed_v1';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _rows.dispose();
    _customer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _busy = true; _message = null; });
    try {
      final profile = await TokenStorage().readProfile();
      if (!const ['reseller', 'dealer'].contains(profile?['role'])) {
        throw StateError('Partner account required.');
      }
      final catalog = await _catalog.fetchPackages(
        packageType: 'simcard', forceRefresh: true,
      );
      if (_catalog.lastFetchUsedStale) throw StateError('Live catalog unavailable.');
      if (!mounted) return;
      setState(() {
        _packages = catalog.packages.where((p) =>
          p.provider.toLowerCase() == (_daily ? 'worldmove' : _provider) &&
          p.canPurchase && p.price.isFinite && p.price > 0 &&
          (_daily ? _dailySkuMatches(p.id) :
            p.worldmoveDailyDays == null &&
            !p.id.toUpperCase().contains('10MAX') &&
            !p.id.toUpperCase().startsWith('WM-EU-B-10GB'))).toList();
        _package = null;
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Unable to load verified packages.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _dailySkuMatches(String id) {
    final sku = id.toUpperCase();
    final prefix = _provider == 'kpn_daily' ? 'WM-EU-B-10GB' : 'WM-TR-10MAX';
    final days = _provider == 'kpn_daily' ? [7, 10, 15, 20, 30] : [5, 10, 15, 20, 30];
    return days.any((day) => sku == '$prefix-${day}D');
  }

  void _reset() {
    _dailyToken = null;
    _dailyTotal = null;
    _dailyQuotedAt = null;
    _validated = [];
    _otaQuotes = [];
    _batch = null;
    _message = null;
  }

  List<String> _parse() {
    final cards = _rows.text.split(RegExp(r'[\s,;]+')).where((s) => s.isNotEmpty).toList();
    final pattern = _provider != 'tsim' ? RegExp(r'^\d{20}$') : RegExp(r'^\d{19,20}$');
    if (cards.isEmpty || cards.length > 100 ||
        cards.toSet().length != cards.length ||
        cards.any((s) => !pattern.hasMatch(s))) {
      throw const FormatException('Enter 1–100 distinct valid SIM numbers.');
    }
    return cards;
  }

  Future<void> _validate() async {
    if (_busy || _submitted || _package == null) return;
    setState(() { _busy = true; _reset(); });
    try {
      final cards = _parse();
      final package = _package!;
      if (_provider == 'tsim') {
        final client = int.tryParse(_customer.text.trim()) ?? 0;
        if (client <= 0) throw const FormatException('Enter a registered customer ID.');
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(_pendingKey) != null) {
          throw const FormatException('An earlier Pluscell batch needs reconciliation. Review the saved reference with support before clearing it.');
        }
        final quotes = <TsimOtaQuote>[];
        final ota = TsimOtaRepository();
        for (final card in cards) {
          final quote = await ota.preview(iccid: card, sku: package.id, clientId: client);
          TsimOtaRepository.cents(quote);
          quotes.add(quote);
        }
        if (quotes.map((q) => q.inventoryId).toSet().length != quotes.length) {
          throw const FormatException('Duplicate inventory identity.');
        }
        final cents = quotes.fold<int>(0, (sum, q) => sum + TsimOtaRepository.cents(q));
        if (mounted) setState(() {
          _otaQuotes = quotes;
          _message = 'Individual quotes verified: USD ${(cents / 100).toStringAsFixed(2)}. Combined funds are not reserved. Processing is sequential; a partial batch is possible.';
        });
      } else {
        if (_daily && (await SharedPreferences.getInstance()).getString(_dailyPendingKey) != null) {
          throw const FormatException('Previous daily batch requires reconciliation. Review the saved reference before continuing.');
        }
        final requestedAt = DateTime.now();
        final body = await _api.post<Map<String, dynamic>>(
          '/api/v1/mobile/worldmove/bulk-topup/',
          data: {'validate_only': true, if (_daily) 'customer_payment_method': _paymentMethod, 'items': cards.map((card) =>
            {'simNum': card, 'wmproductId': package.id}).toList()},
          parser: (value) => Map<String, dynamic>.from(value as Map),
        );
        final results = body['results'];
        final batch = body['batch_id'];
        if (body['success'] != true || results is! List ||
            results.length != cards.length || batch is! String || batch.isEmpty ||
            results.asMap().entries.any((entry) {
              final row = entry.value;
              return row is! Map || row['status'] != 'valid' ||
                row['simNum'] != cards[entry.key] || row['wmproductId'] != (_daily ? package.id.toUpperCase() : package.id);
            })) {
          throw const FormatException('One or more SIM/package combinations failed validation.');
        }
        final token = body['daily_quote_token'];
        final total = body['quoted_total_usd']?.toString();
        if (_daily && (token is! String || token.isEmpty || total == null ||
            !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(total) ||
            !(double.tryParse(total)?.isFinite ?? false) || double.parse(total) <= 0)) {
          throw const FormatException('Missing verified daily quote. No payment submitted.');
        }
        if (mounted) setState(() {
          _dailyToken = _daily ? token as String : null;
          _dailyTotal = _daily ? total : null;
          _dailyQuotedAt = _daily ? requestedAt : null;
          _validated = cards;
          _batch = batch;
          _message = _daily ? 'Verified total: USD $_dailyTotal for ${cards.length} SIMs. Quote expires in 10 minutes. Partial completion is possible.' : 'Compatibility verified for ${cards.length} SIMs. Catalog prices are estimates; backend determines the actual debit.';
        });
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Validation failed. No paid request was sent.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _submitted) return;
    if (_provider == 'tsim') {
      await _submitOta();
      return;
    }
    if (_batch == null) return;
    if (_daily && !_dailyQuoteFresh()) {
      setState(() { _reset(); _message = 'Quote expired. Validate again.'; });
      return;
    }
    final package = _package!;
    final cards = List<String>.of(_validated);
    final batch = _batch!;
    setState(() => _busy = true);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm bulk top-up'),
        content: Text(_daily ? '${cards.length} SIMs · ${package.name}\nVerified total USD $_dailyTotal. Individual charges; partial completion is possible.' : '${cards.length} SIMs · ${package.name}\nEstimated ${package.currency} ${(package.price * cards.length).toStringAsFixed(2)}. Actual debit is calculated by the server.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (!mounted) return;
    if (accepted != true) {
      setState(() => _busy = false);
      return;
    }
    if (_daily && !_dailyQuoteFresh()) {
      setState(() { _busy = false; _reset(); _message = 'Quote expired. Validate again.'; });
      return;
    }
    setState(() => _submitted = true);
    try {
      if (_daily) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(_dailyPendingKey) != null || !await prefs.setString(_dailyPendingKey, batch)) {
          throw StateError('Unable to persist daily batch reference.');
        }
      }
      final body = await _api.post<Map<String, dynamic>>(
        '/api/v1/mobile/worldmove/bulk-topup/',
        data: {'validate_only': false, 'batch_id': batch,
          if (_daily) 'daily_quote_token': _dailyToken,
          if (_daily) 'customer_payment_method': _paymentMethod,
          'items': cards.map((card) => {'simNum': card, 'wmproductId': package.id}).toList()},
        parser: (value) => Map<String, dynamic>.from(value as Map),
      );
      final rows = body['results'];
      if (mounted) setState(() => _message = rows is List
        ? rows.whereType<Map>().map((row) {
          final sim = '${row['simNum'] ?? ''}';
          final masked = sim.length > 6 ? sim.substring(sim.length - 6) : sim;
          return 'SIM …$masked: ${row['status'] ?? 'unknown'} · Order ${row['local_order_id'] ?? row['order_id'] ?? '—'}';
        }).join('\n') + '\nCheck Orders for final reconciliation. Do not resubmit.'
        : 'Outcome unconfirmed. Check Orders before any new request.');
    } catch (_) {
      if (mounted) setState(() => _message = 'Outcome unconfirmed. Check Orders. Do not resubmit.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _dailyQuoteFresh() => _dailyToken != null && _dailyQuotedAt != null &&
      DateTime.now().difference(_dailyQuotedAt!) < const Duration(minutes: 9, seconds: 30);

  Future<void> _submitOta() async {
    if (_otaQuotes.isEmpty) return;
    final quotes = List<TsimOtaQuote>.of(_otaQuotes);
    final method = _paymentMethod;
    final cents = quotes.fold<int>(0, (sum, q) => sum + TsimOtaRepository.cents(q));
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final previous = prefs.getString(_pendingKey);
      if (previous != null) {
        if (mounted) setState(() => _message = 'Previous operation requires support reconciliation: $previous');
        return;
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Confirm Pluscell top-ups'),
        content: Text('${quotes.length} SIMs · Maximum USD ${(cents / 100).toStringAsFixed(2)} at confirmed prices. Each card is charged separately. Partial completion is possible. The batch stops on any unconfirmed response.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ));
      if (!mounted || confirmed != true) return;
      setState(() => _submitted = true);
      final ota = TsimOtaRepository();
      final results = <String>[];
      for (var index = 0; index < quotes.length; index++) {
        final quote = quotes[index];
        final reference = TsimOtaRepository.newReference();
        final masked = quote.iccid.substring(quote.iccid.length - 6);
        if (!await prefs.setString(_pendingKey, reference)) {
          throw StateError('Unable to persist checkout reference.');
        }
        try {
          final id = await ota.pay(quote, reference, method);
          results.add('SIM …$masked: submitted for reconciliation · Order $id · $reference');
          if (!await prefs.remove(_pendingKey)) {
            throw StateError('Unable to update saved reference.');
          }
        } catch (_) {
          results.add('SIM …$masked: unconfirmed · $reference');
          results.add('${quotes.length - index - 1} remaining SIMs not submitted. Contact support with the reference. Do not retry.');
          if (mounted) setState(() => _message = results.join('\n'));
          return;
        }
        if (mounted) setState(() => _message = results.join('\n'));
      }
      if (mounted) setState(() => _message = [...results, 'Requests submitted; final supplier results require reconciliation. Do not repeat the batch.'].join('\n'));
    } catch (_) {
      if (mounted) setState(() => _message = 'Batch stopped. Check saved reference and contact support before retrying.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reviewSavedReference() async {
    final prefs = await SharedPreferences.getInstance();
    final key = _daily ? _dailyPendingKey : _pendingKey;
    final reference = prefs.getString(key);
    if (!mounted) return;
    if (reference == null) {
      setState(() => _message = 'No unresolved local reference.');
      return;
    }
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Unconfirmed checkout'),
      content: SelectableText('$reference\nOnly clear this reference after support has confirmed the financial and supplier outcome. Clearing does not cancel or refund any order.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep reference')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Support confirmed')),
      ],
    ));
    if (!mounted || confirmed != true || _busy) return;
    if (await prefs.remove(key) && mounted) {
      setState(() { _submitted = false; _reset(); _rows.clear(); });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Bulk Top-up')),
      body: ListView(padding: WorkspaceLayout.pagePadding(context, maxWidth: 760), children: [
        const WorkspaceSection(title: '1. Select provider and package', icon: Icons.inventory_2_outlined, subtitle: 'Choose the plan to load onto your physical SIMs.'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _provider,
          items: const [
            DropdownMenuItem(value: 'worldmove', child: Text('Fixed data SIM')),
            DropdownMenuItem(value: 'kpn_daily', child: Text('KPN Daily SIM')),
            DropdownMenuItem(value: 'turkey_daily', child: Text('Turkey Premium Daily SIM')),
            DropdownMenuItem(value: 'tsim', child: Text('Pluscell')),
          ],
          onChanged: _busy || _submitted ? null : (v) {
            if (v == null) return;
            setState(() { _provider = v; _packages = []; _package = null; _reset(); });
            _load();
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<MobilePackage>(
          key: ValueKey(_provider),
          initialValue: _package,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Package'),
          items: _packages.map((p) => DropdownMenuItem(value: p,
            child: Text('${p.name} · ${p.currency} ${p.price.toStringAsFixed(2)}', overflow: TextOverflow.ellipsis))).toList(),
          onChanged: _busy || _submitted ? null : (p) => setState(() { _package = p; _reset(); }),
        ),
        const SizedBox(height: 12),
        const WorkspaceSection(title: '2. Enter SIM numbers', icon: Icons.sim_card_outlined, subtitle: 'Enter up to 100 distinct ICCIDs.'),
        const SizedBox(height: 12),
        TextField(controller: _rows, minLines: 5, maxLines: 10,
          enabled: !_busy && !_submitted,
          onChanged: (_) => setState(_reset),
          decoration: const InputDecoration(labelText: 'SIM numbers (one per line)')),
        if (_provider == 'tsim') TextField(controller: _customer,
          keyboardType: TextInputType.number, enabled: !_busy && !_submitted,
          onChanged: (_) => setState(_reset),
          decoration: const InputDecoration(labelText: 'Registered customer ID')),
        if (_provider == 'tsim' || _daily) ...[
          DropdownButtonFormField<String>(
            initialValue: _paymentMethod,
            decoration: const InputDecoration(labelText: 'Customer payment method'),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('Cash')),
              DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
              DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
            ],
            onChanged: _busy || _submitted ? null : (value) {
              if (value != null) setState(() { _paymentMethod = value; _reset(); });
            },
          ),
          TextButton(onPressed: _busy ? null : _reviewSavedReference,
            child: const Text('Review saved checkout reference')),
        ],
        const SizedBox(height: 12),
        const WorkspaceSection(title: '3. Review and confirm', icon: Icons.verified_outlined, subtitle: 'Validate all cards before approving payment.'),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _busy || _submitted || _package == null ? null : _validate,
          child: const Text('Validate')),
        FilledButton(onPressed: _busy || _submitted || (_provider == 'tsim' ? _otaQuotes.isEmpty : _batch == null) ? null : _submit,
          child: const Text('Confirm top-up')),
        if (_busy) const LinearProgressIndicator(),
        if (_message != null) SelectableText(_message!),
        if (_submitted) TextButton(onPressed: _busy ? null : () => context.go('/orders'),
          child: const Text('Check Orders')),
      ]),
    ),
  );
}
