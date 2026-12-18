import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/dashboard/widgets/balance_alert_card.dart';

void main() {
  test('role thresholds and unknown currency', () {
    expect(BalanceAlertCard.isLow(20, 'EUR', false), isTrue);
    expect(BalanceAlertCard.isLow(6, 'EUR', true), isFalse);
    expect(BalanceAlertCard.isLow(0, '', false), isFalse);
  });

  testWidgets('EUR critical alert shows amounts and invokes actions', (tester) async {
    var opened = false;
    var dismissed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SizedBox(width: 340, child: BalanceAlertCard(
        balance: 0, currency: 'EUR', isDealer: false,
        onAction: () => opened = true, onDismiss: () => dismissed = true,
      ))),
    ));
    expect(find.text('Critical balance alert'), findsOneWidget);
    expect(find.text('€0.00'), findsOneWidget);
    expect(find.text('€5.00'), findsOneWidget);
    await tester.tap(find.text('Top up balance'));
    expect(opened, isTrue);
    await tester.tap(find.byTooltip('Dismiss balance alert'));
    expect(dismissed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
