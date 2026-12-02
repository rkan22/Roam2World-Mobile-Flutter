import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_state.dart';
import 'masorange_catalog.dart';
import 'masorange_checkout_screen.dart';
import 'masorange_repository.dart';

class MasOrangeCatalogScreen extends StatefulWidget {
  const MasOrangeCatalogScreen({super.key});

  @override
  State<MasOrangeCatalogScreen> createState() => _MasOrangeCatalogScreenState();
}

class _MasOrangeCatalogScreenState extends State<MasOrangeCatalogScreen> {
  final _repository = MasOrangeRepository();
  final _revision = AuthState.instance.sessionRevision;

  List<MasOrangeOffer> _offers = [];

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

  @override
  void dispose() {
    AuthState.instance.removeListener(_sessionChanged);
    super.dispose();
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

  Future<void> _load() async {
    if (!_valid) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await _repository.fetchCatalog();

      if (!_valid) return;

      setState(() => _offers = result.offers);
    } catch (_) {
      if (_valid) {
        setState(() {
          _offers = [];
          _error = 'MasOrange catalog unavailable.';
        });
      }
    } finally {
      if (_valid) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _packages(bool physical) {
    final offers = _offers
        .where((offer) => offer.physical == physical)
        .toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          if (_loading) const LinearProgressIndicator(),

          if (_error != null) Text(_error!),

          if (!_loading && _error == null && offers.isEmpty)
            const Text('No packages available.'),

          for (final offer in offers)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.sim_card_outlined,
                          color: Color(0xFF03A9F4),
                          size: 34,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${offer.dataGb} GB',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text(
                                '${offer.days} Days'
                                ' • ${offer.type}',
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '€${offer.priceEur}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: !_valid || _loading
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      MasOrangeCheckoutScreen(offer: offer),
                                ),
                              ),
                        child: const Text('Continue'),
                      ),
                    ),

                    const Row(
                      children: [
                        Icon(Icons.info_outline, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text('Account-specific price • Preview'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('MasOrange'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.sim_card_outlined), text: 'eSIM'),
              Tab(icon: Icon(Icons.sim_card), text: 'Physical SIM'),
            ],
          ),
        ),
        body: TabBarView(children: [_packages(false), _packages(true)]),
      ),
    );
  }
}
