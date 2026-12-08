import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/currency/currency_controller.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/tokens/b2b_tokens.dart';
import 'package_catalog.dart';

const _blue = Color(0xFF03A9F4);
const _amber = Color(0xFFF59E0B);
bool _dark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;
Color _surface(BuildContext context) => _dark(context) ? const Color(0xFF142131) : Colors.white;
Color _border(BuildContext context) => _dark(context) ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
Color _ink(BuildContext context) => _dark(context) ? const Color(0xFFF1F5F9) : const Color(0xFF18283D);
Color _muted(BuildContext context) => _dark(context) ? const Color(0xFFB5C3D3) : const Color(0xFF475569);
String _price(MobilePackage p) => p.isPriceAvailable ? CurrencyController.instance.format(p.price, fromCurrency: p.currency) : 'Contact Admin';
String _operator(MobilePackage p) {
  final sku = p.id.toUpperCase();
  final key = p.operatorKey.toLowerCase().replaceAll('_', '-');
  if (p.provider.toLowerCase() == 'tiekom') return 'MasOrange';
  if (sku.startsWith('LYCA-')) return 'Llamaya';
  if (const {'PE_693930774D206','PE_693930774C083','PE_6939307749127'}.contains(sku)) return 'Orange Spain';
  if (sku.startsWith('WM-E-J1-WLD-')) return 'Orange World';
  if (sku.startsWith('WM-E-J1-O-')) return 'Orange Europe';
  if (sku.startsWith('WM-E-J1-O2EU-')) return 'O2';
  if (sku.startsWith('WM-E-J1-LBES-')) return 'Lebara';
  if (sku.startsWith('WM-E-J1-VDFES-')) return 'Vodafone';
  if (sku.startsWith('WM-TR-') || sku.startsWith('WM-E-TR-')) return 'Turkcell';
  return switch (key) { 'ctexcel' => 'CTExcel', 'vodafone' => 'Vodafone', 'llamaya' => 'Llamaya', 'masorange' => 'MasOrange', 'o2' => 'O2', 'lebara' => 'Lebara', _ => p.displayProvider };
}

