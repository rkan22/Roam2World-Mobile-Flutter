import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/storage/token_storage.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_quote.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_pending_order.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_intent_repository.dart';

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
}

class FakeMovistarApi extends ApiClient {
  FakeMovistarApi(this.storage);

  final TestStorage storage;
  final posts = <Map<String, dynamic>>[];

  bool failPost = false;
  bool charged = false;

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    expect(path, '/api/v1/activationsim/sales/movistar/intents/');

    expect(storage.references, isNotEmpty);

    final payload = Map<String, dynamic>.from(data as Map);

    posts.add(payload);

    if (failPost) {
      throw StateError('Network failure');
    }

    return parser({
      'intent_id': 7,
      'package_id': payload['package_id'],
      'status': 'blocked',
      'purchase_enabled': false,
      'wallet_charged': charged,
      'created': true,
    });
  }
}

MovistarQuote quote({bool balance = true, bool expired = false}) {
  final now = DateTime.now().toUtc();

  return MovistarQuote(
    packageId: 'MOVISTAR-UNL-SPAIN-28D',
    priceEur: '18.00',
    amountUsd: '19.80',
    sufficientBalance: balance,
    quotedAt: expired ? now.subtract(const Duration(minutes: 3)) : now,
    fxQuoteTime: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorage storage;
  late FakeMovistarApi api;
  late MovistarIntentRepository repository;

  setUp(() {
    storage = TestStorage();
    api = FakeMovistarApi(storage);

    repository = MovistarIntentRepository(
      apiClient: api,
      tokenStorage: storage,
    );
  });

  Future<int> reserve() =>
      repository.reserveIntent(quote: quote(), clientId: 219);

  test('reference saved before intent request', () async {
    expect(await reserve(), 7);
    expect(storage.references.length, 1);

    final pending = MovistarPendingOrder.decode(
      storage.references.values.single,
    );

    expect(pending.clientId, 219);
    expect(pending.amountUsd, '19.80');

    expect(api.posts.single['client_reference'], pending.reference);
  });

  test('intent never sends payment fields', () async {
    await reserve();

    expect(api.posts.single.keys.toSet(), {'package_id', 'client_reference'});
  });

  test('duplicate intent is blocked', () async {
    await reserve();

    await expectLater(reserve(), throwsStateError);

    expect(api.posts.length, 1);
  });

  test('network failure preserves reference', () async {
    api.failPost = true;

    await expectLater(reserve(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('network failure never creates another intent', () async {
    api.failPost = true;

    await expectLater(reserve(), throwsStateError);

    api.failPost = false;

    await expectLater(reserve(), throwsStateError);

    expect(api.posts.length, 1);
  });

  test('repository restart preserves pending order', () async {
    await reserve();

    repository = MovistarIntentRepository(
      apiClient: api,
      tokenStorage: storage,
    );

    await expectLater(reserve(), throwsStateError);

    expect(api.posts.length, 1);
  });

  test('expired quote blocks intent', () async {
    await expectLater(
      repository.reserveIntent(quote: quote(expired: true), clientId: 219),
      throwsStateError,
    );

    expect(api.posts, isEmpty);
    expect(storage.references, isEmpty);
  });

  test('insufficient wallet blocks intent', () async {
    await expectLater(
      repository.reserveIntent(quote: quote(balance: false), clientId: 219),
      throwsStateError,
    );

    expect(api.posts, isEmpty);
  });

  test('invalid customer blocks intent', () async {
    await expectLater(
      repository.reserveIntent(quote: quote(), clientId: 0),
      throwsStateError,
    );

    expect(api.posts, isEmpty);
  });

  test('different accounts use separate records', () async {
    await reserve();

    storage.userId = '44';

    await reserve();

    expect(storage.references.length, 2);
    expect(api.posts.length, 2);
  });

  test('unsupported role is blocked', () async {
    storage.role = 'client';

    await expectLater(reserve(), throwsStateError);

    expect(api.posts, isEmpty);
  });

  test('unexpected charged response is rejected', () async {
    api.charged = true;

    await expectLater(reserve(), throwsStateError);

    expect(storage.references.length, 1);
  });
}
