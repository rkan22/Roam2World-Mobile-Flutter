import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_quote.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_payment_repository.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_pending_order.dart';

import 'movistar_intent_repository_test.dart' show TestStorage;

class MockPaymentApi extends ApiClient {
  MockPaymentApi(this.storage);

  final TestStorage storage;

  int intentCount = 0;
  int paymentCount = 0;
  int recoveryCount = 0;

  bool failPayment = false;
  bool failRecovery = false;
  bool wrongExecution = false;
  bool wrongAmount = false;
  bool wrongCustomer = false;

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    final payload = Map<String, dynamic>.from(data as Map);

    expect(storage.references, isNotEmpty);

    if (path.endsWith('/intents/')) {
      intentCount++;

      return parser({
        'intent_id': 7,
        'package_id': payload['package_id'],
        'status': 'blocked',
        'purchase_enabled': false,
        'wallet_charged': false,
      });
    }

    expect(path.endsWith('/movistar/checkout/'), isTrue);

    paymentCount++;

    expect(payload['intent_id'], 7);
    expect(payload['client_id'], 219);
    expect(payload['expected_amount_usd'], '19.80');
    expect(payload['delivery_email'], 'test@example.com');

    if (failPayment) {
      throw StateError('Payment connection interrupted');
    }

    return parser({
      'execution_id': 8,
      'order_id': 9,
      'status': 'paid_pending_submit',
      'total_amount_usd': '19.80',
    });
  }

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    recoveryCount++;

    final pending = MovistarPendingOrder.decode(
      storage.references.values.single,
    );

    expect(path.endsWith('/recovery/${pending.reference}/'), isTrue);

    if (failRecovery) {
      throw StateError('Recovery unavailable');
    }

    return parser({
      'provider': 'movistar_api',
      'client_reference': pending.reference,
      'package_id': pending.packageId,
      'intent_id': 7,
      'read_only': true,
      'purchase_enabled': false,
      'execution_exists': true,
      'execution_id': wrongExecution ? 99 : 8,
      'order_id': 9,
      'order_number': 'TEST-9',
      'client_id': wrongCustomer ? 220 : 219,
      'state': 'paid_pending_submit',
      'total_amount_usd': wrongAmount ? '20.00' : '19.80',
      'currency': 'USD',
      'qr_ready': false,
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!MovistarPaymentRepository.paymentEnabled) {
    test(
      'Mock payment suite requires explicit test flag',
      () {},
      skip: 'Run separately with the mock payment test flag.',
    );
    return;
  }

  late TestStorage storage;
  late MockPaymentApi api;
  late MovistarPaymentRepository repository;

  setUp(() {
    storage = TestStorage();
    api = MockPaymentApi(storage);

    repository = MovistarPaymentRepository(
      apiClient: api,
      tokenStorage: storage,
    );
  });

  MovistarQuote quote({bool expired = false, bool balance = true}) {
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

  Future<void> checkout({
    bool confirmed = true,
    bool expired = false,
    bool balance = true,
    String email = 'test@example.com',
  }) async {
    await repository.checkout(
      quote: quote(expired: expired, balance: balance),
      clientId: 219,
      deliveryEmail: email,
      confirmed: confirmed,
    );
  }

  test('successful payment verified through recovery', () async {
    await checkout();

    expect(api.intentCount, 1);
    expect(api.paymentCount, 1);
    expect(api.recoveryCount, 1);
    expect(storage.references.length, 1);
  });

  test('duplicate payment blocked', () async {
    await checkout();
    await expectLater(checkout(), throwsStateError);

    expect(api.paymentCount, 1);
  });

  test('payment interruption retains reference', () async {
    api.failPayment = true;

    await expectLater(checkout(), throwsStateError);

    expect(storage.references.length, 1);
    expect(api.paymentCount, 1);
  });

  test('interrupted payment cannot be repeated', () async {
    api.failPayment = true;

    await expectLater(checkout(), throwsStateError);

    api.failPayment = false;

    await expectLater(checkout(), throwsStateError);

    expect(api.paymentCount, 1);
  });

  test('recovery failure does not trigger another payment', () async {
    api.failRecovery = true;

    await expectLater(checkout(), throwsStateError);

    expect(storage.references.length, 1);
    expect(api.paymentCount, 1);

    await expectLater(checkout(), throwsStateError);

    expect(api.paymentCount, 1);
  });

  test('wrong execution ID rejected', () async {
    api.wrongExecution = true;

    await expectLater(checkout(), throwsStateError);

    expect(storage.references.length, 1);
    expect(api.paymentCount, 1);
  });

  test('wrong recovered amount rejected', () async {
    api.wrongAmount = true;

    await expectLater(checkout(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('wrong recovered customer rejected', () async {
    api.wrongCustomer = true;

    await expectLater(checkout(), throwsStateError);

    expect(storage.references.length, 1);
  });

  test('unconfirmed payment blocked', () async {
    await expectLater(checkout(confirmed: false), throwsStateError);

    expect(api.intentCount, 0);
    expect(api.paymentCount, 0);
  });

  test('expired quote blocks payment', () async {
    await expectLater(checkout(expired: true), throwsStateError);

    expect(api.paymentCount, 0);
  });

  test('insufficient balance blocks payment', () async {
    await expectLater(checkout(balance: false), throwsStateError);

    expect(api.paymentCount, 0);
  });

  test('invalid email blocks payment', () async {
    await expectLater(checkout(email: 'invalid-email'), throwsStateError);

    expect(api.paymentCount, 0);
  });
}
