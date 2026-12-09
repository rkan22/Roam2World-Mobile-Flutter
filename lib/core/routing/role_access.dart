import 'app_role.dart';

/// Navigation protection only; API authorization remains server-side.
bool canAccessMobileRoute(AppRole role, String path) {
  if (path == '/dashboard' ||
      path == '/profile' ||
      path == '/settings' ||
      path == '/support')
    return true;
  if (role == AppRole.unknown) return false;
  if (path == '/admin' ||
      path.startsWith('/admin/') ||
      path == '/pricing/rules' ||
      path == '/notifications/rules' ||
      path == '/catalog-controls') {
    return role == AppRole.admin;
  }
  if (path == '/dealers' || path.startsWith('/dealers/')) {
    return role == AppRole.reseller || role == AppRole.admin;
  }
  if (path == '/customers/register') return role.isPartner;
  if (path == '/pricing/customer') return role.isPartner;
  if (path == '/monthly-statements') {
    return role.isPartner;
  }
  if (const {
    '/customers',
    '/clients',
    '/finance',
    '/wallet',
    '/operations',
    '/provider-tools/usage',
    '/provider-tools/renew',
    '/sim-converter',
    '/sim-tools',
    '/sim-management',
    '/sim-inventory',
    '/sim-cards',
    '/sim-cards/orders',
    '/esims/tgt-bulk',
    '/activation-queue',
  }.contains(path)) {
    return role.isPartner || role == AppRole.admin;
  }
  return const {
    '/packages',
    '/packages/detail',
    '/checkout',
    '/checkout/success',
    '/esims',
    '/esims/detail',
    '/esims/history',
    '/orders',
    '/orders/detail',
    '/reports',
    '/notifications',
    '/roam-lpa',
  }.contains(path);
}