class PackageDetailScreen extends StatelessWidget {
  const PackageDetailScreen({super.key, required this.package});
  final MobilePackage package;
  @override
  Widget build(BuildContext context) {
    final physical = package.packageType.toLowerCase() == 'simcard';
    final type = physical ? 'SIM Card' : 'eSIM';
    return Scaffold(
      backgroundColor: _dark(context) ? const Color(0xFF0C1422) : const Color(0xFFF3F6FA),
      appBar: AppBar(title: const Text('Plan Details'), centerTitle: false,
        backgroundColor: _dark(context) ? const Color(0xFF0C1422) : const Color(0xFFF3F6FA),
        foregroundColor: _ink(context)),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: _surface(context), border: Border(top: BorderSide(color: _border(context)))),
        child: SafeArea(top: false, minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(children: [
            Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Price', style: TextStyle(color: _muted(context), fontSize: 12)),
              Text(_price(package), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: _ink(context), fontWeight: FontWeight.w900, fontSize: package.isPriceAvailable ? 22 : 14)),
              if (!package.isPriceAvailable)
                Text('Central pricing required', style: TextStyle(color: _muted(context), fontSize: 11)),
            ])),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: SizedBox(height: 49, child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: package.canPurchase ? () => context.push('/checkout', extra: package) : null,
              icon: Icon(package.canPurchase ? Icons.shopping_cart_outlined : Icons.lock_outline, size: 19),
              label: Text(package.canPurchase ? 'Add to cart' : 'Unavailable',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            ))),
          ]),
        ),
      ),
      body: ListView(
        padding: WorkspaceLayout.pagePadding(context, top: 8, bottom: 20, maxWidth: 740),
        children: [
          _ProductCard(package: package, typeLabel: type),
          const SizedBox(height: 12),
          _DetailCard(title: 'Coverage', child: _CoverageInformationRow(package: package)),
          const SizedBox(height: 12),
          _PlanInformationCard(package: package, typeLabel: type),
          if (package.description.trim().isNotEmpty || !package.canPurchase) ...[
            const SizedBox(height: 12),
            _OverviewCard(package: package, isPhysical: physical),
          ],
          const SizedBox(height: 12),
          _ImportantNotesCard(package: package, isPhysical: physical),
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.package, required this.typeLabel});
  final MobilePackage package;
  final String typeLabel;
  @override
  Widget build(BuildContext context) {
    final operator = _operator(package);
    final region = switch (package.destinationKey.toLowerCase()) {
      'europe' || 'eu' => 'europe', 'balkans' => 'balkans',
      'turkey' || 'turkiye' => 'turkey', 'asia' => 'asia',
      'usa' || 'us' => 'usa', 'caucasus' => 'caucasus', _ => 'global',
    };
    return Material(
      color: _surface(context), elevation: _dark(context) ? 1 : 2,
      surfaceTintColor: Colors.transparent, clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: _border(context), width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 112, child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFFE2EBF2)),
          Image.asset('assets/images/products/destination_$region.png',
            fit: BoxFit.cover, alignment: Alignment.centerRight,
            errorBuilder: (_, _, _) => const SizedBox.shrink()),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [Color(0xFFFFFFFF), Color(0xEFFFFFFF), Color(0x22FFFFFF)],
            stops: [0, .38, 1]))),
          Positioned(left: 14, top: 14, right: 14, child: Row(children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: _PlanOperatorLogo(operator: operator, height: 30))),
            if (package.canPurchase) const _LiveBadge(),
          ])),
          Positioned(left: 14, bottom: 12, right: 14, child: Text(operator,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFF18283D), fontSize: 20, fontWeight: FontWeight.w900))),
        ])),
        Divider(height: 1, color: _border(context)),
        Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(package.dataLabel, style: TextStyle(color: _ink(context), fontSize: 30, fontWeight: FontWeight.w900)),
            Text('${package.destination} · $typeLabel', style: TextStyle(color: _muted(context), fontWeight: FontWeight.w600)),
          ])),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(color: Color.alphaBlend(_amber.withValues(alpha: .12), _surface(context)),
              borderRadius: BorderRadius.circular(10), border: Border.all(color: _amber)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.calendar_month_outlined, size: 18, color: _amber),
              const SizedBox(width: 5),
              Text(package.validityLabel, style: TextStyle(color: _ink(context), fontWeight: FontWeight.w800)),
            ])),
        ])),
      ]),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.package, required this.isPhysical});

  final MobilePackage package;
  final bool isPhysical;

  @override
  Widget build(BuildContext context) {
    final fallback =
        '${package.name} provides ${package.dataLabel} of high-speed data '
        'for ${package.validityLabel} across ${package.destination}.';

    return _DetailCard(
      title: 'Overview',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            package.description.trim().isEmpty ? fallback : package.description,
            style: TextStyle(color: _muted(context), height: 1.5),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Color.alphaBlend(_blue.withValues(alpha: .08), _surface(context)),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: _border(context)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: _blue,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    !package.canPurchase
                        ? 'This package is currently unavailable for checkout.'
                        : isPhysical
                            ? 'This SIM Card is available for B2B ordering.'
                            : 'This eSIM can be provisioned after checkout.',
                    style: TextStyle(
                      color: _ink(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanInformationCard extends StatelessWidget {
  const _PlanInformationCard({required this.package, required this.typeLabel});

  final MobilePackage package;
  final String typeLabel;

  @override
  Widget build(BuildContext context) {
    return _DetailCard(
      title: 'Plan Information',
      child: Column(
        children: [
          _IconDataRow(
            icon: Icons.sim_card_outlined,
            label: 'Type',
            value: typeLabel,
          ),
          const Divider(height: 1),
          _IconDataRow(
            icon: Icons.storage_rounded,
            label: 'Data',
            value: package.dataLabel,
          ),
          const Divider(height: 1),
          _IconDataRow(
            icon: Icons.calendar_month_outlined,
            label: 'Validity',
            value: package.validityLabel,
          ),
          const Divider(height: 1),
          _IconDataRow(
            icon: Icons.autorenew_rounded,
            label: 'Renewal',
            value: package.renewalLabel,
          ),
          const Divider(height: 1),
          _IconDataRow(
            icon: Icons.phone_in_talk_outlined,
            label: 'Voice / SMS',
            value: package.voiceSmsLabel,
          ),
        ],
      ),
    );
  }
}


class _CoverageInformationRow extends StatelessWidget {
  const _CoverageInformationRow({required this.package});
  final MobilePackage package;
  @override
  Widget build(BuildContext context) {
    final countries = <String, PackageCountry>{};
    for (final country in package.supportedCountries) {
      final code = country.code.trim().toUpperCase();
      if (RegExp(r'^[A-Z]{2}$').hasMatch(code)) countries.putIfAbsent(code, () => country);
    }
    const priority = ['DE','FR','ES','IT','GB','TR','NL','CH','US'];
    final codes = countries.keys.toList()..sort((a,b) {
      final ai = priority.indexOf(a), bi = priority.indexOf(b);
      final rank = (ai < 0 ? priority.length : ai).compareTo(bi < 0 ? priority.length : bi);
      return rank == 0 ? a.compareTo(b) : rank;
    });
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(package.destination, style: TextStyle(color: _ink(context), fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (codes.isEmpty) Text('Country coverage not specified', style: TextStyle(color: _muted(context)))
      else Row(children: [
        Expanded(child: Wrap(spacing: 5, runSpacing: 5, children: [
          for (final code in codes.take(5)) Tooltip(message: countries[code]!.name,
            child: _PlanFlag(code: code, region: '', size: 24)),
          if (codes.length > 5) Text('+${codes.length - 5}', style: TextStyle(color: _muted(context), fontWeight: FontWeight.w700)),
        ])),
        TextButton(onPressed: () => showModalBottomSheet<void>(context: context,
          isScrollControlled: true, showDragHandle: true,
          builder: (ctx) => SafeArea(child: SizedBox(height: MediaQuery.sizeOf(ctx).height * .6,
            child: Column(children: [
              Padding(padding: const EdgeInsets.all(12), child: Text('Coverage · ${codes.length}',
                style: Theme.of(ctx).textTheme.titleMedium)),
              Expanded(child: ListView.builder(itemCount: codes.length, itemBuilder: (_, i) {
                final code = codes[i];
                return ListTile(dense: true, leading: _PlanFlag(code: code, region: '', size: 28),
                  title: Text(countries[code]!.name), trailing: Text(code));
              })),
            ])))),
          child: const Text('View all', style: TextStyle(color: _blue, fontWeight: FontWeight.w700))),
      ]),
    ]);
  }
}

class _ImportantNotesCard extends StatelessWidget {
  const _ImportantNotesCard({required this.package, required this.isPhysical});

  final MobilePackage package;
  final bool isPhysical;

  @override
  Widget build(BuildContext context) {
    final voiceSmsExcluded = const {'not included', 'data only', 'data-only', 'no'}.contains(package.voiceSmsLabel.trim().toLowerCase());

    return _DetailCard(
      title: 'Important notes',
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Color.alphaBlend(_amber.withValues(alpha: .08), _surface(context)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border(context)),
        ),
        child: Column(
          children: [
            if (voiceSmsExcluded) ...[
              const _NoteLine(
                icon: Icons.warning_amber_rounded,
                color: Color(0xFFF59E0B),
                text:
                    'This is a data-only plan. Voice calls and SMS are not included.',
              ),
              const Divider(height: 24),
            ],
            _NoteLine(
              icon: Icons.info_outline_rounded,
              color: _blue,
              text: isPhysical
                  ? 'The physical SIM identifier may be required during checkout.'
                  : 'Installation details become available after provisioning.',
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.child, this.title});

  final Widget child;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border(context), width: 1.2),
        boxShadow: theme.brightness == Brightness.light
            ? B2BShadows.card
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: _ink(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          child,
        ],
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFE2F8E9),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'Live',
        style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w900),
      ),
    );
  }
}

