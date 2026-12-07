import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/api_endpoints.dart';

class CurrencyController extends ChangeNotifier {
  CurrencyController._();
  static final CurrencyController instance = CurrencyController._();
  static const supportedCurrencies = ['EUR', 'USD', 'TRY'];
  static const _preferenceKey = 'display_currency';
  final ApiClient _api = ApiClient();
  String _selectedCurrency = 'USD';
  double _usdToEurRate = 0.85;
  double? _usdToTryRate;
  bool _hasVerifiedRate = false;
  bool _initialized = false;
  bool _loading = false;

  String get selectedCurrency => _selectedCurrency;
  bool get loading => _loading;
  double get usdToEurRate => _usdToEurRate;
  bool get hasVerifiedRate => _hasVerifiedRate;

  Future<void> initialize() async {
    if (_initialized || _loading) return;
    _loading = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(_preferenceKey);
      if (supportedCurrencies.contains(saved)) _selectedCurrency = saved!;
      notifyListeners();
      await refreshRate();
    } finally {
      _initialized = true;
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> refreshRate() async {
    await Future.wait([_refreshPair('EUR'), _refreshPair('TRY')]);
  }

  Future<void> _refreshPair(String target) async {
    try {
      final response = await _api.get<dynamic>(
        target == 'TRY'
            ? ApiEndpoints.currencyLatestRates
            : ApiEndpoints.currencyExchangeRate,
        queryParameters: target == 'TRY'
            ? {'base': 'USD', 'symbols': 'TRY'}
            : {'from': 'USD', 'to': target},
        parser: (data) => data,
      );
      final rate = _extractRate(response, target);
      if (rate == null) return;
      if (target == 'EUR') {
        _usdToEurRate = rate;
        _hasVerifiedRate = true;
      } else {
        _usdToTryRate = rate;
      }
      notifyListeners();
    } catch (error) {
      debugPrint('Currency rate refresh failed: $error');
    }
  }

  Future<void> selectCurrency(String currency) async {
    if (!supportedCurrencies.contains(currency)) return;
    _selectedCurrency = currency;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_preferenceKey, currency);
    if (currency == 'TRY' && _usdToTryRate == null) {
      await _refreshPair('TRY');
    }
  }

  Future<void> toggle() => selectCurrency(
    _selectedCurrency == 'USD' ? 'EUR' : 'USD',
  );

  double? _usdRate(String currency) => switch (currency) {
    'USD' => 1.0,
    'EUR' => _usdToEurRate,
    'TRY' => _usdToTryRate,
    _ => null,
  };

  double? conversionOrNull(num amount, {
    String fromCurrency = 'USD',
    String? toCurrency,
  }) {
    final target = (toCurrency ?? _selectedCurrency).trim().toUpperCase();
    final source = fromCurrency.trim().toUpperCase();
    if (!amount.isFinite || !supportedCurrencies.contains(source) || !supportedCurrencies.contains(target)) return null;
    if (source == target) return amount.toDouble();
    final fromRate = _usdRate(source);
    final toRate = _usdRate(target);
    if (fromRate == null || toRate == null) return null;
    if ((source == 'TRY' || target == 'TRY') &&
        (source == 'EUR' || target == 'EUR') && !_hasVerifiedRate) {
      return null;
    }
    return amount.toDouble() / fromRate * toRate;
  }

  // Existing numeric callers must not receive an invented converted amount.
  double convert(num amount, {String fromCurrency = 'USD', String? toCurrency}) =>
      conversionOrNull(amount, fromCurrency: fromCurrency, toCurrency: toCurrency) ??
      double.nan;

  String format(num amount, {String fromCurrency = 'USD'}) {
    final source = fromCurrency.trim().toUpperCase();
    final converted = conversionOrNull(amount, fromCurrency: source);
    final symbol = switch (_selectedCurrency) {
      'EUR' => '€',
      'TRY' => '₺',
      _ => r'$',
    };
    if (converted == null || !converted.isFinite) return '$symbol —';
    final formatted = NumberFormat.currency(
      locale: _selectedCurrency == 'EUR' ? 'en_IE' :
          _selectedCurrency == 'TRY' ? 'tr_TR' : 'en_US',
      name: _selectedCurrency,
      symbol: symbol,
      decimalDigits: 2,
    ).format(converted);
    final approximate = source != _selectedCurrency &&
        (source == 'EUR' || _selectedCurrency == 'EUR') && !_hasVerifiedRate;
    return approximate ? '≈$formatted' : formatted;
  }

  double? _extractRate(dynamic response, String target) {
    dynamic value = response;
    if (value is Map && value['data'] != null) value = value['data'];
    if (value is! Map) return null;
    final rates = value['rates'];
    final candidates = [
      value['exchange_rate'], value['rate'], value['exchangeRate'],
      if (rates is Map) rates[target],
    ];
    for (final candidate in candidates) {
      final parsed = double.tryParse('$candidate');
      if (parsed != null && parsed.isFinite && parsed > 0) return parsed;
    }
    return null;
  }
}
