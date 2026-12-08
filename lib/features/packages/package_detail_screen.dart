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

String _dataDisplay(MobilePackage p) {
  final value = p.dataLabel.replaceAllMapped(
    RegExp(r'(GB|MB)\s+\1\b', caseSensitive: false), (m) => m[1]!);
  return value.replaceAllMapped(RegExp(r'(\d)(GB|MB)\b', caseSensitive: false),
    (m) => '${m[1]} ${m[2]!.toUpperCase()}');
}

String _regionLabel(MobilePackage p) {
  final sku = p.id.toUpperCase();
  final provider = p.provider.toLowerCase();
  final key = p.operatorKey.toLowerCase().replaceAll('_', '-');
  final destination = p.destinationKey.toLowerCase();
  if (provider == 'worldmove' && sku.startsWith('WM-E-J1-O-')) return 'Europe';
  if (sku.startsWith('MOVISTAR-UNL-ASIA-')) return 'Asia';
  if (sku.startsWith('MOVISTAR-UNL-AMERICA-PLUS-')) return 'USA';
  if (sku.startsWith('WM-TR-') || sku.startsWith('WM-E-TR-') ||
      key == 'tsim-turkiye' || destination == 'turkey' || destination == 'turkiye') return 'Türkiye';
  if (const {'pluscell','pluscell-lite','balcell','balcell-lite'}.contains(key) &&
      !destination.contains('caucas') && !destination.contains('global')) return 'Europe & Balkans';
  return p.destination;
}

const _detailPhotos = <String, (String, String, String, String, String, String)>{
  'pluscell-lite': ('Split', 'https://thumb.wikimedia.org/wikipedia/commons/thumb/8/81/Panorama-Split.jpg/330px-Panorama-Split.jpg', 'https://commons.wikimedia.org/wiki/File:Panorama-Split.jpg', 'acediscovery', 'CC BY 4.0', 'https://creativecommons.org/licenses/by/4.0/'),
  'turkish-telekom': ('Ortaköy', 'https://thumb.wikimedia.org/wikipedia/commons/thumb/f/fa/Ortakoy-mosque-bosporus-bridge.jpg/330px-Ortakoy-mosque-bosporus-bridge.jpg', 'https://commons.wikimedia.org/wiki/File:Ortakoy-mosque-bosporus-bridge.jpg', 'Myriam Thyes', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
      'masorange': ('Paris', 'https://upload.wikimedia.org/wikipedia/commons/thumb/0/00/The_Eiffel_Tower_from_the_River_Seine.jpg/330px-The_Eiffel_Tower_from_the_River_Seine.jpg', 'https://commons.wikimedia.org/wiki/File:The_Eiffel_Tower_from_the_River_Seine.jpg', 'Eutouring', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
      'worldmove': ('Amsterdam', 'https://upload.wikimedia.org/wikipedia/commons/thumb/0/0c/Amsterdam_houses.jpg/250px-Amsterdam_houses.jpg', 'https://commons.wikimedia.org/wiki/File:Amsterdam_houses.jpg', 'Rudolphous', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
      'llamaya': ('Barcelona', 'https://upload.wikimedia.org/wikipedia/commons/thumb/4/48/Sagrada_familia.jpg/330px-Sagrada_familia.jpg', 'https://commons.wikimedia.org/wiki/File:Sagrada_familia.jpg', 'Ulrich Egert', 'CC BY 2.5', 'https://creativecommons.org/licenses/by/2.5/'),
      'orange-spain': ('Madrid', 'https://upload.wikimedia.org/wikipedia/commons/thumb/a/a5/Gran_Via%2C_Madrid.jpg/330px-Gran_Via%2C_Madrid.jpg', 'https://commons.wikimedia.org/wiki/File:Gran_Via,_Madrid.jpg', 'Nicolas Vigier', 'CC0', 'https://creativecommons.org/publicdomain/zero/1.0/'),
      'vodafone': ('Berlin', 'https://upload.wikimedia.org/wikipedia/commons/thumb/0/05/The_Brandenburg_Gate.jpg/330px-The_Brandenburg_Gate.jpg', 'https://commons.wikimedia.org/wiki/File:The_Brandenburg_Gate.jpg', 'Nirmal Dulal', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
      'ctexcel': ('London', 'https://upload.wikimedia.org/wikipedia/commons/thumb/a/a7/London-_Tower_Bridge.jpg/330px-London-_Tower_Bridge.jpg', 'https://commons.wikimedia.org/wiki/File:London-_Tower_Bridge.jpg', 'Jorge Franganillo', 'CC BY 2.0', 'https://creativecommons.org/licenses/by/2.0/'),
      'o2': ('Prague', 'https://upload.wikimedia.org/wikipedia/commons/thumb/2/22/Prague_castle_panorama.jpg/330px-Prague_castle_panorama.jpg', 'https://commons.wikimedia.org/wiki/File:Prague_castle_panorama.jpg', 'Estec sarl.', 'CC BY 3.0', 'https://creativecommons.org/licenses/by/3.0/'),
      'lebara': ('Lisbon', 'https://upload.wikimedia.org/wikipedia/commons/thumb/e/e9/Lisbon_OldCity_Panorama.jpg/330px-Lisbon_OldCity_Panorama.jpg', 'https://commons.wikimedia.org/wiki/File:Lisbon_OldCity_Panorama.jpg', 'Mgimelfarb', 'CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
    };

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
        decoration: BoxDecoration(color: _surface(context), borderRadius: const BorderRadius.vertical(top: Radius.circular(22)), border: Border(top: BorderSide(color: _border(context)))),
        child: SafeArea(top: false, minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(children: [
            Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Total price', style: TextStyle(color: _muted(context), fontSize: 12)),
              Text(_price(package), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: _ink(context), fontWeight: FontWeight.w900, fontSize: package.isPriceAvailable ? 22 : 14)),
              if (!package.isPriceAvailable)
                Text('Central pricing required', style: TextStyle(color: _muted(context), fontSize: 11)),
            ])),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: SizedBox(height: 49, child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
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
          _CoverageInformationRow(package: package),
          const SizedBox(height: 12),
          _PlanInformationCard(package: package, typeLabel: type),
          if (package.description.trim().isNotEmpty || !package.canPurchase) ...[
            const SizedBox(height: 12),
            _OverviewCard(package: package, isPhysical: physical),
          ],
          const SizedBox(height: 12),
          _ImportantNotesCard(package: package, isPhysical: physical),
          if (_photoForPackage(package) != null)
            _PhotoCredits(package: package),
        ],
      ),
    );
  }
}