class _IconDataRow extends StatelessWidget {
  const _IconDataRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _blue),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: _muted(context)),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: _ink(context),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoteLine extends StatelessWidget {
  const _NoteLine({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: _ink(context), height: 1.45),
          ),
        ),
      ],
    );
  }
}

class _PlanFlag extends StatelessWidget {
  const _PlanFlag({required this.code, required this.region, this.size = 32});
  final double size;
  final String code, region;

  @override
  Widget build(BuildContext context) {
    final normalized = code.trim().toLowerCase();
    const local = {'eu', 'tr', 'us', 'de', 'es', 'fr', 'gb', 'it'};
    Widget placeholder() => SizedBox(width: size, height: size,
      child: Icon(Icons.public, size: size, color: Theme.of(context).colorScheme.outline));
    Widget png() => Image.asset(
      'icons/flags/png100px/$normalized.png',
      package: 'country_icons', width: size, height: size, fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder(),
    );
    if (!RegExp(r'^[a-z]{2}$').hasMatch(normalized)) return placeholder();
    return ClipOval(
      child: local.contains(normalized)
        ? Image.asset('assets/images/dashboard/flag_$normalized.png',
            width: size, height: size, fit: BoxFit.cover,
            errorBuilder: (_, _, _) => png())
        : png(),
    );
  }
}


