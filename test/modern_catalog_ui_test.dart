import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/theme/app_theme.dart';
import 'package:roam2world_mobile_flutter/core/currency/display_currency_controller.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';
import 'package:roam2world_mobile_flutter/features/packages/packages_screen.dart';
import 'package:roam2world_mobile_flutter/design_system/components/b2b_sim_icon.dart';

MobilePackage plan({
  bool physical = false,
  bool available = true,
  double price = 15,
}) {
  return MobilePackage(
    id: 'test-plan',
    name: 'Europe Test Package',
    provider: 'activationsim',
    displayProvider: 'Llamaya',
    destination: 'Europe',
    destinationKey: 'europe',
    dataLabel: physical ? '10 GB/day' : '25 GB',
    validityLabel: '28 Days',
    price: price,
    currency: 'USD',
    packageType: physical ? 'simcard' : 'esim',
    countryCode: '',
    isFeatured: false,
    isPriceVisible: available,
  );
}

Widget app(
  MobilePackage package, {
  bool dark = false,
  double width = 165,
  double scale = 1,
  VoidCallback? onTap,
}) {
  return MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: Scaffold(
      body: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: Center(
            child: SizedBox(
              width: width,
              height: 292 * scale,
              child: CatalogPlanCard(package: package, onTap: onTap ?? () {}),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.usd;
  });

  tearDown(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;
  });

  for (final width in [124.0, 138.0, 165.0, 190.0, 260.0]) {
    for (final dark in [false, true]) {
      testWidgets('Catalog layout $width dark=$dark', (tester) async {
        await tester.pumpWidget(app(plan(), width: width, dark: dark));

        expect(tester.takeException(), isNull);
        expect(find.text('25 GB'), findsOneWidget);
        expect(find.text('28 Days'), findsOneWidget);
        expect(find.byType(B2BSimIcon), findsOneWidget);
        expect(find.text('Llamaya'), findsNothing);
        expect(find.text(r'$15.00'), findsOneWidget);
      });
    }
  }

  testWidgets('Physical daily SIM allowance', (tester) async {
    await tester.pumpWidget(app(plan(physical: true)));

    expect(find.text('10 GB/day'), findsOneWidget);
    expect(find.text('SIM Card'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unavailable price disables action', (tester) async {
    var called = false;

    await tester.pumpWidget(
      app(plan(available: false), onTap: () => called = true),
    );

    expect(find.text('Contact Admin'), findsOneWidget);

    final button = tester.widget<FilledButton>(find.byType(FilledButton));

    expect(button.onPressed, isNull);
    expect(called, isFalse);
  });

  testWidgets('Invalid price disables action', (tester) async {
    await tester.pumpWidget(app(plan(price: double.infinity)));

    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });

  testWidgets('Catalog action remains connected', (tester) async {
    var called = false;

    await tester.pumpWidget(app(plan(), onTap: () => called = true));

    await tester.tap(find.text('View Package'));
    await tester.pump();

    expect(called, isTrue);
  });

  testWidgets('Large text accessibility', (tester) async {
    await tester.pumpWidget(app(plan(), width: 280, scale: 1.5));

    expect(tester.takeException(), isNull);
  });
}
