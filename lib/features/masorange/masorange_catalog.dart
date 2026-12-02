class MasOrangeOffer {
  const MasOrangeOffer({
    required this.id,
    required this.dataGb,
    required this.days,
    required this.physical,
    required this.priceEur,
  });

  final String id;
  final int dataGb;
  final int days;
  final bool physical;
  final String priceEur;

  String get name => 'MasOrange $dataGb GB';

  String get type => physical ? 'SIM' : 'eSIM';
}

class MasOrangeCatalog {
  const MasOrangeCatalog(this.offers);

  final List<MasOrangeOffer> offers;

  static int cents(String amount) {
    if (!RegExp(r'^[0-9]{1,8}(\.[0-9]{1,2})?$').hasMatch(amount)) {
      throw StateError('Invalid EUR price.');
    }

    final parts = amount.split('.');

    final value =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);

    if (value <= 0) {
      throw StateError('Invalid EUR price.');
    }

    return value;
  }

  factory MasOrangeCatalog.fromResponse(dynamic response) {
    if (response is! Map ||
        response['success'] != true ||
        response['provider'] != 'tiekom' ||
        response['checkout_enabled'] != false ||
        response['data'] is! List) {
      throw StateError('MasOrange catalog unavailable.');
    }

    final rows = response['data'] as List;

    final counts = <String, int>{};

    for (final row in rows.whereType<Map>()) {
      final id = '${row['id'] ?? ''}';
      counts[id] = (counts[id] ?? 0) + 1;
    }

    final offers = <MasOrangeOffer>[];

    for (final row in rows.whereType<Map>()) {
      final id = '${row['id'] ?? ''}';
      final kind = row['package_type'];
      final price = '${row['selling_price'] ?? ''}';

      final gb = int.tryParse('${row['data_gb']}');

      if (id.isEmpty ||
          counts[id] != 1 ||
          row['supplier_code'] != id ||
          row['provider'] != 'tiekom' ||
          row['brand'] != 'MasOrange' ||
          !const {'esim', 'simcard'}.contains(kind) ||
          row['currency'] != 'EUR' ||
          row['validity_days'] != 30 ||
          row['is_price_visible'] != true ||
          row['purchase_enabled'] != false ||
          row['preview_only'] != true ||
          row['supplier_activation_sent'] != false ||
          gb == null ||
          gb <= 0) {
        continue;
      }

      try {
        cents(price);
      } catch (_) {
        continue;
      }

      offers.add(
        MasOrangeOffer(
          id: id,
          dataGb: gb,
          days: 30,
          physical: kind == 'simcard',
          priceEur: price,
        ),
      );
    }

    return MasOrangeCatalog(List.unmodifiable(offers));
  }
}
