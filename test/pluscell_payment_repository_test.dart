import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';
import 'package:roam2world_mobile_flutter/features/pluscell/pluscell_operations.dart';

import 'movistar_intent_repository_test.dart' show TestStorage;

class FakePluscellApi extends ApiClient {
  FakePluscellApi(this.storage);

  final TestStorage storage;

  int posts = 0;
  int gets = 0;

  bool fail = false;
  bool wrongTarget = false;
  bool wrongPayment = false;
  bool changeSession = false;

  Map<String, dynamic> payload = {};

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    posts++;

    expect(storage.references, isNotEmpty);

    payload = Map<String, dynamic>.from(data as Map);

    expect(payload['expected_charge_usd'], '12.50');

    if (fail) {
      throw StateError('Network unavailable.');
    }

    if (changeSession) {
      AuthState.instance.signedOut();
    }

    return parser({'success': true});
  }

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    gets++;

    expect(path, '/api/v1/tsim/mobile-recovery/');

    final mode = queryParameters!['operation'];

    final target = switch (mode) {
      'ota' => payload['inventory_id'],
      'renewal' => payload['esim_id'],
      _ => payload['client_id'],
    };

    return parser({
      'success': true,
      'provider': 'tsim',
      'read_only': true,
      'operation': mode,
      'target_id': wrongTarget ? 9999 : target,
      'client_order_id': payload['client_order_id'],
      'customer_payment_method': wrongPayment ? 'credit_card' : 'cash',
      'financial_order_id': 1100,
      'channel_dataplan_id': payload['channel_dataplan_id'],
      'client_id': payload['client_id'] ?? 219,
      'charged_usd': '12.50',
      'order_status': 'processing',
      'supplier_status': 'pending',
      'financial_status': 'fully_posted',
      'unlock_allowed': false,
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorage storage;
  late FakePluscellApi api;
  late PluscellOperations repository;

  setUp(() {
    AuthState.instance.signedIn();

    storage = TestStorage();
    api = FakePluscellApi(storage);

    repository = PluscellOperations(apiClient: api, tokenStorage: storage);
  });

  tearDown(() {
    AuthState.instance.signedOut();
  });

  Future<dynamic> submit(
    PluscellOperation operation, {
    bool confirmed = true,
    bool expired = false,
  }) => repository.submit(
    operation: operation,
    sku: 'test-plan',
    amountUsd: '12.50',
    reference: PluscellOperations.newReference(),
    paymentMethod: 'cash',
    quotedAt: DateTime.now().toUtc().subtract(
      Duration(minutes: expired ? 3 : 0),
    ),
    confirmed: confirmed,
    clientId: operation == PluscellOperation.renewal ? null : 219,
    esimId: operation == PluscellOperation.renewal ? 888 : null,
    inventoryId: operation == PluscellOperation.ota ? 833 : null,
  );

  if (!PluscellOperations.paymentEnabled) {
    for (final mode in PluscellOperation.values) {
      test('${mode.name} disabled by default', () async {
        await expectLater(submit(mode), throwsStateError);

        expect(api.posts, 0);
        expect(storage.references, isEmpty);
      });
    }

    return;
  }

  for (final mode in PluscellOperation.values) {
    test('${mode.name} reference before payment', () async {
      final result = await submit(mode);

      expect(result['order_status'], 'processing');
      expect(api.posts, 1);
      expect(api.gets, 1);
      expect(storage.references.length, 1);
    });

    test('${mode.name} duplicate blocked', () async {
      await submit(mode);

      await expectLater(submit(mode), throwsStateError);

      expect(api.posts, 1);
    });

    test('${mode.name} timeout retains reference', () async {
      api.fail = true;

      await expectLater(submit(mode), throwsStateError);

      expect(storage.references.length, 1);

      api.fail = false;

      await expectLater(submit(mode), throwsStateError);

      expect(api.posts, 1);
    });

    test('${mode.name} wrong target blocked', () async {
      api.wrongTarget = true;

      await expectLater(submit(mode), throwsStateError);

      expect(storage.references.length, 1);
    });
  }

  test('Unconfirmed payment blocked', () async {
    await expectLater(
      submit(PluscellOperation.esim, confirmed: false),
      throwsStateError,
    );

    expect(api.posts, 0);
  });

  test('Expired price blocked', () async {
    await expectLater(
      submit(PluscellOperation.ota, expired: true),
      throwsStateError,
    );

    expect(api.posts, 0);
  });

  test('Incorrect payment method blocked', () async {
    api.wrongPayment = true;

    await expectLater(submit(PluscellOperation.renewal), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('Session change prevents recovery', () async {
    api.changeSession = true;

    await expectLater(submit(PluscellOperation.esim), throwsStateError);

    expect(api.gets, 0);
    expect(storage.references.length, 1);
  });
}
