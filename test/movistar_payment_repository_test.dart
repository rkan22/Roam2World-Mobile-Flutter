import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_quote.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_payment_repository.dart';

import 'movistar_intent_repository_test.dart' show TestStorage;

class PaymentTestApi extends ApiClient {
  int postCount = 0;
  int getCount = 0;

  @override
  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parser,
  }) async {
    postCount++;
    throw StateError('Unexpected POST');
  }

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    getCount++;
    throw StateError('Unexpected GET');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Movistar payment disabled by default', () {
    expect(MovistarPaymentRepository.paymentEnabled, isFalse);
  });

  test('disabled payment never contacts backend', () async {
    final api = PaymentTestApi();
    final storage = TestStorage();

    final repository = MovistarPaymentRepository(
      apiClient: api,
      tokenStorage: storage,
    );

    final now = DateTime.now().toUtc();

    final quote = MovistarQuote(
      packageId: 'MOVISTAR-UNL-SPAIN-28D',
      priceEur: '18.00',
      amountUsd: '19.80',
      sufficientBalance: true,
      quotedAt: now,
      fxQuoteTime: now,
    );

    await expectLater(
      repository.checkout(
        quote: quote,
        clientId: 219,
        deliveryEmail: 'test@example.com',
        confirmed: true,
      ),
      throwsStateError,
    );

    expect(api.postCount, 0);
    expect(api.getCount, 0);
    expect(storage.references, isEmpty);
  });
}
