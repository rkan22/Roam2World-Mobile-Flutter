import 'package:material_ui/material_ui.dart';
import '../../shared/widgets/currency_switcher_button.dart';
import '../kpn/kpn_bulk_screen.dart';
import '../sim_stock/sim_stock_screen.dart';
import '../worldmove/worldmove_bulk_screen.dart';

import '../worldmove/worldmove_fixed_screen.dart';
import '../masorange/masorange_catalog_screen.dart';
import '../pluscell/pluscell_catalog_screen.dart';
import '../pluscell/pluscell_line_screen.dart';
import '../pluscell/pluscell_operations.dart';
import '../kpn/kpn_daily_screen.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/app_router.dart';
import '../../design_system/components/b2b_sim_icon.dart';
import '../../design_system/components/b2b_surface.dart';
import '../../design_system/tokens/b2b_tokens.dart';

class SimToolsScreen extends StatelessWidget {
  const SimToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final primaryTools = [
      _SimTool(
        'My SIMs & eSIMs',
        'Manage your lines',
        Icons.sim_card_outlined,
        () => context.push(AppRoutes.esims),
        physical: false,
      ),
      _SimTool(
        'SIM Stock',
        'Owned inventory',
        Icons.inventory_2_outlined,
        () => _open(context, const SimStockScreen()),
        physical: true,
      ),
      _SimTool(
        'Bulk Top-up',
        'Fixed packages',
        Icons.playlist_add_check_rounded,
        () => _open(context, const WorldmoveBulkScreen()),
      ),
      _SimTool(
        'SIM Converter',
        'Activation code tools',
        Icons.sync_alt_rounded,
        () => context.push(AppRoutes.simConverter),
      ),
    ];

    final operatorTools = [
      _SimTool(
        'KPN Daily Top-up',
        'Physical SIM daily packages',
        Icons.sim_card_outlined,
        () => _open(context, const KpnDailyScreen()),
        physical: true,
      ),
      _SimTool(
        'KPN Daily Bulk',
        'Daily packages for multiple SIMs',
        Icons.playlist_add_check_rounded,
        () => _open(context, const KpnBulkScreen()),
      ),
      _SimTool(
        'Pluscell eSIM',
        'Europe packages and prices',
        Icons.memory_rounded,
        () => _open(context, const PluscellCatalogScreen()),
        physical: false,
      ),
      _SimTool(
        'Pluscell Physical SIM',
        'OTA inventory and packages',
        Icons.sim_card_outlined,
        () => _open(
          context,
          const PluscellLineScreen(operation: PluscellOperation.ota),
        ),
        physical: true,
      ),
      _SimTool(
        'MasOrange',
        'SIM and eSIM packages',
        Icons.sim_card_outlined,
        () => _open(context, const MasOrangeCatalogScreen()),
      ),
      _SimTool(
        'Operator Packages',
        'Pluscell Lite, KPN and Turkcell',
        Icons.layers_outlined,
        () => _open(context, const WorldmoveFixedScreen()),
      ),
      _SimTool(
        'Bulk Top-up / TGT',
        'Supported bulk operations',
        Icons.playlist_add_check_rounded,
        () => context.push(AppRoutes.tgtBulkOperations),
      ),
    ];

    final historyTools = [
      _SimTool(
        'eSIM History',
        'Lifecycle and usage records',
        Icons.history_rounded,
        () => context.push(AppRoutes.esimHistory),
      ),
      _SimTool(
        'Order SIM Cards',
        'Physical SIM inventory',
        Icons.shopping_cart_outlined,
        () => context.push(AppRoutes.simCards),
        physical: true,
      ),
      _SimTool(
        'SIM Orders',
        'Stock order history',
        Icons.local_shipping_outlined,
        () => context.push(AppRoutes.simCardOrders),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('SIM Management'),
        actions: const [CurrencySwitcherButton(), SizedBox(width: 12)],

        leading: IconButton(
          onPressed: () => context.canPop()
              ? context.pop()
              : context.go(AppRoutes.dashboard),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          B2BSpacing.lg,
          B2BSpacing.md,
          B2BSpacing.lg,
          B2BSpacing.xxl,
        ),
        children: [
          Text(
            'Manage your connectivity',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          const Text('Inventory, top-ups and SIM lifecycle tools.'),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 760
                  ? 4
                  : constraints.maxWidth < 280 ||
                        MediaQuery.textScalerOf(context).scale(1) > 1.3
                  ? 1
                  : 2;

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: primaryTools.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent:
                      155 *
                      MediaQuery.textScalerOf(
                        context,
                      ).scale(1).clamp(1.0, 2.0).toDouble(),
                ),
                itemBuilder: (context, index) =>
                    _QuickTool(tool: primaryTools[index]),
              );
            },
          ),
          const SizedBox(height: 24),
          _ToolSection(title: 'Operator services', tools: operatorTools),
          const SizedBox(height: 24),
          _ToolSection(title: 'Orders & History', tools: historyTools),
        ],
      ),
    );
  }

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }
}

class _SimTool {
  const _SimTool(
    this.title,
    this.description,
    this.icon,
    this.onTap, {
    this.physical,
  });

  final String title;
  final String description;
  final IconData icon;
  final VoidCallback onTap;
  final bool? physical;

  Widget visual(BuildContext context, double size) {
    if (physical != null) {
      return B2BSimIcon(physical: physical!, size: size);
    }

    return Icon(icon, size: size, color: Theme.of(context).colorScheme.primary);
  }
}

class _QuickTool extends StatelessWidget {
  const _QuickTool({required this.tool});
  final _SimTool tool;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return B2BSurface(
      padding: const EdgeInsets.all(14),
      onTap: tool.onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          tool.visual(context, 36),
          const SizedBox(height: 10),
          Text(
            tool.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tool.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ToolSection extends StatelessWidget {
  const _ToolSection({required this.title, required this.tools});

  final String title;
  final List<_SimTool> tools;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        B2BSurface(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < tools.length; index++) ...[
                ListTile(
                  leading: tools[index].visual(context, 30),
                  title: Text(
                    tools[index].title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(tools[index].description),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: tools[index].onTap,
                ),
                if (index < tools.length - 1)
                  const Divider(height: 1, indent: 60),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
