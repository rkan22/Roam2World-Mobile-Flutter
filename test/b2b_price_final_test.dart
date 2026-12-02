import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/shared/widgets/b2b_price.dart';
import 'package:roam2world_mobile_flutter/core/currency/display_currency_controller.dart';

void main() {
  setUp(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.usd;
  });

  tearDown(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;
  });

  testWidgets('exact USD display', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: B2BPrice(amount: '18.50')),
      ),
    );

    expect(find.text(r'$18.50'), findsOneWidget);
  });

  testWidgets('EUR source remains EUR without rate', (tester) async {
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: B2BPrice(amount: '18.00', currency: 'EUR'),
        ),
      ),
    );

    expect(find.text('€18.00'), findsOneWidget);
  });

  for (final amount in ['', 'NaN', 'Infinity', '-1.00', 'invalid']) {
    testWidgets('invalid price: $amount', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: B2BPrice(amount: amount)),
        ),
      );

      expect(find.text('Price unavailable'), findsOneWidget);
    });
  }
}
