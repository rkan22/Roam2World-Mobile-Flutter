import 'package:material_ui/material_ui.dart';
import '../../shared/widgets/b2b_price.dart';

import '../../core/auth/auth_state.dart';

import 'pluscell_operations.dart';
import 'pluscell_line_repository.dart';
import 'pluscell_line_catalog.dart';
import 'pluscell_line_payment_screen.dart';

class PluscellLineScreen extends StatefulWidget {
  const PluscellLineScreen({
    super.key,
    required this.operation,
    this.esimId,
    this.iccid,
  });

  final PluscellOperation operation;
  final int? esimId;
  final String? iccid;

  @override
  State<PluscellLineScreen> createState() => _PluscellLineScreenState();
}

class _PluscellLineScreenState extends State<PluscellLineScreen> {
  final _repository = PluscellLineRepository();
  final _operations = PluscellOperations();
  final _revision = AuthState.instance.sessionRevision;

  List<PluscellStockCard> _stock = [];
  List<PluscellLineOffer> _offers = [];

  int? _inventoryId;

  bool _busy = false;
  bool _locked = true;

  String _message = '';

  Map<String, dynamic>? _result;

  bool get _ota => widget.operation == PluscellOperation.ota;

  int? get _target => _ota ? _inventoryId : widget.esimId;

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
        _stock = [];
        _offers = [];
        _result = null;
        _locked = true;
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
          _locked = true;
          _message =
              'Verification unavailable. '
              'Check the existing order.';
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
      final stock = await _repository.stock();

      if (!_valid) return;

      setState(() => _stock = stock);
    } else {
      await _loadTarget();
    }
  });

  Future<void> _loadTarget() async {
    final target = _target;
    if (target == null) return;

    final offers = await _repository.offers(
      operation: widget.operation,
      targetId: target,
      iccid: widget.iccid,
    );

    if (!_valid || target != _target) return;

    setState(() => _offers = offers);

    await _recoverTarget();
  }

  Future<void> _recoverTarget() async {
    final target = _target;
    if (target == null) return;

    if (_valid) {
      setState(() {
        _locked = true;
        _result = null;
      });
    }

    final result = await _operations.recover(
      operation: widget.operation,
      target: '$target',
    );

    if (!_valid || target != _target) return;

    setState(() {
      _locked = result['pending'] != false;
      _result = _locked ? result : null;
    });
  }

  Future<void> _close() => _run(() async {
    final result = _result;
    final target = _target;

    if (target == null ||
        result == null ||
        !PluscellOperations.canClose(widget.operation, result)) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Close completed operation?'),
        content: const Text('The completed order remains in history.'),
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
      operation: widget.operation,
      target: '$target',
      orderId: result['financial_order_id'] as int,
      confirmed: true,
    );

    if (!_valid) return;

    setState(() {
      _locked = false;
      _result = null;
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
        title: Text(_ota ? 'Pluscell Physical SIM' : 'Renew eSIM'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_ota)
            DropdownButtonFormField<int>(
              initialValue: _inventoryId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select physical SIM',
              ),
              items: [
                for (final card in _stock)
                  DropdownMenuItem(
                    value: card.id,
                    child: Text(card.maskedIccid),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      setState(() {
                        _inventoryId = value;
                        _offers = [];
                        _result = null;
                        _locked = true;
                      });

                      _run(_loadTarget);
                    },
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy || _target == null
                ? null
                : () => _run(_loadTarget),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh Packages'),
          ),
          OutlinedButton(
            onPressed: _busy || _target == null
                ? null
                : () => _run(_recoverTarget),
            child: const Text('Check Existing Order'),
          ),
          if (_locked && _target != null)
            const Text('Check existing operation before continuing.'),
          if (result != null)
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text('Order #${result['financial_order_id']}'),
                    subtitle: Text('${result['order_status']}'),
                  ),
                  if (PluscellOperations.canClose(widget.operation, result))
                    OutlinedButton(
                      onPressed: _busy ? null : _close,
                      child: const Text('Close Completed Order'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          for (final offer in _offers)
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.sim_card_outlined,
                  color: Color(0xFF03A9F4),
                ),

                onTap:
                    _busy ||
                        _locked ||
                        !offer.purchaseEnabled ||
                        _target == null
                    ? null
                    : () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PluscellLinePaymentScreen(
                              operation: widget.operation,
                              targetId: _target!,
                              offer: offer,
                              iccid: widget.iccid,
                            ),
                          ),
                        );

                        if (_valid) {
                          await _run(_loadTarget);
                        }
                      },
                title: Text(offer.name),
                subtitle: Text(
                  offer.purchaseEnabled
                      ? 'Verified price • Continue'
                      : 'Checkout unavailable',
                ),
                trailing: B2BPrice(amount: offer.amountUsd.toString(), currency: 'USD', showOriginal: true),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_message.isNotEmpty) Text(_message),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Select a package to verify the current price.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
