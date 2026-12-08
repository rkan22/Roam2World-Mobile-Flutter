import 'package:go_router/go_router.dart';
import '../../design_system/components/b2b_workspace.dart';
import '../auth/auth_state.dart';
import 'app_role.dart';
import 'role_access.dart';
import '../../features/auth/auth_repository.dart';
import '../../features/auth/biometric_unlock_screen.dart';
import '../../features/sim_cards/sim_card_order_history_screen.dart';
import '../../features/sim_cards/sim_cards_screen.dart';
import '../../features/auth/forgot_password_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/checkout/checkout_screen.dart';
import '../../features/checkout/order_success_screen.dart';
import '../../features/customers/customers_screen.dart';
import '../../features/customers/register_customer_screen.dart';
import '../../features/dashboard/role_dashboard_screen.dart';
import '../../features/esims/esim_catalog.dart';
import '../../features/esims/esim_detail_screen.dart';
import '../../features/esims/esim_history_screen.dart';
import '../../features/esims/esims_screen.dart';
import '../../features/esims/bulk_topup_screen.dart';
import '../../features/admin/admin_commercial_screen.dart';
import '../../features/admin/admin_governance_screen.dart';
import '../../features/admin/admin_partners_screen.dart';
import '../../features/admin/admin_routing_screen.dart';
import '../../features/admin/admin_whatsapp_screen.dart';
import '../../features/admin/manual_fulfillment_screen.dart';
import '../../features/admin/provider_callback_logs_screen.dart';
import '../../features/admin/provider_health_screen.dart';
import '../../features/admin/provider_retry_screen.dart';
import '../../features/notifications/notification_rules_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/esim_manager/roam_lpa_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/operations/operations_center_screen.dart';
import '../../features/orders/order_detail_screen.dart';
import '../../features/orders/order_history.dart';
import '../../features/orders/order_result.dart';
import '../../features/orders/orders_screen.dart';
import '../../features/packages/package_catalog.dart';
import '../../features/packages/package_detail_screen.dart';
import '../../features/packages/packages_screen.dart';
import '../../features/partners/dealer_network_screen.dart';
import '../../features/pricing/central_pricing_rules_screen.dart';
import '../../features/pricing/customer_pricing_screen.dart';
import '../../features/pricing/dealer_pricing_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/profile/settings_screen.dart';
import '../../features/provider_operations/provider_operations_screen.dart';
import '../../features/reports/reports_screen.dart';
import '../../features/sim_converter/sim_converter_screen.dart';
import '../../features/sim_tools/sim_tools_screen.dart';
import '../../features/sim_tools/owned_sim_inventory_screen.dart';
import '../../features/sim_tools/cxtravel_sim_management_screen.dart';
import '../../features/esims/activation_queue_screen.dart';
import '../../features/support/support_screen.dart';
import '../../features/wallet/role_finance_ledger_screen.dart';
import '../../features/wallet/wallet_screen.dart';
import '../../features/wallet/monthly_statements_screen.dart';

abstract final class AppRoutes {
  static const onboarding = '/onboarding';
  static const login = '/login';
  static const forgotPassword = '/forgot-password';
  static const biometricUnlock = '/biometric-unlock';
  static const dashboard = '/dashboard';
  static const packages = '/packages';
  static const packageDetail = '/packages/detail';
  static const checkout = '/checkout';
  static const checkoutSuccess = '/checkout/success';
  static const customers = '/customers';
  static const registerCustomer = '/customers/register';
  static const clients = '/clients';
  static const dealerNetwork = '/dealers';
  static const adminResellers = '/admin/resellers';
  static const adminDealers = '/admin/dealers';
  static const adminCommercial = '/admin/commercial';
  static const adminProviderRetry = '/admin/provider-retry';
  static const adminProviderCallbacks = '/admin/provider-callbacks';
  static const adminProviderHealth = '/admin/provider-health';
  static const adminRouting = '/admin/routing';
  static const adminManualFulfillment = '/admin/manual-fulfillment';
  static const adminGovernance = '/admin/governance';
  static const adminWhatsApp = '/admin/whatsapp';
  static const centralPricingRules = '/pricing/rules';
  static const customerPricing = '/pricing/customer';
  static const dealerPricing = '/dealers/pricing';
  static const finance = '/finance';
  static const monthlyStatements = '/monthly-statements';
  static const esims = '/esims';
  static const esimDetail = '/esims/detail';
  static const esimHistory = '/esims/history';
  static const tgtBulkOperations = '/esims/tgt-bulk';
  static const orders = '/orders';
  static const orderDetail = '/orders/detail';
  static const profile = '/profile';
  static const wallet = '/wallet';
  static const simCards = '/sim-cards';
  static const simCardOrders = '/sim-cards/orders';
  static const reports = '/reports';
  static const notifications = '/notifications';
  static const roamLpa = '/roam-lpa';
  static const nekokoLpa = roamLpa;
  static const notificationRules = '/notifications/rules';
  static const operations = '/operations';
  static const providerUsage = '/provider-tools/usage';
  static const providerRenew = '/provider-tools/renew';
  static const simConverter = '/sim-converter';
  static const simTools = '/sim-tools';
  static const cxtravelSimManagement = '/sim-management';
  static const catalogControls = '/catalog-controls';
  static const activationQueue = '/activation-queue';
  static const ownedSimInventory = '/sim-inventory';
  static const settings = '/settings';
  static const support = '/support';
}

