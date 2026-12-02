import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_payment_repository.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_quote.dart';
import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_storage.dart';

import 'movistar_intent_repository_test.dart' show TestStorage;

class FakeKpnApi extends ApiClient {
  FakeKpnApi(this.storage);

  final TestStorage storage;

  int posts = 0;
  int gets = 0;
  bool fail = false;
  bool changeSession = false;
  int orderId = 1016;

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    posts++;

    expect(path, '/api/v1/mobile/worldmove/topup/');
    expect(storage.references, isNotEmpty);

    final payload = data as Map;

    expect(payload['quoted_charge_usd'], '9.87');
    expect(payload['client_id'], 219);
    expect(payload['wmproductId'], 'WM-EU-B-10GB-7D');

    if (fail) {
      throw StateError('Network failure');
    }

    if (changeSession) {
      AuthState.instance.signedOut();
    }

    return parser({
      'success': false,
      'order_id': 1016,
      'order_status': 'processing',
      'code': 'DAILY_TOPUP_ACCEPTED',
      'reconciliation_required': false,
    });
  }

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    gets++;

    expect(path, '/api/v1/mobile/worldmove/daily-status/');

    return parser({
      'success': true,
      'order_id': orderId,
      'order_status': 'processing',
      'unlock_allowed': false,
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorage storage;
  late FakeKpnApi api;
  late KpnDailyPaymentRepository repository;

  setUp(() {
    AuthState.instance.signedIn();

    storage = TestStorage();
    api = FakeKpnApi(storage);

    repository = KpnDailyPaymentRepository(
      apiClient: api,
      tokenStorage: storage,
    );
  });

  tearDown(() {
    AuthState.instance.signedOut();
  });

  KpnDailyQuote quote({bool expired = false}) => KpnDailyQuote(
    input: KpnDailyQuoteInput(
      packageId: 'WM-EU-B-10GB-7D',
      iccid: '89340481234567890123',
      clientId: 219,
      reference: KpnDailyStorage.newReference(),
      paymentMethod: 'cash',
    ),
    amountUsd: '9.87',
    receivedAt: DateTime.now().toUtc().subtract(
      Duration(minutes: expired ? 3 : 0),
    ),
  );

  Future<dynamic> submit({bool confirmed = true, bool expired = false}) =>
      repository.submit(
        quote: quote(expired: expired),
        confirmed: confirmed,
      );

  if (!KpnDailyPaymentRepository.paymentEnabled) {
    test('default flag blocks payment', () async {
      await expectLater(submit(), throwsStateError);
      expect(api.posts, 0);
      expect(storage.references, isEmpty);
    });

    return;
  }

  test('accepted payment stays processing', () async {
    final result = await submit();

    expect(result.state, 'processing');
    expect(result.canClose, isFalse);
    expect(api.posts, 1);
    expect(api.gets, 1);
  });

  test('duplicate payment blocked', () async {
    await submit();
    await expectLater(submit(), throwsStateError);
    expect(api.posts, 1);
  });

  test('network failure retains reference', () async {
    api.fail = true;
    await expectLater(submit(), throwsStateError);
    expect(storage.references.length, 1);
  });

  test('network failure prevents repeat payment', () async {
    api.fail = true;
    await expectLater(submit(), throwsStateError);

    api.fail = false;
    await expectLater(submit(), throwsStateError);

    expect(api.posts, 1);
  });

  test('unconfirmed payment blocked', () async {
    await expectLater(submit(confirmed: false), throwsStateError);

    expect(api.posts, 0);
  });

  test('expired quote blocked', () async {
    await expectLater(submit(expired: true), throwsStateError);

    expect(api.posts, 0);
  });

  test('incorrect recovery order rejected', () async {
    api.orderId = 1017;

    await expectLater(submit(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('session change prevents recovery', () async {
    api.changeSession = true;

    await expectLater(submit(), throwsStateError);

    expect(api.gets, 0);
    expect(storage.references.length, 1);
  });
}
