import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

class WorldmoveFixedOffer {
  const WorldmoveFixedOffer({
    required this.id,
    required this.name,
    required this.brand,
    required this.region,
    required this.physical,
    required this.priceUsd,
  });

  final String id;
  final String name;
  final String brand;
  final String region;
  final bool physical;
  final String priceUsd;
}

class WorldmoveFixedCatalog {
  WorldmoveFixedCatalog({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  static bool isDailySku(String sku) {
    final code = sku.trim().toUpperCase();

    return code == 'WM-EU-B-10GB' || code.startsWith('WM-EU-B-10GB-');
  }

  static int cents(String value) {
    if (!RegExp(r'^[0-9]{1,8}(\.[0-9]{1,2})?$').hasMatch(value)) {
      throw StateError('Invalid USD amount.');
    }

    final parts = value.split('.');

    final amount =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);

    if (amount <= 0) {
      throw StateError('Invalid package price.');
    }

    return amount;
  }

  static List<WorldmoveFixedOffer> parse(dynamic data) {
    if (data is! Map ||
        data['success'] != true ||
        data['provider'] != 'worldmove' ||
        data['currency'] != 'USD' ||
        data['checkout_enabled'] != false ||
        data['supplier_purchase_sent'] != false ||
        data['data'] is! List) {
      throw StateError('Invalid Worldmove catalog.');
    }

    final seen = <String>{};

    final offers = <WorldmoveFixedOffer>[];

    for (final row in data['data'] as List) {
      if (row is! Map ||
          row['provider'] != 'worldmove' ||
          row['currency'] != 'USD' ||
          row['is_price_visible'] != true ||
          row['preview_only'] != true ||
          row['purchase_enabled'] != false ||
          row['id'] is! String ||
          row['name'] is! String ||
          row['region'] is! String ||
          !const {
            'Pluscell Lite',
            'KPN',
            'Turkcell',
            'Worldmove',
          }.contains(row['brand']) ||
          !const {'physical', 'esim'}.contains(row['package_type'])) {
        throw StateError('Invalid package metadata.');
      }

      final id = row['id'] as String;

      if (id.isEmpty || isDailySku(id) || !seen.add(id)) {
        throw StateError('Invalid fixed package identity.');
      }

      final price = '${row['selling_price']}';

      cents(price);

      offers.add(
        WorldmoveFixedOffer(
          id: id,
          name: row['name'] as String,
          brand: row['brand'] as String,
          region: row['region'] as String,
          physical: row['package_type'] == 'physical',
          priceUsd: price,
        ),
      );
    }

    if (data['count'] != offers.length) {
      throw StateError('Catalog count mismatch.');
    }

    return List.unmodifiable(offers);
  }

  Future<List<WorldmoveFixedOffer>> fetch() async {
    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    if (!auth.isAuthenticated) {
      throw StateError('Session expired.');
    }

    final profile = await _storage.readProfile();

    if (!auth.isAuthenticated ||
        auth.sessionRevision != revision ||
        !const {'reseller', 'dealer'}.contains(profile?['role'])) {
      throw StateError('Partner session unavailable.');
    }

    final result = await _api.get<List<WorldmoveFixedOffer>>(
      '/api/v1/mobile/worldmove/fixed-catalog/',
      parser: parse,
    );

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('Session changed.');
    }

    return result;
  }
}
