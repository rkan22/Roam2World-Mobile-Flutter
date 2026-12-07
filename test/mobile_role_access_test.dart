import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/routing/app_role.dart';
import 'package:roam2world_mobile_flutter/core/routing/role_access.dart';

void main() {
  test('dealer cannot access admin or reseller management routes', () {
    for (final path in [
      '/admin/resellers', '/admin/dealers', '/admin/commercial',
      '/admin/governance', '/admin/routing', '/admin/provider-health',
      '/admin/provider-retry', '/admin/provider-callbacks',
      '/admin/manual-fulfillment', '/admin/whatsapp',
      '/catalog-controls', '/pricing/rules', '/dealers', '/dealers/pricing', '/notifications/rules',
    ]) {
      expect(canAccessMobileRoute(AppRole.dealer, path), isFalse, reason: path);
    }
  });

  test('dealer retains own business tools', () {
    for (final path in [
      '/dashboard', '/packages', '/packages/detail', '/checkout',
      '/orders', '/orders/detail', '/customers', '/esims',
      '/esims/tgt-bulk', '/sim-inventory', '/sim-management',
      '/sim-converter', '/sim-cards', '/wallet', '/finance',
      '/monthly-statements', '/pricing/customer',
      '/provider-tools/usage', '/provider-tools/renew', '/profile', '/reports',
    ]) {
      expect(canAccessMobileRoute(AppRole.dealer, path), isTrue, reason: path);
    }
  });

  test('reseller cannot enter central admin pricing but keeps dealer tools', () {
    expect(canAccessMobileRoute(AppRole.reseller, '/catalog-controls'), isFalse);
    expect(canAccessMobileRoute(AppRole.reseller, '/pricing/rules'), isFalse);
    expect(canAccessMobileRoute(AppRole.reseller, '/admin/commercial'), isFalse);
    expect(canAccessMobileRoute(AppRole.reseller, '/dealers'), isTrue);
    expect(canAccessMobileRoute(AppRole.reseller, '/dealers/pricing'), isTrue);
  });

  test('admin keeps admin tools and partner-only statements remain restricted', () {
    expect(canAccessMobileRoute(AppRole.admin, '/catalog-controls'), isTrue);
    expect(canAccessMobileRoute(AppRole.admin, '/pricing/rules'), isTrue);
    expect(canAccessMobileRoute(AppRole.admin, '/admin/governance'), isTrue);
    expect(canAccessMobileRoute(AppRole.admin, '/monthly-statements'), isFalse);
  });

  test('client and unknown roles cannot access business management', () {
    for (final role in [AppRole.client, AppRole.publicUser, AppRole.unknown]) {
      for (final path in ['/customers', '/wallet', '/finance', '/admin/resellers',
        '/dealers', '/sim-inventory', '/pricing/customer', '/esims/tgt-bulk']) {
        expect(canAccessMobileRoute(role, path), isFalse, reason: path);
      }
    }
    expect(canAccessMobileRoute(AppRole.client, '/esims/detail'), isTrue);
    expect(canAccessMobileRoute(AppRole.unknown, '/profile'), isTrue);
    expect(canAccessMobileRoute(AppRole.unknown, '/packages'), isFalse);
  });
}