(String, String, String, String, String, String)? _photoForPackage(MobilePackage package) {
    final operator = _operator(package);
    final region = switch (_regionLabel(package).toLowerCase()) {
      'europe' || 'eu' => 'europe', 'balkans' || 'europe & balkans' => 'balkans',
      'turkey' || 'turkiye' || 'türkiye' => 'turkey', 'asia' => 'asia',
      'usa' || 'us' || 'united states' => 'usa', 'caucasus' => 'caucasus', _ => 'global',
    };
    final photoKey = operator == 'Orange Europe' ? 'worldmove' : operator.toLowerCase().replaceAll(' ', '-');
    return region == 'europe' ? _detailPhotos[photoKey] :
        region == 'balkans' && photoKey == 'pluscell-lite' ? _detailPhotos['pluscell-lite'] :
        region == 'turkey' && (package.operatorKey.toLowerCase().replaceAll('_', '-') == 'tsim-turkiye' || operator.toLowerCase().contains('telekom')) ? _detailPhotos['turkish-telekom'] : null;
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.package, required this.typeLabel});
  final MobilePackage package;
  final String typeLabel;
  @override
  Widget build(BuildContext context) {
    final operator = _operator(package);
    final region = switch (_regionLabel(package).toLowerCase()) {
      'europe' || 'eu' => 'europe', 'balkans' || 'europe & balkans' => 'balkans',
      'turkey' || 'turkiye' || 'türkiye' => 'turkey', 'asia' => 'asia',
      'usa' || 'us' || 'united states' => 'usa', 'caucasus' => 'caucasus', _ => 'global',
    };
    final photo = _photoForPackage(package);
    return Stack(children: [
      Padding(padding: const EdgeInsets.only(bottom: 55), child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(height: 190, child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFFE2EBF2)),
          if (photo != null)
            Image.network(photo.$2, fit: BoxFit.cover, alignment: Alignment.centerRight,
              cacheWidth: 720, errorBuilder: (_, _, _) => Image.asset(
                'assets/images/products/destination_$region.png', fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink()))
          else
            Image.asset('assets/images/products/destination_$region.png', fit: BoxFit.cover,
              alignment: Alignment.centerRight, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [Color(0xFFF7FBFF), Color(0xE6F7FBFF), Color(0x15FFFFFF)],
            stops: [0, .40, 1]))),
          Positioned(left: 16, right: 16, top: 18, child: Row(children: [
            Expanded(child: Align(alignment: Alignment.centerLeft,
              child: _PlanOperatorLogo(operator: operator, height: 40))),
            if (package.canPurchase) const _LiveBadge(),
          ])),
          Positioned(left: 16, right: 16, bottom: 48, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(operator, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF102238), fontSize: 24, fontWeight: FontWeight.w900)),
              Text('$typeLabel · ${_regionLabel(package)}',
                style: const TextStyle(color: Color(0xFF334155), fontSize: 13, fontWeight: FontWeight.w600)),
            ])),
        ])),
      )),
      Positioned(left: 12, right: 12, bottom: 0, child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _surface(context), borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border(context), width: 1.2),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: _dark(context) ? .18 : .07),
            blurRadius: 16, offset: const Offset(0, 5))]),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_dataDisplay(package), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _ink(context), fontSize: 32, fontWeight: FontWeight.w900, height: 1.1)),
            if (package.isPriceAvailable) Text(_price(package),
              style: const TextStyle(color: _blue, fontSize: 22, fontWeight: FontWeight.w900)),
          ])),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(color: Color.alphaBlend(_amber.withValues(alpha: .14), _surface(context)),
              borderRadius: BorderRadius.circular(22)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.calendar_month_outlined, color: _amber, size: 19),
              const SizedBox(width: 5),
              Text(package.validityLabel, style: TextStyle(color: _ink(context), fontWeight: FontWeight.w800, fontSize: 12)),
            ])),
        ]),
      )),
    ]);
  }
}

