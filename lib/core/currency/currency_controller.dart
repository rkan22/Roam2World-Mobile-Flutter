import 'package:flutter/foundation.dart';

import 'display_currency_controller.dart';

class CurrencyController extends ChangeNotifier {
  CurrencyController._() {
    DisplayCurrencyController.changes.addListener(notifyListeners);
  }

  static final CurrencyController instance = CurrencyController._();

  bool _loading = false;

  String get selectedCurrency =>
      DisplayCurrencyController.code(DisplayCurrencyController.selected.value);

  bool get loading => _loading;

  double? get usdToEurRate => DisplayCurrencyController.usdToEurRate;

  Future<void> initialize() => DisplayCurrencyController.initialize();

  Future<void> refreshRate() async {
    if (_loading) return;

    _loading = true;
    notifyListeners();

    try {
      await DisplayCurrencyController.refreshRate();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> toggle() async {
    final next = switch (DisplayCurrencyController.selected.value) {
      DisplayCurrency.eur => DisplayCurrency.usd,
      DisplayCurrency.usd => DisplayCurrency.tryCurrency,
      DisplayCurrency.tryCurrency => DisplayCurrency.eur,
    };

    DisplayCurrencyController.setCurrency(next);
  }

  double? convert(
    num amount, {
    String fromCurrency = 'USD',
    String? toCurrency,
  }) => DisplayCurrencyController.convert(
    amount,
    fromCurrency: fromCurrency,
    toCurrency: toCurrency,
  );

  String format(num amount, {String fromCurrency = 'USD'}) =>
      DisplayCurrencyController.format(amount, fromCurrency: fromCurrency);
}
