import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import 'masorange_delivery_repository.dart';

class MasOrangeDeliveryScreen extends StatefulWidget {
  const MasOrangeDeliveryScreen({super.key, required this.orderId});

  final int orderId;

  @override
  State<MasOrangeDeliveryScreen> createState() =>
      _MasOrangeDeliveryScreenState();
}

class _MasOrangeDeliveryScreenState extends State<MasOrangeDeliveryScreen> {
  final _repository = MasOrangeDeliveryRepository();
  final _revision = AuthState.instance.sessionRevision;

  Uint8List? _qr;
  Map<String, String> _codes = {};

  bool _busy = false;
  bool _showCodes = false;

  String _message = '';

  bool get _valid =>
      mounted &&
      AuthState.instance.isAuthenticated &&
      AuthState.instance.sessionRevision == _revision;

  @override
  void initState() {
    super.initState();
    AuthState.instance.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    _qr = null;
    _codes = {};
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _qr = null;
        _codes = {};
        _showCodes = false;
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
          _message = 'Verified delivery is not available yet.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _loadQr() => _run(() async {
    setState(() => _qr = null);

    final result = await _repository.fetchQr(widget.orderId);

    if (!_valid) return;

    setState(() => _qr = result);
  });

  Future<void> _loadCodes() => _run(() async {
    setState(() {
      _codes = {};
      _showCodes = false;
    });

    final result = await _repository.fetchPinPuk(widget.orderId);

    if (!_valid) return;

    setState(() {
      _codes = result;
      _showCodes = true;
    });
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('MasOrange eSIM Delivery')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.sim_card_outlined,
                color: Color(0xFF03A9F4),
              ),
              title: Text('Order #${widget.orderId}'),
              subtitle: const Text('Verified delivery'),
            ),
          ),

          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: _busy ? null : _loadQr,
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Get Verified QR'),
          ),

          if (_qr != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(12),
                      child: Image.memory(
                        _qr!,
                        width: 240,
                        height: 240,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            const Text('Invalid QR image'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('Private installation QR'),
                    TextButton(
                      onPressed: () => setState(() => _qr = null),
                      child: const Text('Hide QR'),
                    ),
                  ],
                ),
              ),
            ),

          const SizedBox(height: 16),

          OutlinedButton.icon(
            onPressed: _busy ? null : _loadCodes,
            icon: const Icon(Icons.lock_outline),
            label: const Text('View PIN / PUK'),
          ),

          if (_codes.isNotEmpty && _showCodes)
            Card(
              child: Column(
                children: [
                  for (final entry in _codes.entries)
                    ListTile(
                      title: Text(entry.key.toUpperCase()),
                      trailing: SelectableText(
                        entry.value,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  TextButton(
                    onPressed: () => setState(() {
                      _codes = {};
                      _showCodes = false;
                    }),
                    child: const Text('Hide PIN / PUK'),
                  ),
                ],
              ),
            ),

          if (_busy) const LinearProgressIndicator(),

          if (_message.isNotEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(_message)),
        ],
      ),
    );
  }
}
