import 'package:material_ui/material_ui.dart';

import '../llamaya_stock_repository.dart';

class LlamayaStockSelector extends StatefulWidget {
  const LlamayaStockSelector({
    super.key,
    required this.onSelected,
    this.selectedIccid,
  });

  final ValueChanged<String?> onSelected;
  final String? selectedIccid;

  @override
  State<LlamayaStockSelector> createState() => _LlamayaStockSelectorState();
}

class _LlamayaStockSelectorState extends State<LlamayaStockSelector> {
  final _repository = LlamayaStockRepository();

  late Future<List<String>> _stock;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selectedIccid;
    _stock = _repository.fetchAvailableStock();
  }

  void _reload() {
    widget.onSelected(null);

    setState(() {
      _selected = null;
      _stock = _repository.fetchAvailableStock();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
      future: _stock,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;

        final items = snapshot.data ?? const <String>[];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Physical SIM stock',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                ),
                IconButton(
                  onPressed: loading ? null : _reload,
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'Refresh stock',
                ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (!loading && snapshot.hasError)
              const Text('SIM stock could not be loaded.'),
            if (!loading && !snapshot.hasError && items.isEmpty)
              const Text('No available physical SIM in your stock.'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey(_stock),
              initialValue: items.contains(_selected) ? _selected : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select SIM ICCID',
                prefixIcon: Icon(Icons.sim_card_outlined),
              ),
              items: items
                  .map(
                    (iccid) => DropdownMenuItem(
                      value: iccid,
                      child: Text(iccid, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: loading || items.isEmpty
                  ? null
                  : (value) {
                      setState(() => _selected = value);
                      widget.onSelected(value);
                    },
              validator: (value) => value == null || !items.contains(value)
                  ? 'Select an available SIM'
                  : null,
            ),
            const SizedBox(height: 8),
            Text('${items.length} available SIM cards'),
          ],
        );
      },
    );
  }
}
