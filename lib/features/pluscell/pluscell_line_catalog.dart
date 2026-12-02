import 'pluscell_operations.dart';

class PluscellStockCard {
  const PluscellStockCard({
    required this.id,
    required this.iccid,
    required this.maskedIccid,
  });

  final int id;
  final String iccid;
  final String maskedIccid;

  static List<PluscellStockCard> parse(dynamic response) {
    if (response is! Map ||
        response['success'] != true ||
        response['cards'] is! List) {
      throw StateError('Physical SIM stock unavailable.');
    }

    final result = <PluscellStockCard>[];
    final seen = <int>{};

    for (final row in (response['cards'] as List).whereType<Map>()) {
      final id = row['id'];
      final iccid = '${row['iccid'] ?? ''}';

      if (id is! int ||
          id <= 0 ||
          !RegExp(r'^[0-9]{19,20}$').hasMatch(iccid) ||
          row['eligible_for_preflight'] != true ||
          !seen.add(id)) {
        continue;
      }

      result.add(
        PluscellStockCard(
          id: id,
          iccid: iccid,
          maskedIccid:
              '${iccid.substring(0, 6)}'
              '********'
              '${iccid.substring(iccid.length - 4)}',
        ),
      );
    }

    return List.unmodifiable(result);
  }
}

class PluscellLineOffer {
  const PluscellLineOffer({
    required this.sku,
    required this.name,
    required this.amountUsd,
    required this.purchaseEnabled,
  });

  final String sku;
  final String name;
  final String amountUsd;
  final bool purchaseEnabled;

  static List<PluscellLineOffer> parse(
    Map<String, dynamic> response, {
    required PluscellOperation operation,
    required int targetId,
  }) {
    if (operation == PluscellOperation.esim ||
        response['success'] != true ||
        response['packages'] is! List ||
        response[operation == PluscellOperation.ota
                ? 'inventory_id'
                : 'esim_id'] !=
            targetId) {
      throw StateError('Line catalog identity mismatch.');
    }

    final rows = response['packages'] as List;
    final counts = <String, int>{};

    for (final row in rows.whereType<Map>()) {
      final sku = '${row['channel_dataplan_id'] ?? ''}';
      counts[sku] = (counts[sku] ?? 0) + 1;
    }

    final result = <PluscellLineOffer>[];

    for (final row in rows.whereType<Map>()) {
      final sku = '${row['channel_dataplan_id'] ?? ''}';
      final amount = '${row['selling_price'] ?? ''}';

      if (sku.isEmpty ||
          counts[sku] != 1 ||
          row['selling_currency'] != 'USD' ||
          row['price_status'] != 'server_pricing_quote') {
        continue;
      }

      try {
        PluscellOperations.cents(amount);
      } catch (_) {
        continue;
      }

      result.add(
        PluscellLineOffer(
          sku: sku,
          name: '${row['name'] ?? sku}',
          amountUsd: amount,
          purchaseEnabled:
              response['paid_checkout_enabled'] == true &&
              (operation == PluscellOperation.renewal ||
                  row['ready_for_paid_checkout'] == true),
        ),
      );
    }

    return List.unmodifiable(result);
  }
}