class _PhotoCredits extends StatelessWidget {
  const _PhotoCredits({required this.package});
  final MobilePackage package;
  @override
  Widget build(BuildContext context) {
    final photo = _photoForPackage(package);
    if (photo == null) return const SizedBox.shrink();
    return ExpansionTile(
      dense: true,
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text('Photo credits', style: TextStyle(color: _muted(context), fontSize: 11)),
      children: [Padding(padding: const EdgeInsets.all(8),
        child: SelectableText('${photo.$1} — ${photo.$4} / Wikimedia Commons\n${photo.$5}\n${photo.$3}\n${photo.$6}\nDisplayed with crop and gradient.',
          style: TextStyle(color: _muted(context), fontSize: 11)))],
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
        '${package.name} provides ${_dataDisplay(package)} of high-speed data '
        'for ${package.validityLabel} across ${_regionLabel(package)}.';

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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Plan Information', style: TextStyle(color: _ink(context), fontSize: 18, fontWeight: FontWeight.w900)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _FeatureTile(icon: Icons.sim_card_outlined, label: 'SIM Type', value: typeLabel, accent: _blue)),
        const SizedBox(width: 8),
        Expanded(child: _FeatureTile(icon: Icons.storage_rounded, label: 'Data', value: _dataDisplay(package), accent: const Color(0xFF10B981))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _FeatureTile(icon: Icons.calendar_month_outlined, label: 'Validity', value: package.validityLabel, accent: _amber)),
        const SizedBox(width: 8),
        Expanded(child: _FeatureTile(icon: Icons.language_rounded, label: 'Coverage', value: _regionLabel(package), accent: const Color(0xFF8B5CF6))),
      ]),
      const SizedBox(height: 10),
      Container(padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: _surface(context), borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          _IconDataRow(icon: Icons.autorenew_rounded, label: 'Renewal', value: package.renewalLabel),
          Divider(height: 1, color: _border(context).withValues(alpha: .45)),
          _IconDataRow(icon: Icons.phone_in_talk_outlined, label: 'Voice / SMS', value: package.voiceSmsLabel),
        ])),
    ]);
  }
}


class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.icon, required this.label, required this.value, required this.accent});
  final IconData icon;
  final String label, value;
  final Color accent;
  @override
  Widget build(BuildContext context) => Container(
    height: 66, padding: const EdgeInsets.symmetric(horizontal: 9),
    decoration: BoxDecoration(color: _surface(context), borderRadius: BorderRadius.circular(16)),
    child: Row(children: [
      Container(width: 34, height: 34,
        decoration: BoxDecoration(shape: BoxShape.circle,
          color: Color.alphaBlend(accent.withValues(alpha: .16), _surface(context))),
        child: Icon(icon, color: accent, size: 20)),
      const SizedBox(width: 8),
      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _muted(context), fontSize: 11)),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _ink(context), fontWeight: FontWeight.w800, fontSize: 13)),
      ])),
    ]),
  );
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
      Text('Coverage', style: TextStyle(color: _ink(context), fontSize: 18, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      if (codes.isEmpty) Text('Country coverage not specified', style: TextStyle(color: _muted(context)))
      else Row(children: [
        Expanded(child: Wrap(spacing: 5, runSpacing: 5, children: [
          for (final code in codes.take(5)) Tooltip(message: countries[code]!.name,
            child: SizedBox(width: 45, child: Column(mainAxisSize: MainAxisSize.min, children: [
              _PlanFlag(code: code, region: '', size: 30),
              const SizedBox(height: 3),
              Text(code == 'GB' ? 'UK' : countries[code]!.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                style: TextStyle(color: _muted(context), fontSize: 9)),
            ]))),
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

    return Container(
      decoration: BoxDecoration(color: _surface(context), borderRadius: BorderRadius.circular(16), border: Border.all(color: _border(context))),
      child: ExpansionTile(
        shape: const RoundedRectangleBorder(side: BorderSide.none),
        collapsedShape: const RoundedRectangleBorder(side: BorderSide.none),
        leading: const Icon(Icons.info_outline, color: _amber),
        title: Text('Important notes', style: TextStyle(color: _ink(context), fontWeight: FontWeight.w800)),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [Container(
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
      )],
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
