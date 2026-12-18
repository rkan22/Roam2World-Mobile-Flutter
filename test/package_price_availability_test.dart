import 'package:roam2world_mobile_flutter/core/currency/display_currency_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_detail_screen.dart';

MobilePackage _package({required double price}) {
  return MobilePackage(
    id: 'TEST-PACKAGE',
    name: 'Test package',
    provider: 'airhub',
    displayProvider: 'Vodafone',
    destination: 'Türkiye',
    destinationKey: 'turkey',
    dataLabel: '10 GB',
    validityLabel: '30 Days',
    price: price,
    currency: 'USD',
    packageType: 'esim',
    countryCode: 'TR',
    isFeatured: false,
  );
}

void main() {
  setUp(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.usd;
  });
  tearDown(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;
  });

  test('unpriced package displays Contact Admin', () {
    final package = _package(price: 0);

    expect(package.isPriceAvailable, isFalse);
    expect(package.formattedPrice, 'Contact Admin');
  });

  test('USD price without EUR exchange evidence is not relabelled', () {
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;
    expect(_package(price: 25).formattedPrice, '—');
  });

  test('configured zero-markup package remains available', () {
    final package = _package(price: 25);

    expect(package.isPriceAvailable, isTrue);
    expect(package.formattedPrice, r'$25.00');
  });

  testWidgets('unpriced package cannot continue to checkout', (tester) async {
    final package = _package(price: 0);

    await tester.pumpWidget(
      MaterialApp(home: PackageDetailScreen(package: package)),
    );

    expect(find.text('Contact Admin'), findsWidgets);
    expect(find.text('Central pricing required'), findsOneWidget);

    final checkoutButtons = tester.widgetList<FilledButton>(
      find.byType(FilledButton),
    ).toList();
    expect(checkoutButtons, isNotEmpty);
    expect(checkoutButtons.every((button) => button.onPressed == null), isTrue);
  });
}
