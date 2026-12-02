import 'dart:async';

import 'package:roam2world_mobile_flutter/core/storage/token_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/features/orders/orders_repository.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

class MemoryCheckoutStorage extends TokenStorage {
  final references = <String, String>{};
  String userId = '43';
  String role = 'reseller';

  @override
  Future<Map<String, dynamic>?> readProfile() async => {
    'user_id': userId,
    'role': role,
  };

  @override
  Future<String?> readCheckoutReference(String key) async => references[key];

  @override
  Future<void> saveCheckoutReference(String key, String reference) async {
    references[key] = reference;
  }

  @override
  Future<void> deleteCheckoutReference(String key) async {
    references.remove(key);
  }
}

class FakeCheckoutApi extends ApiClient {
  bool offerEnabled = true;
  bool existingOrderFound = true;
  final statusRequests = <String>[];

  Map<String, dynamic> orderResponse(String reference) => {
    'success': true,
    'provider': 'cxtravel',
    'client_order_id': reference,
    'package_id': 'shared-package-id',
    'order_id': '100',
    'order_number': 'TEST-100',
    'status': status,
    'currency': 'USD',
    'total_amount': '16.41',
    'read_only': true,
    'qr_ready': status == 'completed',
    if (status == 'completed') 'qr_code': 'TEST-QR',
  };
  double offerPrice = 10;

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    if (path.endsWith('/order-status/')) {
      final reference = queryParameters?['client_order_id']?.toString() ?? '';

      statusRequests.add(reference);

      if (!existingOrderFound) {
        throw StateError('Existing order not found.');
      }

      return parser(orderResponse(reference));
    }

