import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_quote.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_storage.dart';

import 'movistar_intent_repository_test.dart' show TestStorage;

class RecoveryStorage extends TestStorage {
  @override
  Future<void> deleteCheckoutReference(String key) async {
    references.remove(key);
  }
}

class FakeKpnStatusApi extends ApiClient {
  String state = 'completed';
  bool unlock = true;
  bool fail = false;
  bool changeSession = false;
  int orderId = 1016;
  int requests = 0;

  String? reference;

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    expect(path, '/api/v1/mobile/worldmove/daily-status/');

    requests++;

    reference = queryParameters?['client_order_id']?.toString();

    if (fail) {
      throw StateError('Status unavailable.');
    }

    if (changeSession) {
      AuthState.instance.signedOut();
    }

    return parser({
      'success': true,
      'order_id': orderId,
      'order_status': state,
      'unlock_allowed': unlock,
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const iccid = '89340481234567890123';

  late RecoveryStorage storage;
  late KpnDailyStorage repository;
  late FakeKpnStatusApi api;

  setUp(() {
    AuthState.instance.signedIn();

    storage = RecoveryStorage();

    repository = KpnDailyStorage(storage: storage);

    api = FakeKpnStatusApi();
  });

  tearDown(() {
    AuthState.instance.signedOut();
  });

  Future<void> reserve() async {
    await repository.reserve(
      quote: KpnDailyQuote(
        input: KpnDailyQuoteInput(
          packageId: 'WM-EU-B-10GB-7D',
          iccid: iccid,
          clientId: 219,
          reference: 'kpn-mobile-test001',
          paymentMethod: 'cash',
        ),
        amountUsd: '9.87',
        receivedAt: DateTime.now().toUtc(),
      ),
      confirmed: true,
    );
  }

  Future<void> close({bool confirmed = true, int orderId = 1016}) =>
      repository.close(
        iccid: iccid,
        orderId: orderId,
        confirmed: confirmed,
        apiClient: api,
      );

  test('no pending record means no API request', () async {
    expect(await repository.recover(iccid, apiClient: api), isNull);

    expect(api.requests, 0);
  });

  test('recovery uses original reference', () async {
    await reserve();

    final result = await repository.recover(iccid, apiClient: api);

    expect(api.reference, 'kpn-mobile-test001');
    expect(result?.orderId, 1016);
    expect(storage.references.length, 1);
  });

  test('recovery alone never deletes reference', () async {
    await reserve();

    await repository.recover(iccid, apiClient: api);

    expect(storage.references.length, 1);
  });

  test('verified completed order can close', () async {
    await reserve();
    await close();

    expect(storage.references, isEmpty);
  });

  test('verified cancellation can close', () async {
    await reserve();
    api.state = 'cancelled';

    await close();

    expect(storage.references, isEmpty);
  });

  test('unverified completed order remains locked', () async {
    await reserve();
    api.unlock = false;

    await expectLater(close(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('processing order remains locked', () async {
    await reserve();

    api.state = 'processing';
    api.unlock = false;

    await expectLater(close(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('failed status request preserves reference', () async {
    await reserve();
    api.fail = true;

    await expectLater(close(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('incorrect order ID prevents closure', () async {
    await reserve();

    await expectLater(close(orderId: 1017), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('explicit closure confirmation required', () async {
    await reserve();

    await expectLater(close(confirmed: false), throwsStateError);

    expect(api.requests, 0);
    expect(storage.references.length, 1);
  });

  test('session change prevents reference deletion', () async {
    await reserve();
    api.changeSession = true;

    await expectLater(close(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('different account cannot recover original order', () async {
    await reserve();

    AuthState.instance.signedIn();
    storage.userId = '44';

    expect(await repository.recover(iccid, apiClient: api), isNull);

    expect(api.requests, 0);
    expect(storage.references.length, 1);
  });

  test('verified closure permits next SIM top-up', () async {
    await reserve();
    await close();
    await reserve();

    expect(storage.references.length, 1);
  });

  test('concurrent closure permits only one winner', () async {
    await reserve();

    Future<bool> attempt() async {
      try {
        await close();
        return true;
      } on StateError {
        return false;
      }
    }

    final results = await Future.wait([attempt(), attempt()]);

    expect(results.where((value) => value).length, 1);

    expect(storage.references, isEmpty);
  });
}
