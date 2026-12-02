import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';
import 'package:roam2world_mobile_flutter/features/movistar/movistar_secure_qr_dialog.dart';

void main() {
  tearDown(() {
    AuthState.instance.signedOut();
  });

  Future<void> openDialog(WidgetTester tester, int revision) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MovistarSecureQrDialog(
            code: r'LPA:1$test.example$TEST-CODE',
            sessionRevision: revision,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
  }

  testWidgets('authenticated session displays QR', (tester) async {
    AuthState.instance.signedIn();

    await openDialog(tester, AuthState.instance.sessionRevision);

    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('sign out immediately hides QR', (tester) async {
    AuthState.instance.signedIn();

    await openDialog(tester, AuthState.instance.sessionRevision);

    AuthState.instance.signedOut();

    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('new session cannot see previous QR', (tester) async {
    AuthState.instance.signedIn();

    await openDialog(tester, AuthState.instance.sessionRevision);

    AuthState.instance.signedIn();

    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('expired session cannot see QR', (tester) async {
    AuthState.instance.signedIn();

    await openDialog(tester, AuthState.instance.sessionRevision);

    AuthState.instance.sessionExpired();

    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsNothing);
  });
}