    return parser({
      'products': [
        if (offerEnabled)
          {
            'sku': 'shared-package-id',
            'kind': 'esim',
            'name': 'Llamaya Europe 25GB 30 Days',
            'operator': 'Llamaya',
            'duration_days': 30,
            'sales_status': 'available',
            'reseller_buy_price_eur': offerPrice,
            'dealer_price_eur': offerPrice,
            'commercial_offer': {
              'sku': 'shared-package-id',
              'purchase_enabled': true,
              'charge_amount': '16.41',
              'charge_currency': 'USD',
              'activation_type': 2,
            },
            'network_details': {
              'activation_type': 2,
              'activation_date_required': true,
            },
          },
      ],
    });
  }

  final requests = <Map<String, dynamic>>[];
  final paths = <String>[];
  Completer<void>? requestGate;
  bool fail = false;
  String status = 'completed';

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    paths.add(path);
    requests.add(Map<String, dynamic>.from(data as Map));

    if (requestGate != null) {
      await requestGate!.future;
    }

    if (fail) {
      throw StateError('Simulated network failure');
    }

    if (path.endsWith('/order-readback/') || data['provider'] == 'cxtravel') {
      return parser(orderResponse(data['client_order_id'].toString()));
    }

    return parser({
      'success': true,
      'data': {
        'order_id': '100',
        'order_number': 'TEST-100',
        'status': status,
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
    currency: provider == 'cxtravel' ? 'EUR' : 'USD',
    packageType: 'esim',
    countryCode: 'EU',
    isFeatured: false,
    activationDateRequired: provider == 'cxtravel',
    walletChargeAmount: provider == 'cxtravel' ? '16.41' : null,
    walletChargeCurrency: provider == 'cxtravel' ? 'USD' : null,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCheckoutApi api;
  late OrdersRepository repository;
  late MemoryCheckoutStorage storage;

  setUp(() {
    api = FakeCheckoutApi();
    storage = MemoryCheckoutStorage();
    repository = OrdersRepository(apiClient: api, tokenStorage: storage);
  });

  Future<void> checkout(String provider) async {
    await repository.createOrder(
      package: makePackage(provider),
      firstName: 'Test',
      lastName: 'Customer',
      phone: '5551234567',
      activationDate: DateTime.now(),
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

  test('pending checkout retains persistent reference', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    expect(storage.references.length, 1);
  });

  test('repository recreation reuses pending reference', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    final firstId = api.requests.last['client_order_id'];

    repository = OrdersRepository(apiClient: api, tokenStorage: storage);

    await checkout('cxtravel');

    expect(api.requests.last['client_order_id'], firstId);
  });

  test('different accounts use separate references', () async {
    api.status = 'pending';

    await checkout('cxtravel');

    final firstId = api.requests.last['client_order_id'];

    storage.userId = '44';

    await checkout('cxtravel');

    expect(api.requests.last['client_order_id'], isNot(firstId));
    expect(storage.references.length, 2);
  });

  test('different roles use separate references', () async {
    api.status = 'pending';

    await checkout('cxtravel');

    final firstId = api.requests.last['client_order_id'];

    storage.role = 'dealer';

    await checkout('cxtravel');

    expect(api.requests.last['client_order_id'], isNot(firstId));
  });

  test('completed checkout clears persistent reference', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    final firstId = api.requests.last['client_order_id'];

    api.status = 'completed';

    await checkout('cxtravel');

    expect(api.requests.last['client_order_id'], firstId);
    expect(storage.references, isEmpty);
  });

  test('missing identity prevents CXTravel submission', () async {
    storage.userId = '';

    await expectLater(checkout('cxtravel'), throwsStateError);

    expect(api.requests, isEmpty);
  });

  test('concurrent CXTravel checkout is blocked across repositories', () async {
    api.requestGate = Completer<void>();

    final first = checkout('cxtravel');

    await Future<void>.delayed(Duration.zero);

    expect(api.requests.length, 1);

    final secondRepository = OrdersRepository(
      apiClient: api,
      tokenStorage: storage,
    );

    try {
      await expectLater(
        secondRepository.createOrder(
          package: makePackage('cxtravel'),
          firstName: 'Test',
          lastName: 'Customer',
          phone: '5551234567',
          activationDate: DateTime.now(),
        ),
        throwsStateError,
      );

      expect(api.requests.length, 1);
    } finally {
      api.requestGate!.complete();
      await first;
    }
  });

  test('checkout lock is released after network failure', () async {
    api.fail = true;

    await expectLater(checkout('cxtravel'), throwsStateError);

    final reference = api.requests.last['client_order_id'];

    api.fail = false;

    await checkout('cxtravel');

    expect(api.requests.length, 1);
    expect(api.statusRequests.single, reference);
  });

  test('persistent checkout key uses SHA-256', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    final key = storage.references.keys.single;

    expect(key.length, 64);
    expect(RegExp(r'^[a-f0-9]{64}$').hasMatch(key), isTrue);

    expect(key.contains('5551234567'), isFalse);
    expect(key.contains('Customer'), isFalse);
  });

  Future<void> checkoutWithDate(String provider, DateTime? date) async {
    await repository.createOrder(
      package: makePackage(provider),
      firstName: 'Test',
      lastName: 'Customer',
      phone: '5551234567',
      activationDate: date,
    );
  }

  test('CXTravel sends activation date in ISO format', () async {
    final date = DateTime.now().add(const Duration(days: 7));

    await checkoutWithDate('cxtravel', date);

    expect(
      api.requests.single['active_time'],
      date.toIso8601String().substring(0, 10),
    );
  });

  test('CXTravel rejects past activation dates', () async {
    final date = DateTime.now().subtract(const Duration(days: 1));

    await expectLater(checkoutWithDate('cxtravel', date), throwsArgumentError);

    expect(api.requests, isEmpty);
    expect(storage.references, isEmpty);
  });

  test('CXTravel accepts current activation date', () async {
    final today = DateTime.now();

    await checkoutWithDate('cxtravel', today);

    expect(
      api.requests.single['active_time'],
      today.toIso8601String().substring(0, 10),
    );
  });

  test('legacy providers do not receive CXTravel activation field', () async {
    final date = DateTime.now().add(const Duration(days: 7));

    await checkoutWithDate('worldmove', date);

    expect(api.requests.single.containsKey('active_time'), isFalse);
  });

  test(
    'changing activation date preserves pending checkout reference',
    () async {
      api.status = 'processing';

      final firstDate = DateTime.now().add(const Duration(days: 7));
      final secondDate = firstDate.add(const Duration(days: 1));

      await checkoutWithDate('cxtravel', firstDate);

      final reference = api.requests.last['client_order_id'];

      await checkoutWithDate('cxtravel', secondDate);

      expect(api.requests.last['client_order_id'], reference);

      expect(storage.references.length, 1);
    },
  );

  test('disabled commercial offer blocks new checkout', () async {
    api.offerEnabled = false;

    await expectLater(checkout('cxtravel'), throwsStateError);

    expect(api.requests, isEmpty);
    expect(storage.references, isEmpty);
  });

  test('changed price blocks new checkout', () async {
    api.offerPrice = 15;

    await expectLater(checkout('cxtravel'), throwsStateError);

    expect(api.requests, isEmpty);
    expect(storage.references, isEmpty);
  });

  test('missing required activation date blocks checkout', () async {
    await expectLater(
      repository.createOrder(
        package: makePackage('cxtravel'),
        firstName: 'Test',
        lastName: 'Customer',
        phone: '5551234567',
      ),
      throwsStateError,
    );

    expect(api.requests, isEmpty);
    expect(storage.references, isEmpty);
  });

  test('pending order retains reference after offer is disabled', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    final reference = api.requests.last['client_order_id'];

    api.offerEnabled = false;

    await checkout('cxtravel');

    expect(api.requests.last['client_order_id'], reference);
  });

  test('pending order retains reference after price changes', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    final reference = api.requests.last['client_order_id'];

    api.offerPrice = 25;

    await checkout('cxtravel');

    expect(api.requests.last['client_order_id'], reference);
  });

  test('checkout can proceed after commercial offer is restored', () async {
    api.offerEnabled = false;

    await expectLater(checkout('cxtravel'), throwsStateError);

    api.offerEnabled = true;

    await checkout('cxtravel');

    expect(api.requests.length, 1);
  });

  test('missing existing order never triggers another purchase', () async {
    api.fail = true;

    await expectLater(checkout('cxtravel'), throwsStateError);

    api.fail = false;
    api.existingOrderFound = false;

    await expectLater(checkout('cxtravel'), throwsStateError);

    expect(api.requests.length, 1);
    expect(api.statusRequests.length, 1);
    expect(storage.references.length, 1);
  });

  test('pending order uses readback instead of purchase endpoint', () async {
    api.status = 'processing';

    await checkout('cxtravel');
    await checkout('cxtravel');

    expect(
      api.paths.where((path) => path == '/api/v1/mobile/b2b/checkout/').length,
      1,
    );

    expect(api.paths.last, '/api/v1/cxtravel/mobile/order-readback/');

    expect(api.statusRequests.length, 1);
    expect(storage.references.length, 1);
  });

  test('CXTravel sends authoritative USD charge', () async {
    await checkout('cxtravel');

    expect(api.requests.single['expected_charge_amount'], '16.41');

    expect(api.requests.single['expected_charge_currency'], 'USD');
  });

  test('legacy provider does not send CXTravel charge fields', () async {
    await checkout('worldmove');

    expect(api.requests.single.containsKey('expected_charge_amount'), isFalse);

    expect(
      api.requests.single.containsKey('expected_charge_currency'),
      isFalse,
    );
  });

  test('completed order recovery does not submit another purchase', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    api.status = 'completed';

    await checkout('cxtravel');

    expect(api.requests.length, 1);
    expect(api.statusRequests.length, 1);
    expect(storage.references, isEmpty);
  });

  test('failed recovery preserves original reference', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    final reference = storage.references.values.single;

    api.fail = true;

    await expectLater(checkout('cxtravel'), throwsStateError);

    expect(storage.references.values.single, reference);

    expect(
      api.paths.where((path) => path == '/api/v1/mobile/b2b/checkout/').length,
      1,
    );
  });

  test('cancelled existing order never creates replacement purchase', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    api.status = 'cancelled';

    await checkout('cxtravel');

    expect(api.requests.length, 1);
    expect(api.statusRequests.length, 1);
    expect(storage.references.length, 1);
  });

  test('refunded existing order never creates replacement purchase', () async {
    api.status = 'processing';

    await checkout('cxtravel');

    api.status = 'refunded';

    await checkout('cxtravel');

    expect(api.requests.length, 1);
    expect(api.statusRequests.length, 1);
    expect(storage.references.length, 1);
  });
}
