import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';

enum DisplayCurrency { usd, eur, tryCurrency }

class _CurrencyChangeNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}

class DisplayCurrencyController {
  DisplayCurrencyController._();

  static const _storageKey = 'display_currency';
  static const _storage = FlutterSecureStorage();

  static final ValueNotifier<DisplayCurrency> selected =
      ValueNotifier<DisplayCurrency>(DisplayCurrency.eur);

  static final _currencyChanges = _CurrencyChangeNotifier();

  static Listenable get changes => _currencyChanges;

  static final Map<String, double> _rates = {'USD': 1.0};

  static bool _initialized = false;
  static Future<void>? _initializing;
  static Future<void>? _refreshing;

  static Future<void> initialize({ApiClient? apiClient}) {
    if (_initialized) return Future.value();

    return _initializing ??= _initialize(
      apiClient: apiClient,
    ).whenComplete(() => _initializing = null);
  }

  static Future<void> _initialize({ApiClient? apiClient}) async {
    try {
      final stored = await _storage.read(key: _storageKey);

      selected.value = switch (stored) {
        'USD' => DisplayCurrency.usd,
        'TRY' => DisplayCurrency.tryCurrency,
        _ => DisplayCurrency.eur,
      };
    } catch (_) {
      selected.value = DisplayCurrency.eur;
    }

    await refreshRate(apiClient: apiClient);
    _initialized = true;
  }

  static Future<void> refreshRate({ApiClient? apiClient}) {
    return _refreshing ??= _refreshRates(
      apiClient: apiClient,
    ).whenComplete(() => _refreshing = null);
  }

  static Future<void> _refreshRates({ApiClient? apiClient}) async {
    try {
      final rates = await (apiClient ?? ApiClient()).get<Map<String, double>>(
        '/api/v1/currency/latest-rates/',
        queryParameters: const {'base': 'USD', 'symbols': 'EUR,TRY'},
        parser: (response) {
          final root = Map<String, dynamic>.from(response as Map);

          if (root['success'] == false) {
            return <String, double>{};
          }

          final data = root['data'] is Map
              ? Map<String, dynamic>.from(root['data'] as Map)
              : root;

          if (data['base'] != 'USD') {
            return <String, double>{};
          }

          final raw = data['rates'];
          if (raw is! Map) return <String, double>{};

          final parsed = <String, double>{};

          for (final currency in ['EUR', 'TRY']) {
            final value = double.tryParse('${raw[currency]}');

            if (value != null && value.isFinite && value > 0) {
              parsed[currency] = value;
            }
          }

          return parsed;
        },
      );

      _rates
        ..clear()
        ..['USD'] = 1.0
        ..addAll(rates);
    } catch (_) {
      _rates
        ..clear()
        ..['USD'] = 1.0;
    }

    _currencyChanges.emit();
  }

  static bool get hasEurRate => _rates.containsKey('EUR');
  static bool get hasTryRate => _rates.containsKey('TRY');

  static double? get usdToEurRate => _rates['EUR'];

  static bool isAvailable(DisplayCurrency value) =>
      _rates.containsKey(code(value));

  static void setCurrency(DisplayCurrency value) {
    selected.value = value;
    _currencyChanges.emit();
    unawaited(_persist(value));
  }

  static Future<void> _persist(DisplayCurrency value) async {
    try {
      await _storage.write(key: _storageKey, value: code(value));
    } catch (_) {}
  }

  static String code(DisplayCurrency value) => switch (value) {
    DisplayCurrency.usd => 'USD',
    DisplayCurrency.eur => 'EUR',
    DisplayCurrency.tryCurrency => 'TRY',
  };

  static String symbol(String currency) => switch (currency) {
    'USD' => r'$',
    'EUR' => '€',
    'TRY' => '₺',
    _ => '$currency ',
  };

  static double? convert(
    num amount, {
    String fromCurrency = 'USD',
    String? toCurrency,
  }) {
    final source = fromCurrency.trim().toUpperCase();

    final target = (toCurrency ?? code(selected.value)).trim().toUpperCase();

    if (source == target) return amount.toDouble();

    final sourceRate = _rates[source];
    final targetRate = _rates[target];

    if (sourceRate == null || targetRate == null) return null;

    return amount.toDouble() / sourceRate * targetRate;
  }

  static String format(num amount, {String fromCurrency = 'USD'}) {
    final source = fromCurrency.trim().toUpperCase();
    final target = code(selected.value);

    final converted = convert(amount, fromCurrency: source, toCurrency: target);

    final displayCode = converted == null ? source : target;
    final displayAmount = converted ?? amount;

    return '${symbol(displayCode)}'
        '${NumberFormat('#,##0.00', 'en_US').format(displayAmount)}';
  }

  static String formatUsd(num amount) => format(amount);
}
