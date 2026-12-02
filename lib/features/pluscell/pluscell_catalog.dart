class PluscellOffer {
  const PluscellOffer({
    required this.id,
    required this.name,
    required this.dataGb,
    required this.validityDays,
    required this.amountUsd,
    required this.purchaseEnabled,
  });

  final String id;
  final String name;
  final int dataGb;
  final int validityDays;
  final String amountUsd;
  final bool purchaseEnabled;
}

class PluscellCatalog {
  const PluscellCatalog(this.offers);

  final List<PluscellOffer> offers;

  factory PluscellCatalog.fromResponse(dynamic response) {
    if (response is! Map ||
        response['success'] != true ||
        response['data'] is! List) {
      throw StateError('Pluscell catalog unavailable.');
    }

    final rows = response['data'] as List;
    final counts = <String, int>{};
    final offers = <PluscellOffer>[];

    for (final row in rows.whereType<Map>()) {
      final id = row['id']?.toString() ?? '';
      counts[id] = (counts[id] ?? 0) + 1;
    }

    for (final row in rows.whereType<Map>()) {
      final id = row['id']?.toString() ?? '';

      if (id.isEmpty ||
          counts[id] != 1 ||
          row['channel_dataplan_id'] != id ||
          row['provider'] != 'tsim' ||
          row['operatorId'] != 'balcell' ||
          row['operatorName'] != 'Pluscell' ||
          row['type'] != 'esim' ||
          row['package_type'] != 'esim' ||
          row['currency'] != 'USD' ||
          row['is_price_visible'] != true) {
        continue;
      }

      final amount = row['price']?.toString() ?? '';

      if (!RegExp(r'^[0-9]{1,8}(\.[0-9]{1,2})?$').hasMatch(amount)) {
        continue;
      }

      final price = double.tryParse(amount);
      final gb = int.tryParse('${row['data_gb']}');
      final days = int.tryParse('${row['validity_days']}');

      if (price == null ||
          !price.isFinite ||
          price <= 0 ||
          gb == null ||
          gb <= 0 ||
          days == null ||
          days <= 0) {
        continue;
      }

      offers.add(
        PluscellOffer(
          id: id,
          name: 'Pluscell eSIM $gb GB',
          dataGb: gb,
          validityDays: days,
          amountUsd: amount,
          purchaseEnabled:
              row['purchase_enabled'] == true &&
              row['is_available'] == true &&
              row['stock'] == true &&
              row['governance_available'] != false &&
              row['sales_status'] == 'available',
        ),
      );
    }

    offers.sort((a, b) {
      final result = a.dataGb.compareTo(b.dataGb);
      return result == 0 ? a.validityDays.compareTo(b.validityDays) : result;
    });

    return PluscellCatalog(List.unmodifiable(offers));
  }
}
