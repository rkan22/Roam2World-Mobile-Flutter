import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import 'worldmove_fixed_catalog.dart';
import 'worldmove_bulk_repository.dart';

class WorldmoveBulkScreen extends StatefulWidget {
  const WorldmoveBulkScreen({super.key, this.initialOffer});

  final WorldmoveFixedOffer? initialOffer;

  @override
  State<WorldmoveBulkScreen> createState() => _WorldmoveBulkScreenState();
}

class _WorldmoveBulkScreenState extends State<WorldmoveBulkScreen> {
  final _catalog = WorldmoveFixedCatalog();
  final _repository = WorldmoveBulkRepository();
  final _controller = TextEditingController();
  final _revision = AuthState.instance.sessionRevision;

  List<WorldmoveFixedOffer> _offers = [];
  String? _selected;

  bool _busy = false;
  String _message = '';

  Map<String, dynamic>? _preview;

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
    _controller.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _offers = [];
        _selected = null;
        _preview = null;
        _controller.clear();
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!_valid || _busy) return;

    setState(() {
      _busy = true;
      _preview = null;
      _message = '';
    });

    try {
      await action();
    } catch (_) {
      if (_valid) {
        setState(() {
          _message = 'Validation unavailable. Check SIMs and prices.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _load() => _run(() async {
    final result = await _catalog.fetch();

    if (!_valid) return;

    final offers = result.where((item) => item.physical).toList();

    setState(() {
      _offers = offers;

      final initial = widget.initialOffer?.id;

      _selected = offers.any((item) => item.id == initial) ? initial : null;
    });
  });

  Future<void> _verify() => _run(() async {
    final offer = _offers.firstWhere((item) => item.id == _selected);

    final iccids = WorldmoveBulkRepository.parseIccids(_controller.text);

    final result = await _repository.preview(iccids: iccids, offer: offer);

    if (!_valid) return;

    setState(() => _preview = result);
  });

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final preview = _preview;

    return Scaffold(
      appBar: AppBar(title: const Text('SIM Top-up')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey(_selected),
            initialValue: _selected,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Operator package',
              prefixIcon: Icon(Icons.sim_card_outlined),
            ),
            items: [
              for (final offer in _offers)
                DropdownMenuItem(
                  value: offer.id,
                  child: Text(
                    '${offer.brand} • ${offer.name}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    _selected = value;
                    _preview = null;
                  }),
          ),

          const SizedBox(height: 16),

          TextField(
            controller: _controller,
            enabled: !_busy,
            minLines: 5,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'SIM ICCIDs',
              hintText: 'One ICCID per line',
              helperText: '1–100 SIM cards • 20 digits each',
              alignLabelWithHint: true,
            ),
            onChanged: (_) {
              setState(() => _preview = null);
            },
          ),

          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: _busy || _selected == null ? null : _verify,
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Verify SIMs & Prices'),
          ),

          if (_busy) const LinearProgressIndicator(),

          if (_message.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(_message)),

          if (preview != null) ...[
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Verified SIM cards'),
                    trailing: Text(
                      "${preview['valid_count']}"
                      "/${preview['count']}",
                    ),
                  ),

                  if (preview['success'] == true)
                    ListTile(
                      title: const Text('Total USD'),
                      trailing: Text(
                        "\$${preview['quoted_total_usd']}",
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Preview only. No wallet debit '
                      'or supplier purchase.',
                    ),
                  ),
                ],
              ),
            ),

            for (final raw in preview['results'] as List)
              if (raw is Map)
                Card(
                  child: ListTile(
                    leading: Icon(
                      raw['success'] == true
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded,
                      color: raw['success'] == true
                          ? Colors.green
                          : Colors.orange,
                    ),
                    title: Text('${raw['simNum']}'),
                    subtitle: Text('${raw['status']}'),
                    trailing: raw['success'] == true
                        ? Text("\$${raw['quoted_charge_usd']}")
                        : null,
                  ),
                ),
          ],
        ],
      ),
    );
  }
}
