import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/features/orders/orders_repository.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

class FakeCheckoutApi extends ApiClient {
  final requests = <Map<String, dynamic>>[];
  final paths = <String>[];
  bool fail = false;

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    paths.add(path);
    requests.add(Map<String, dynamic>.from(data as Map));

    if (fail) {
      throw StateError('Simulated network failure');
    }

    return parser({
      'success': true,
      'data': {
        'order_id': '100',
        'order_number': 'TEST-100',
        'status': 'completed',
        'currency': 'USD',
        'total_amount': 10,
      },
    });
  }
}

MobilePackage makePackage(String provider) {
  return MobilePackage(
    id: 'shared-package-id',
    name: 'Europe 25GB',
    provider: provider,
    displayProvider: provider,
    destination: 'Europe',
    destinationKey: 'europe',
    dataLabel: '25GB',
    validityLabel: '30 Days',
    price: 10,
    currency: 'USD',
    packageType: 'esim',
    countryCode: 'EU',
    isFeatured: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCheckoutApi api;
  late OrdersRepository repository;

  setUp(() {
    api = FakeCheckoutApi();
    repository = OrdersRepository(apiClient: api);
  });

  Future<void> checkout(String provider) async {
    await repository.createOrder(
      package: makePackage(provider),
      firstName: 'Test',
      lastName: 'Customer',
      phone: '5551234567',
    );
  }

  test('CXTravel sends correct provider and checkout path', () async {
    await checkout('cxtravel');

    expect(api.paths.single, '/api/v1/mobile/b2b/checkout/');
    expect(api.requests.single['provider'], 'cxtravel');
    expect(api.requests.single['quantity'], 1);
  });

  test('retry preserves client order id', () async {
    api.fail = true;

    await expectLater(checkout('cxtravel'), throwsStateError);

    final firstId = api.requests.last['client_order_id'];

    api.fail = false;
    await checkout('cxtravel');

    expect(firstId, isNotEmpty);
    expect(api.requests.last['client_order_id'], firstId);
  });

  test('different providers have separate checkout ids', () async {
    api.fail = true;

    await expectLater(checkout('cxtravel'), throwsStateError);
    await expectLater(checkout('worldmove'), throwsStateError);

    expect(
      api.requests[0]['client_order_id'],
      isNot(api.requests[1]['client_order_id']),
    );
  });

  test('completed checkout releases previous client order id', () async {
    await checkout('cxtravel');
    await checkout('cxtravel');

    expect(
      api.requests[0]['client_order_id'],
      isNot(api.requests[1]['client_order_id']),
    );
  });

  test('legacy Worldmove request remains compatible', () async {
    await checkout('worldmove');

    expect(api.requests.single.containsKey('provider'), isFalse);
    expect(api.requests.single['category'], 'esim');
  });
}
