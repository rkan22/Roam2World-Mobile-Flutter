import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/auth/auth_state.dart';

void main() {
  final auth = AuthState.instance;

  setUp(() {
    auth.signedOut();
  });

  test('login changes session revision', () {
    final before = auth.sessionRevision;
    auth.signedIn();
    expect(auth.sessionRevision, greaterThan(before));
  });

  test('logout invalidates previous session revision', () {
    auth.signedIn();
    final before = auth.sessionRevision;
    auth.signedOut();
    expect(auth.sessionRevision, greaterThan(before));
    expect(auth.isAuthenticated, isFalse);
  });

  test('expired session invalidates previous revision', () {
    auth.signedIn();
    final before = auth.sessionRevision;
    auth.sessionExpired();
    expect(auth.sessionRevision, greaterThan(before));
    expect(auth.status, AuthStatus.expired);
  });

  test('account switch changes authenticated session revision', () {
    auth.signedIn();
    final before = auth.sessionRevision;
    auth.signedIn();
    expect(auth.sessionRevision, greaterThan(before));
  });

  test('repeated logout does not change revision', () {
    auth.signedOut();
    final before = auth.sessionRevision;
    auth.signedOut();
    expect(auth.sessionRevision, before);
  });
}
