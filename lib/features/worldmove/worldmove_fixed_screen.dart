import 'package:material_ui/material_ui.dart';
import '../../shared/widgets/b2b_price.dart';
import '../../shared/widgets/currency_switcher_button.dart';

import '../../core/auth/auth_state.dart';
import 'worldmove_fixed_catalog.dart';
import 'worldmove_bulk_screen.dart';

class WorldmoveFixedScreen extends StatefulWidget {
  const WorldmoveFixedScreen({super.key});

  @override
  State<WorldmoveFixedScreen> createState() => _WorldmoveFixedScreenState();
}

class _WorldmoveFixedScreenState extends State<WorldmoveFixedScreen> {
  final _repository = WorldmoveFixedCatalog();
  final _revision = AuthState.instance.sessionRevision;

  List<WorldmoveFixedOffer> _offers = [];

  String _brand = 'All';
  bool _loading = false;
  bool _error = false;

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
        _brand = 'All';
      });
    }
  }

  Future<void> _load() async {
    if (!_valid || _loading) return;

    setState(() {
      _loading = true;
      _error = false;
      _offers = [];
      _brand = 'All';
    });

    try {
      final result = await _repository.fetch();

      if (!_valid) return;

      setState(() => _offers = result);
    } catch (_) {
      if (_valid) {
        setState(() => _error = true);
      }
    } finally {
      if (_valid) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _packages(bool physical) {
    final rows = _offers
        .where(
          (item) =>
              item.physical == physical &&
              (_brand == 'All' || item.brand == _brand),
        )
        .toList();

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error) {
      return Center(
        child: OutlinedButton(
          onPressed: _load,
          child: const Text('Retry catalog'),
        ),
      );
    }

    if (rows.isEmpty) {
      return const Center(child: Text('No available packages'));
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final offer = rows[index];

          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.sim_card_outlined,
                        color: Color(0xFF03A9F4),
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          offer.brand,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),

                      B2BPrice(amount: offer.priceUsd, showOriginal: true),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    offer.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${offer.region} • '
                    '${physical ? "Physical SIM" : "eSIM"}',
                  ),
                  const Divider(),
                  if (physical)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                WorldmoveBulkScreen(initialOffer: offer),
                          ),
                        ),
                        child: const Text('Verify Top-up'),
                      ),
                    ),

                  const Text(
                    'Account-specific price • Preview',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Scaffold(body: Center(child: Text('Session expired.')));
    }

    final brands = {'All', ..._offers.map((item) => item.brand)}.toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Operator Packages'),
          actions: const [CurrencySwitcherButton(), SizedBox(width: 12)],

          bottom: const TabBar(
            tabs: [
              Tab(text: 'eSIM'),
              Tab(text: 'Physical SIM'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<String>(
                initialValue: _brand,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Operator',
                  prefixIcon: Icon(Icons.language),
                ),
                items: [
                  for (final brand in brands)
                    DropdownMenuItem(value: brand, child: Text(brand)),
                ],
                onChanged: _loading
                    ? null
                    : (value) => setState(() {
                        _brand = value ?? 'All';
                      }),
              ),
            ),
            Expanded(
              child: TabBarView(children: [_packages(false), _packages(true)]),
            ),
          ],
        ),
      ),
    );
  }
}