class _PlanOperatorLogo extends StatelessWidget {
  const _PlanOperatorLogo({required this.operator, this.height = 22, this.onDarkHeader = false});
  final bool onDarkHeader;
  final double height;
  final String operator;
  @override
  Widget build(BuildContext context) {
    final name = operator.toLowerCase();
    final raster = name.contains('llamaya') || name.contains('lyca')
        ? 'operator_llamaya.webp'
        : name.contains('turkcell') ? 'operator_turkcell.png'
        : name == 'o2' ? 'operator_o2.png'
        : name == 'lebara' ? 'operator_lebara.png' : null;
    if (raster != null) {
      return Container(
        height: name == 'lebara' ? 24 : height,
        constraints: BoxConstraints(maxWidth: name == 'lebara' ? 90 : height * 4.8),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Image.asset('assets/branding/$raster',
          fit: BoxFit.contain, semanticLabel: operator,
          errorBuilder: (_, _, _) => Text(operator,
            style: Theme.of(context).textTheme.labelSmall)),
      );
    }
    final asset = name.contains('vodafone') ? 'vodafone'
        : name.contains('orange') && !name.contains('masorange') ? 'orange'
        : name.contains('kpn') ? 'kpn'
        : name.contains('movistar') ? 'movistar'
        : name.contains('pluscell') ? 'pluscell'
        : name.contains('ctexcel') ? 'ctexcel'
        : name.contains('masorange') ? 'masorange'
        : name.contains('telekom') || name == 't.t turkey' ? 'turktelekom'
        : name == 'ee' || name == 'e.e' ? 'ee' : null;
    if (asset == null) {
      return Text(operator, maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10));
    }
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: SvgPicture.asset('assets/branding/operator_$asset.svg',
        fit: BoxFit.contain, alignment: Alignment.centerLeft,
        colorFilter: onDarkHeader ? const ColorFilter.mode(Colors.white, BlendMode.srcIn) : null,
        semanticsLabel: operator),
    );
  }
}
