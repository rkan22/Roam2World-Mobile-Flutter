import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';
import '../../../core/routing/app_role.dart';

class CXTravelV2Review extends StatefulWidget {
  const CXTravelV2Review({super.key, required this.role});
  final AppRole role;
  @override
  State<CXTravelV2Review> createState() => _CXTravelV2ReviewState();
}

class _CXTravelV2ReviewState extends State<CXTravelV2Review> {
  late Future<Map?> _review;
  @override
  void initState() { super.initState(); _review = _load(); }
  Future<Map?> _load() async {
    final admin = widget.role == AppRole.admin;
    final path = admin ? '/api/v1/admin/cxtravel/staging/' : widget.role == AppRole.dealer ? '/api/v1/cxtravel/dealer-catalog-preview/' : '/api/v1/cxtravel/reseller-pricing-catalog/';
    return ApiClient().get<Map?>(path, parser: (body) {
      if (body is! Map) return null;
      final value = body[admin ? 'v2_review_catalog' : 'v2_review'];
      if (body['v2_review_invalid'] == true || (value is Map && value['status'] == 'invalid_revision')) throw StateError('Invalid review');
      return value is Map && value['checkout_enabled'] == false ? value : null;
    });
  }
  @override
  Widget build(BuildContext context) => FutureBuilder<Map?>(future: _review, builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const SizedBox.shrink();
    if (snapshot.hasError) return TextButton(onPressed: () => setState(() { _review = _load(); }), child: const Text('Catalog review unavailable — retry'));
    final review = snapshot.data;
    if (review == null) return const SizedBox.shrink();
    final raw = review['products'];
    final rows = (raw is Map ? raw.values : raw is List ? raw : const []).whereType<Map>().where((row) => row['checkout_enabled'] == false && row['catalog_visible'] == false).toList();
    return ExpansionTile(title: Text('CXTravel catalog review (${rows.length})'), subtitle: const Text('Not for sale'), children: [
      Text('Revision: ${review['revision']}'),
      TextButton(onPressed: () => setState(() { _review = _load(); }), child: const Text('Refresh review')),
      for (final row in rows) ListTile(title: Text('${row['name']}'), subtitle: Text('${row['duration_days']} days · ${row['data_description'] ?? row['flow'] ?? ''}'), trailing: Text(widget.role == AppRole.admin ? '${row['price_cny'] ?? '—'} CNY' : '${row[widget.role == AppRole.dealer ? 'dealer_price_eur' : 'reseller_buy_price_eur'] ?? '—'} EUR')),
    ]);
  });
}
