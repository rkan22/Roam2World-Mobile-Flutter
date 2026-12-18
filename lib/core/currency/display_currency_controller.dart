import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';

enum DisplayCurrency { usd, eur }

class DisplayCurrencyController {
  DisplayCurrencyController._();

  static const _storageKey = 'display_currency';
  static const _storage = FlutterSecureStorage();
  static final ValueNotifier<DisplayCurrency> selected =
      ValueNotifier<DisplayCurrency>(DisplayCurrency.eur);

  // EUR received for one USD. Display only; the price source remains unchanged.
  static double? _usdToEur;

  static Future<void> initialize({ApiClient? apiClient}) async {
    try {
      final stored = await _storage.read(key: _storageKey);
      selected.value = stored == 'USD'
          ? DisplayCurrency.usd
          : DisplayCurrency.eur;
    } catch (_) {
      selected.value = DisplayCurrency.eur;
    }
    await refreshRate(apiClient: apiClient);
  }

  static Future<void> refreshRate({ApiClient? apiClient}) async {
    try {
      final rate = await (apiClient ?? ApiClient()).get<double>(
        '/api/v1/currency/exchange-rate/',
        queryParameters: const {'from': 'USD', 'to': 'EUR'},
        parser: (response) {
          final root = Map<String, dynamic>.from(response as Map);
          final data = root['data'] is Map
              ? Map<String, dynamic>.from(root['data'] as Map)
              : root;
          return double.tryParse('${data['exchange_rate']}') ?? 0;
        },
      );
      if (rate.isFinite && rate > 0) _usdToEur = rate;
    } catch (_) {
      // USD remains available if the display-only rate endpoint is offline.
    }
  }

  static bool get hasEurRate => (_usdToEur ?? 0) > 0;

  static void setCurrency(DisplayCurrency value) {
    selected.value = value;
    unawaited(_persist(value));
  }

  static Future<void> _persist(DisplayCurrency value) async {
    try {
      await _storage.write(key: _storageKey, value: code(value));
    } catch (_) {}
  }

  static String code(DisplayCurrency value) =>
      value == DisplayCurrency.eur ? 'EUR' : 'USD';

  static String formatUsd(num amount) => formatMoney(amount, currency: 'USD');

  static String formatMoney(num amount, {required String currency}) {
    final source = currency.trim().toUpperCase();
    final target = code(selected.value);
    if (!amount.isFinite || !const ['EUR', 'USD'].contains(source)) return '—';
    if (source != target && !hasEurRate) return '—';
    final converted = source == target ? amount :
        target == 'EUR' ? amount * _usdToEur! : amount / _usdToEur!;
    final symbol = target == 'EUR' ? '€' : r'$';
    return '$symbol${NumberFormat('#,##0.00', 'en_US').format(converted)}';
  }
}
