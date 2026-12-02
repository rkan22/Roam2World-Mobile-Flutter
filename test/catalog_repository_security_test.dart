import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/api/api_endpoints.dart';
import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';
import 'package:roam2world_mobile_flutter/core/storage/token_storage.dart';
import 'package:roam2world_mobile_flutter/features/packages/packages_repository.dart';

class MemoryProfile extends TokenStorage {
  String userId = '43';
  String role = 'reseller';

  @override
  Future<Map<String, dynamic>?> readProfile() async => {
    'user_id': userId,
    'role': role,
  };
}

class FakeCatalogApi extends ApiClient {
  int fetchCount = 0;
  double price = 10;
  bool external = false;
  bool failPricing = false;

  Map<String, dynamic> product(String provider) => {
    'id': 'shared-id',
    'provider': provider,
    'name': 'Europe 25GB',
    'price': price,
    'currency': 'USD',
    'package_type': 'esim',
    'destination': 'Europe',
  };

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    if (path == ApiEndpoints.mobilePackages) {
      fetchCount++;
      return parser({
        'packages': external ? [] : [product('cxtravel')],
        'has_more': false,
      });
    }

    if (external && path == ApiEndpoints.mobileWorldmovePackages) {
      return parser({
        'packages': [product('worldmove')],
      });
    }

    if (external && path == ApiEndpoints.airhubCatalogSources.first) {
      return parser({
        'packages': [product('airhub')],
      });
    }

    return parser({'data': []});
  }

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    if (failPricing) {
      throw StateError('Pricing unavailable');
    }

    final items = (data as Map)['items'] as List;

    return parser({
      'data': [
        for (final item in items)
          {
            'pricing': {
              'is_price_visible': true,
              'charge_amount': item['provider'] == 'worldmove' ? 12 : 18,
            },
          },
      ],
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryProfile storage;
  late FakeCatalogApi api;
  late PackagesRepository repository;

  setUp(() {
    storage = MemoryProfile();
    api = FakeCatalogApi();
    repository = PackagesRepository(apiClient: api, tokenStorage: storage);

    repository.invalidateCache();
    AuthState.instance.signedIn();
  });

  test('same account uses cached catalog', () async {
    await repository.fetchPackages();
    await repository.fetchPackages();

    expect(api.fetchCount, 1);
  });

  test('different users cannot share cached prices', () async {
    final first = await repository.fetchPackages();
    expect(first.packages.single.price, 10);

    storage.userId = '44';
    api.price = 20;

    final second = await repository.fetchPackages();
    expect(second.packages.single.price, 20);
    expect(api.fetchCount, 2);
  });

  test('different roles cannot share cached catalog', () async {
    await repository.fetchPackages();

    storage.role = 'dealer';
    api.price = 25;

    final result = await repository.fetchPackages();

    expect(result.packages.single.price, 25);
    expect(api.fetchCount, 2);
  });

  test('same package id keeps provider-specific prices', () async {
    api.external = true;

    final catalog = await repository.fetchPackages();

    final prices = {
      for (final package in catalog.packages) package.provider: package.price,
    };

    expect(prices['worldmove'], 12);
    expect(prices['airhub'], 18);
  });

  test('pricing failure does not expose supplier cost', () async {
    api.external = true;
    api.failPricing = true;

    final catalog = await repository.fetchPackages();

    expect(catalog.packages, hasLength(2));
    expect(catalog.packages.every((package) => package.price == 0), isTrue);
  });
}
