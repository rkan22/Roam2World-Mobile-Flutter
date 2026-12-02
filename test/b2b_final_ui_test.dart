import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/core/theme/app_colors.dart';
import 'package:roam2world_mobile_flutter/core/theme/app_theme.dart';
import 'package:roam2world_mobile_flutter/core/currency/display_currency_controller.dart';
import 'package:roam2world_mobile_flutter/design_system/components/b2b_operator_card.dart';
import 'package:roam2world_mobile_flutter/design_system/components/b2b_page_header.dart';

Widget application({required Widget child, bool dark = false}) {
  return MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: Scaffold(
      body: ListView(padding: const EdgeInsets.all(16), children: [child]),
    ),
  );
}

Widget card({VoidCallback? onTap, bool physical = true}) {
  return B2BOperatorCard(
    brand: 'KPN',
    name: 'Europe Daily',
    dataLabel: '10 GB/day',
    validityLabel: '15 Days',
    amount: '19.74',
    physical: physical,
    onTap: onTap,
  );
}

void main() {
  setUp(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.usd;
  });

  tearDown(() {
    DisplayCurrencyController.selected.value = DisplayCurrency.eur;
  });

  test('correct primary brand color', () {
    expect(AppColors.primary, const Color(0xFF03A9F4));
  });

  test('light theme follows brand', () {
    expect(AppTheme.light().colorScheme.primary, AppColors.primary);
  });

  testWidgets('physical SIM label', (tester) async {
    await tester.pumpWidget(application(child: card()));

    expect(find.text('Physical SIM'), findsOneWidget);
  });

  testWidgets('eSIM label', (tester) async {
    await tester.pumpWidget(application(child: card(physical: false)));

    expect(find.text('eSIM'), findsOneWidget);
  });

  testWidgets('daily allowance and validity', (tester) async {
    await tester.pumpWidget(application(child: card()));

    expect(find.text('10 GB/day'), findsOneWidget);
    expect(find.text('15 Days'), findsOneWidget);
  });

  testWidgets('original USD price preserved', (tester) async {
    await tester.pumpWidget(application(child: card()));

    expect(find.text(r'$19.74'), findsOneWidget);
  });

  testWidgets('unknown speed is not invented', (tester) async {
    await tester.pumpWidget(application(child: card()));

    expect(find.text('5G'), findsNothing);
  });

  testWidgets('unreleased checkout disabled', (tester) async {
    await tester.pumpWidget(application(child: card()));

    final button = tester.widget<FilledButton>(find.byType(FilledButton));

    expect(button.onPressed, isNull);
  });

  testWidgets('permitted action remains connected', (tester) async {
    var called = false;

    await tester.pumpWidget(
      application(child: card(onTap: () => called = true)),
    );

    await tester.tap(find.text('View Package'));
    await tester.pump();

    expect(called, isTrue);
  });

  testWidgets('small mobile screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(application(child: card()));

    expect(tester.takeException(), isNull);
  });

  testWidgets('dark mode card', (tester) async {
    await tester.pumpWidget(application(child: card(), dark: true));

    expect(tester.takeException(), isNull);
    expect(find.text('KPN'), findsOneWidget);
  });

  testWidgets('SIM Management modern header', (tester) async {
    await tester.pumpWidget(
      application(
        child: const B2BPageHeader(
          title: 'SIM Management',
          subtitle: 'Stock, usage, top-up and eSIM tools',
          icon: Icons.sim_card_outlined,
        ),
      ),
    );

    expect(find.text('SIM Management'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });
}
