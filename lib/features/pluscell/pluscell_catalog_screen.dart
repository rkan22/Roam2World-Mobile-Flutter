import 'package:material_ui/material_ui.dart';
import '../../shared/widgets/currency_switcher_button.dart';
import '../../design_system/components/b2b_operator_card.dart';

import '../../core/auth/auth_state.dart';
import 'pluscell_catalog.dart';
import 'pluscell_catalog_repository.dart';

class PluscellCatalogScreen extends StatefulWidget {
  const PluscellCatalogScreen({super.key});

  @override
  State<PluscellCatalogScreen> createState() => _PluscellCatalogScreenState();
}

class _PluscellCatalogScreenState extends State<PluscellCatalogScreen> {
  final _repository = PluscellCatalogRepository();
  final _revision = AuthState.instance.sessionRevision;

  List<PluscellOffer> _offers = [];

  bool _loading = true;
  String? _error;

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

  void _sessionChanged() {
    if (mounted && !_valid) {
      setState(() {
        _offers = [];
        _loading = false;
        _error = 'Session expired.';
      });
    }
  }

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    super.dispose();
  }

  Future<void> _load() async {
    if (!_valid) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await _repository.fetch();

      if (!_valid) return;

      setState(() => _offers = result.offers);
    } catch (_) {
      if (_valid) {
        setState(() {
          _offers = [];
          _error = 'Pluscell catalog unavailable.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pluscell'),
        actions: [
          const CurrencySwitcherButton(),
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    const Icon(
                      Icons.sim_card_outlined,
                      size: 40,
                      color: Color(0xFF03A9F4),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pluscell Europe',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const Text('eSIM • Account-specific prices'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
            if (!_loading && _error == null && _offers.isEmpty)
              const Text('No packages available.'),

            for (final offer in _offers) ...[
              B2BOperatorCard(
                brand: 'Pluscell',
                name: 'Europe eSIM',
                dataLabel: '${offer.dataGb} GB',
                validityLabel: '${offer.validityDays} Days',
                amount: offer.amountUsd,
                physical: false,
                actionLabel: offer.purchaseEnabled
                    ? 'Mobile checkout pending'
                    : 'Currently unavailable',
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