GoRouter createAppRouter({
  String initialLocation = AppRoutes.onboarding,
}) => GoRouter(
  initialLocation: initialLocation,
  refreshListenable: AuthState.instance,
  redirect: (_, state) async {
    final auth = AuthState.instance;
    final path = state.uri.path;
    final isPublicRoute =
        path == AppRoutes.onboarding ||
        path == AppRoutes.login ||
        path == AppRoutes.forgotPassword ||
        path == AppRoutes.biometricUnlock;

    if (!auth.isAuthenticated && !isPublicRoute) {
      return AppRoutes.login;
    }
    if (auth.isAuthenticated &&
        (path == AppRoutes.login || path == AppRoutes.onboarding)) {
      return AppRoutes.dashboard;
    }
    if (auth.isAuthenticated && !isPublicRoute) {
      AppRole role = AppRole.unknown;
      try {
        final session = await AuthRepository().readStoredProfile();
        role = parseAppRole(session?.role);
      } catch (_) {
        // Do not grant privileged navigation if role lookup fails.
      }
      if (!auth.isAuthenticated) return AppRoutes.login;
      if (!canAccessMobileRoute(role, path)) return AppRoutes.dashboard;
    }
    return null;
  },
  routes: [
    GoRoute(
      path: AppRoutes.onboarding,
      builder: (_, _) => const OnboardingScreen(),
    ),
    GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
    GoRoute(
      path: AppRoutes.biometricUnlock,
      builder: (_, _) => const BiometricUnlockScreen(),
    ),
    GoRoute(
      path: AppRoutes.forgotPassword,
      builder: (_, _) => const ForgotPasswordScreen(),
    ),
    GoRoute(
      path: AppRoutes.dashboard,
      builder: (_, _) => const RoleDashboardScreen(),
    ),
    GoRoute(
      path: AppRoutes.packages,
      builder: (_, _) => B2BWorkspace(child: const PackagesScreen()),
    ),
    GoRoute(
      path: AppRoutes.packageDetail,
      redirect: (_, s) => s.extra is MobilePackage ? null : AppRoutes.packages,
      builder: (_, s) => B2BWorkspace(child: PackageDetailScreen(package: s.extra! as MobilePackage)),
    ),
    GoRoute(
      path: AppRoutes.checkout,
      redirect: (_, s) => s.extra is MobilePackage ? null : AppRoutes.packages,
      builder: (_, s) => B2BWorkspace(child: CheckoutScreen(package: s.extra! as MobilePackage)),
    ),
    GoRoute(
      path: AppRoutes.checkoutSuccess,
      redirect: (_, s) =>
          s.extra is MobileOrderResult ? null : AppRoutes.orders,
      builder: (_, s) => B2BWorkspace(child: OrderSuccessScreen(result: s.extra! as MobileOrderResult)),
    ),
    GoRoute(
      path: AppRoutes.customers,
      builder: (_, _) => B2BWorkspace(child: const CustomersScreen()),
    ),
    GoRoute(
      path: AppRoutes.registerCustomer,
      builder: (_, state) => B2BWorkspace(child: RegisterCustomerScreen(returnToCaller: state.extra == true)),
    ),
    GoRoute(
      path: AppRoutes.clients,
      builder: (_, _) => B2BWorkspace(child: const CustomersScreen()),
    ),
    GoRoute(
      path: AppRoutes.dealerNetwork,
      builder: (_, _) => B2BWorkspace(child: const DealerNetworkScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminResellers,
      builder: (_, _) => B2BWorkspace(child: const AdminPartnersScreen(type: AdminPartnerType.resellers)),
    ),
    GoRoute(
      path: AppRoutes.adminDealers,
      builder: (_, _) => B2BWorkspace(child: const AdminPartnersScreen(type: AdminPartnerType.dealers)),
    ),
    GoRoute(
      path: AppRoutes.adminCommercial,
      builder: (_, _) => B2BWorkspace(child: const AdminCommercialScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminProviderRetry,
      builder: (_, _) => B2BWorkspace(child: const ProviderRetryScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminProviderCallbacks,
      builder: (_, _) => B2BWorkspace(child: const ProviderCallbackLogsScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminProviderHealth,
      builder: (_, _) => B2BWorkspace(child: const ProviderHealthScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminRouting,
      builder: (_, _) => B2BWorkspace(child: const AdminRoutingScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminManualFulfillment,
      builder: (_, _) => B2BWorkspace(child: const ManualFulfillmentScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminGovernance,
      builder: (_, _) => B2BWorkspace(child: const AdminGovernanceScreen()),
    ),
    GoRoute(
      path: AppRoutes.adminWhatsApp,
      builder: (_, _) => B2BWorkspace(child: const AdminWhatsAppScreen()),
    ),
    GoRoute(
      path: AppRoutes.centralPricingRules,
      builder: (_, _) => B2BWorkspace(child: const CentralPricingRulesScreen()),
    ),
    GoRoute(
      path: AppRoutes.customerPricing,
      builder: (_, _) => B2BWorkspace(child: const CustomerPricingScreen()),
    ),
    GoRoute(
      path: AppRoutes.dealerPricing,
      builder: (_, _) => B2BWorkspace(child: const DealerPricingScreen()),
    ),
    GoRoute(
      path: AppRoutes.finance,
      builder: (_, _) => B2BWorkspace(child: const RoleFinanceLedgerScreen()),
    ),
    GoRoute(
      path: AppRoutes.monthlyStatements,
      builder: (_, _) => B2BWorkspace(child: const MonthlyStatementsScreen()),
    ),
    GoRoute(path: AppRoutes.esims, builder: (_, _) => B2BWorkspace(child: const EsimsScreen())),
    GoRoute(
      path: AppRoutes.esimHistory,
      builder: (_, _) => B2BWorkspace(child: const EsimHistoryScreen()),
    ),
    GoRoute(
      path: AppRoutes.tgtBulkOperations,
      builder: (_, _) => B2BWorkspace(child: const BulkTopupScreen()),
    ),
    GoRoute(
      path: AppRoutes.esimDetail,
      redirect: (_, s) => s.extra is MobileEsim ? null : AppRoutes.esims,
      builder: (_, s) => B2BWorkspace(child: EsimDetailScreen(initialEsim: s.extra! as MobileEsim)),
    ),
    GoRoute(
      path: AppRoutes.orders,
      builder: (_, s) => B2BWorkspace(child: OrdersScreen(
        initialOrderId: int.tryParse(s.uri.queryParameters['order_id'] ?? ''),
      )),
    ),
    GoRoute(
      path: AppRoutes.orderDetail,
      redirect: (_, s) =>
          s.extra is MobileOrderSummary ? null : AppRoutes.orders,
      builder: (_, s) => B2BWorkspace(child: OrderDetailScreen(order: s.extra! as MobileOrderSummary)),
    ),
    GoRoute(path: AppRoutes.profile, builder: (_, _) => B2BWorkspace(child: const ProfileScreen())),
    GoRoute(path: AppRoutes.wallet, builder: (_, _) => B2BWorkspace(child: const WalletScreen())),
    GoRoute(
      path: AppRoutes.simCards,
      builder: (_, _) => B2BWorkspace(child: const SimCardsScreen()),
    ),
    GoRoute(
      path: AppRoutes.simCardOrders,
      builder: (_, _) => B2BWorkspace(child: const SimCardOrderHistoryScreen()),
    ),
    GoRoute(path: AppRoutes.reports, builder: (_, _) => B2BWorkspace(child: const ReportsScreen())),
    GoRoute(
      path: AppRoutes.notifications,
      builder: (_, _) => B2BWorkspace(child: const NotificationsScreen()),
    ),
    GoRoute(
      path: AppRoutes.roamLpa,
      builder: (_, s) => B2BWorkspace(child: RoamLpaScreen(
        activationCode: s.extra is String ? s.extra! as String : null,
      )),
    ),
    GoRoute(
      path: AppRoutes.notificationRules,
      builder: (_, _) => B2BWorkspace(child: const NotificationRulesScreen()),
    ),
    GoRoute(
      path: AppRoutes.operations,
      builder: (_, _) => B2BWorkspace(child: const OperationsCenterScreen()),
    ),
    GoRoute(
      path: AppRoutes.providerUsage,
      builder: (_, _) => B2BWorkspace(child: const ProviderOperationsScreen(initialTab: 0)),
    ),
    GoRoute(
      path: AppRoutes.providerRenew,
      builder: (_, _) => B2BWorkspace(child: const ProviderOperationsScreen(initialTab: 1)),
    ),
    GoRoute(
      path: AppRoutes.simConverter,
      builder: (_, _) => B2BWorkspace(child: const SimConverterScreen()),
    ),
    GoRoute(
      path: AppRoutes.activationQueue,
      builder: (_, _) => B2BWorkspace(child: const ActivationQueueScreen()),
    ),
    GoRoute(
      path: AppRoutes.catalogControls,
      redirect: (_, _) => AppRoutes.adminGovernance,
    ),
    GoRoute(
      path: AppRoutes.cxtravelSimManagement,
      builder: (_, _) => B2BWorkspace(child: const CxtravelSimManagementScreen()),
    ),
    GoRoute(
      path: AppRoutes.ownedSimInventory,
      builder: (_, _) => B2BWorkspace(child: const OwnedSimInventoryScreen()),
    ),
    GoRoute(
      path: AppRoutes.simTools,
      builder: (_, _) => B2BWorkspace(child: const SimToolsScreen()),
    ),
    GoRoute(
      path: AppRoutes.settings,
      builder: (_, _) => B2BWorkspace(child: const SettingsScreen()),
    ),
    GoRoute(path: AppRoutes.support, builder: (_, _) => B2BWorkspace(child: const SupportScreen())),
  ],
);
