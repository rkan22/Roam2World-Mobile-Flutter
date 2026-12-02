import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/storage/token_storage.dart';
import 'package:roam2world_mobile_flutter/features/checkout/llamaya_checkout_input.dart';
import 'package:roam2world_mobile_flutter/features/checkout/llamaya_checkout_repository.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

class TestStorage extends TokenStorage {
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

class FakeLlamayaApi extends ApiClient {
  final posts = <Map<String, dynamic>>[];
  final gets = <String>[];

  String price = '16.41';
  String status = 'completed';
  bool available = true;
  bool failPost = false;
  bool missingOrder = false;
  bool stockAvailable = true;
  bool physical = false;

  static const iccid = '8934048123456789012';

  Map<String, dynamic> receipt(String reference) => {
    'client_reference': reference,
    'order_id': 100,
    'order_number': 'TEST-100',
    'status': status,
    'amount': '16.41',
    'currency': 'USD',
    'sim_type': physical ? 'sim' : 'esim',
    'esim_id': 200,
    if (status == 'completed') 'activation_code': 'TEST-QR',
  };

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    gets.add(path);

    if (path.endsWith('/physical-sims/')) {
      return parser({
        'data': [
          if (stockAvailable) {'iccid': iccid, 'status': 'available'},
        ],
      });
    }

    if (path.contains('/orders/')) {
      if (missingOrder) {
        throw StateError('Order not found');
      }

      final reference = path
          .split('/')
          .reversed
          .firstWhere((part) => part.isNotEmpty);

      return parser(receipt(reference));
    }

    return parser({
      'success': true,
      'data': [
        {
          'id': 'LLAMAYA-25',
          'provider': 'activationsim',
          'display_brand': 'Llamaya',
          'name': 'Llamaya 25GB',
          'data_gb': '25',
          'data_unlimited': false,
          'validity_days': 28,
          'package_type': physical ? 'simcard' : 'esim',
          'price': price,
          'currency': 'USD',
          'is_price_visible': true,
          'is_available': available,
          'catalog_status': 'active',
          'requires_identity_collection': true,
        },
      ],
    });
  }

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    expect(path, '/api/v1/activationsim/sales/checkout/');

    final payload = Map<String, dynamic>.from(data as Map);
    posts.add(payload);

    if (failPost) {
      throw StateError('Network failure');
    }

    return parser(receipt(payload['client_reference'].toString()));
  }
}

MobilePackage package({bool physical = false}) => MobilePackage.fromJson({
  'id': 'LLAMAYA-25',
  'provider': 'activationsim',
  'display_provider': 'Llamaya',
  'name': 'Llamaya 25GB 28 Days',
  'data_gb': 25,
  'validity_days': 28,
  'package_type': physical ? 'simcard' : 'esim',
  'price': 16.41,
  'currency': 'USD',
  'is_price_visible': true,
  'wallet_charge_amount': '16.41',
  'wallet_charge_currency': 'USD',
});

LlamayaCheckoutInput input({bool physical = false}) => LlamayaCheckoutInput(
  productId: 'LLAMAYA-25',
  clientReference: 'TEST-REFERENCE',
  expectedAmountUsd: '16.41',
  name: 'Test',
  surname: 'Customer',
  documentNumber: 'TEST-DOCUMENT',
  identificationType: 'passport',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalityId: 'TR',
  email: 'test@example.com',
  physicalSim: physical,
  iccid: physical ? FakeLlamayaApi.iccid : null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeLlamayaApi api;
  late TestStorage storage;
  late LlamayaCheckoutRepository repository;

  setUp(() {
    api = FakeLlamayaApi();
    storage = TestStorage();

    repository = LlamayaCheckoutRepository(
      apiClient: api,
      tokenStorage: storage,
    );
  });

  Future<void> checkout({bool physical = false}) async {
    await repository.checkout(
      package: package(physical: physical),
      input: input(physical: physical),
    );
  }

  test('checkout sends confirmed USD charge', () async {
    await checkout();

    expect(api.posts.single['expected_amount_usd'], '16.41');
    expect(api.posts.single['total_periods'], 1);
    expect(storage.references, isEmpty);
  });

  test('changed price blocks checkout', () async {
    api.price = '20.00';

    await expectLater(checkout(), throwsStateError);

    expect(api.posts, isEmpty);
    expect(storage.references, isEmpty);
  });

  test('unavailable package blocks checkout', () async {
    api.available = false;

    await expectLater(checkout(), throwsStateError);

    expect(api.posts, isEmpty);
  });

  test('network failure preserves checkout reference', () async {
    api.failPost = true;

    await expectLater(checkout(), throwsStateError);

    expect(storage.references.length, 1);
    expect(api.posts.length, 1);
  });

  test('existing reference recovers without second purchase', () async {
    api.failPost = true;

    await expectLater(checkout(), throwsStateError);

    api.failPost = false;

    await checkout();

    expect(api.posts.length, 1);
    expect(storage.references, isEmpty);
  });

  test('missing order does not trigger another purchase', () async {
    api.failPost = true;

    await expectLater(checkout(), throwsStateError);

    api.failPost = false;
    api.missingOrder = true;

    await expectLater(checkout(), throwsStateError);

    expect(api.posts.length, 1);
    expect(storage.references.length, 1);
  });

  test('review required preserves original reference', () async {
    api.status = 'review_required';

    await checkout();
    await checkout();

    expect(api.posts.length, 1);
    expect(storage.references.length, 1);
  });

  test('repository restart preserves pending reference', () async {
    api.status = 'paid';

    await checkout();

    repository = LlamayaCheckoutRepository(
      apiClient: api,
      tokenStorage: storage,
    );

    await checkout();

    expect(api.posts.length, 1);
    expect(storage.references.length, 1);
  });

  test('unavailable physical SIM blocks purchase', () async {
    api.physical = true;
    api.stockAvailable = false;

    await expectLater(checkout(physical: true), throwsStateError);

    expect(api.posts, isEmpty);
  });

  test('available physical SIM submits selected ICCID', () async {
    api.physical = true;

    await checkout(physical: true);

    expect(
      (api.posts.single['customer'] as Map)['iccId'],
      FakeLlamayaApi.iccid,
    );
  });

  test('different accounts use separate references', () async {
    api.status = 'paid';

    await checkout();

    storage.userId = '44';

    await checkout();

    expect(api.posts.length, 2);
    expect(storage.references.length, 2);
  });

  test('unsupported role cannot purchase', () async {
    storage.role = 'client';

    await expectLater(checkout(), throwsStateError);

    expect(api.posts, isEmpty);
  });
}
