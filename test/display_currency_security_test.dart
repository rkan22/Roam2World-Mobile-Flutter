import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/api/api_client.dart';
import 'package:roam2world_mobile_flutter/core/currency/currency_controller.dart';
import 'package:roam2world_mobile_flutter/core/currency/display_currency_controller.dart';

class FakeRateApi extends ApiClient {
  bool fail = false;
  String base = 'USD';

  Map<String, dynamic> rates = {'EUR': '0.90', 'TRY': '45.00'};

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) parser,
  }) async {
    expect(path, '/api/v1/currency/latest-rates/');
    expect(queryParameters?['base'], 'USD');
    expect(queryParameters?['symbols'], 'EUR,TRY');

    if (fail) {
      throw StateError('Backend unavailable');
    }

    return parser({
      'success': true,
      'data': {'base': base, 'rates': rates},
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeRateApi api;

  setUp(() async {
    api = FakeRateApi();
    await DisplayCurrencyController.refreshRate(apiClient: api);
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;
  });

  test('USD to EUR conversion', () {
    expect(DisplayCurrencyController.convert(100), closeTo(90, 0.001));
  });

  test('EUR to USD conversion', () {
    expect(
      DisplayCurrencyController.convert(
        90,
        fromCurrency: 'EUR',
        toCurrency: 'USD',
      ),
      closeTo(100, 0.001),
    );
  });

  test('USD to TRY conversion', () {
    expect(
      DisplayCurrencyController.convert(100, toCurrency: 'TRY'),
      closeTo(4500, 0.001),
    );
  });

  test('EUR to TRY conversion', () {
    expect(
      DisplayCurrencyController.convert(
        90,
        fromCurrency: 'EUR',
        toCurrency: 'TRY',
      ),
      closeTo(4500, 0.001),
    );
  });

  test('both controllers use identical currency selection', () {
    DisplayCurrencyController.selected.value = DisplayCurrency.tryCurrency;

    expect(CurrencyController.instance.selectedCurrency, 'TRY');

    expect(CurrencyController.instance.format(100), '₺4,500.00');
  });

  test('offline backend preserves original USD display', () async {
    api.fail = true;

    await DisplayCurrencyController.refreshRate(apiClient: api);

    expect(DisplayCurrencyController.hasEurRate, isFalse);
    expect(DisplayCurrencyController.hasTryRate, isFalse);

    expect(DisplayCurrencyController.formatUsd(100), r'$100.00');
  });

  test('invalid rates are rejected', () async {
    api.rates = {'EUR': '-1', 'TRY': 'NaN'};

    await DisplayCurrencyController.refreshRate(apiClient: api);

    expect(DisplayCurrencyController.hasEurRate, isFalse);
    expect(DisplayCurrencyController.hasTryRate, isFalse);
  });

  test('EUR amount stays EUR when TRY rate is unavailable', () async {
    api.fail = true;

    await DisplayCurrencyController.refreshRate(apiClient: api);

    DisplayCurrencyController.selected.value = DisplayCurrency.tryCurrency;

    expect(
      DisplayCurrencyController.format(100, fromCurrency: 'EUR'),
      '€100.00',
    );
  });

  test('unexpected rate base is rejected', () async {
    api.base = 'EUR';

    await DisplayCurrencyController.refreshRate(apiClient: api);

    expect(DisplayCurrencyController.hasEurRate, isFalse);
    expect(DisplayCurrencyController.hasTryRate, isFalse);
  });

  test('refresh notifies currency listeners', () async {
    var notifications = 0;

    void listener() => notifications++;

    DisplayCurrencyController.changes.addListener(listener);

    try {
      await DisplayCurrencyController.refreshRate(apiClient: api);
      expect(notifications, greaterThan(0));
    } finally {
      DisplayCurrencyController.changes.removeListener(listener);
    }
  });
}
