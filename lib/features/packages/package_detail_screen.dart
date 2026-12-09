import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/currency/currency_controller.dart';
import '../../design_system/components/b2b_workspace_layout.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/tokens/b2b_tokens.dart';
import 'package_catalog.dart';
import 'operator_cover_assets.dart';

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

class PackageDetailScreen extends StatelessWidget {
  const PackageDetailScreen({super.key, required this.package});
  final MobilePackage package;
  @override
  Widget build(BuildContext context) {
    final physical = package.packageType.toLowerCase() == 'simcard';
    final type = physical ? 'SIM Card' : 'eSIM';
    return Scaffold(
      backgroundColor: _dark(context) ? const Color(0xFF0C1422) : const Color(0xFFF3F6FA),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(22)),
          child: Row(children: [
            Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_dataDisplay(package)} · ${package.validityLabel}',
                maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              if (!package.isPriceAvailable) ...[
                const Text('Contact Admin', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                const Text('Central pricing required', style: TextStyle(color: Colors.white, fontSize: 11)),
              ],
            ])),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF0278B5),
                disabledBackgroundColor: const Color(0xFFD5E4EB),
                disabledForegroundColor: const Color(0xFF536A7A),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
              onPressed: package.canPurchase ? () => context.push('/checkout', extra: package) : null,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(child: Text(package.canPurchase ? 'Checkout ${_price(package)}' : 'Unavailable',
                  textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900))),
                const SizedBox(width: 4),
                Icon(package.canPurchase ? Icons.chevron_right_rounded : Icons.lock_outline, size: 19),
              ]),
            )),
          ]),
        ),
      ),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _ProductCard(package: package, typeLabel: type),
          Transform.translate(
            offset: const Offset(0, -20),
            child: Padding(
              padding: WorkspaceLayout.pagePadding(context, top: 0, bottom: 0, maxWidth: 740),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _PlanInformationCard(package: package, typeLabel: type),
          const SizedBox(height: 18),
          _CoverageInformationRow(package: package),
          if (package.description.trim().isNotEmpty || !package.canPurchase) ...[
            const SizedBox(height: 12),
            _OverviewCard(package: package, isPhysical: physical),
          ],
          const SizedBox(height: 12),
          _ImportantNotesCard(package: package, isPhysical: physical),
              ]),
            ),
          ),
        ],
      ),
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
    final region = switch (_regionLabel(package).toLowerCase()) {
      'europe' || 'eu' => 'europe', 'balkans' || 'europe & balkans' => 'balkans',
      'turkey' || 'turkiye' || 'türkiye' => 'turkey', 'asia' => 'asia',
      'usa' || 'us' || 'united states' => 'usa', 'caucasus' => 'caucasus', _ => package.countryCode.toUpperCase() == 'GB' ? 'europe' : 'global',
    };
    final topInset = MediaQuery.paddingOf(context).top;
    final key = package.operatorKey.toLowerCase().replaceAll('_', '-');
    final label = operator.toLowerCase();
    final flags = region == 'balkans' && (key == 'pluscell-lite' || key == 'balcell-lite' || label.contains('pluscell lite'))
        ? const ['EU', 'TR', 'RS']
        : region == 'balkans' && (const {'pluscell', 'balcell', 'tsim'}.contains(key) || label == 'pluscell')
        ? const ['EU', 'TR', 'RS', 'BA', 'MK', 'AL']
        : switch (region) {
            'turkey' => const ['TR'],
            'europe' => const ['EU'],
            'usa' => const ['US'],
            _ => package.supportedCountries.map((c) => c.code.trim().toUpperCase())
                .where((c) => RegExp(r'^[A-Z]{2}$').hasMatch(c)).toSet().take(5).toList(),
          };
    final heroFlags = flags.isNotEmpty ? flags : [
      if (RegExp(r'^[A-Z]{2}$').hasMatch(package.countryCode.toUpperCase())) package.countryCode.toUpperCase(),
    ];
    return SizedBox(
      height: 300 + topInset,
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xFF123550)),
        Image.asset(operatorCoverAsset(package, region),
          fit: BoxFit.cover, filterQuality: FilterQuality.high, errorBuilder: (_, _, _) => const SizedBox.shrink()),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Color(0x65081421), Colors.transparent, Color(0x00081421), Color(0xB8081421)],
          stops: [0, .25, .48, 1],
        ))),
        Positioned(top: topInset + 8, left: 14, right: 14, child: Row(children: [
          Material(color: const Color(0xCC142131), borderRadius: BorderRadius.circular(15),
            child: IconButton(
              tooltip: 'Back',
              color: Colors.white,
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
              onPressed: () { if (context.canPop()) { context.pop(); } else { context.go('/packages'); } },
            )),
          const SizedBox(width: 10),
          const Expanded(child: Text('Plan Details', textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
          const SizedBox(width: 10),
          if (package.canPurchase) const _LiveBadge() else const SizedBox(width: 48),
        ])),
        Positioned(left: 16, right: 16, bottom: 37, child: Column(children: [
          if (heroFlags.isNotEmpty)
            Wrap(alignment: WrapAlignment.center, spacing: 5, runSpacing: 4, children: [
              for (final code in heroFlags)
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: _PlanFlag(code: code, region: region, size: heroFlags.length == 1 ? 59 : 34),
                ),
            ])
          else
            const Icon(Icons.public_rounded, color: Colors.white, size: 46),
          const SizedBox(height: 9),
          Text(_regionLabel(package), textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w900,
              shadows: [Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 2))])),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: _PlanOperatorLogo(operator: operator, height: 23),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xD012334D),
              borderRadius: BorderRadius.circular(20), border: Border.all(color: _blue)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(typeLabel == 'eSIM' ? Icons.memory_rounded : Icons.sim_card_outlined, color: _blue, size: 17),
              const SizedBox(width: 5),
              Text(typeLabel, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ]),
          ),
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
    final excluded = const {'not included', 'data only', 'data-only', 'no'}
        .contains(package.voiceSmsLabel.trim().toLowerCase());
    final rows = <(IconData, String, String)>[
      (Icons.storage_rounded, 'Plan', _dataDisplay(package)),
      (Icons.calendar_month_outlined, 'Validity', package.validityLabel),
      (Icons.sim_card_outlined, 'SIM type', typeLabel),
      if (package.voiceSmsLabel.trim().isNotEmpty && package.voiceSmsLabel.toLowerCase() != 'not specified')
        (Icons.phone_in_talk_outlined, 'Service', excluded ? 'Data only' : package.voiceSmsLabel),
      if (package.renewalLabel.trim().isNotEmpty && package.renewalLabel.toLowerCase() != 'not specified')
        (Icons.autorenew_rounded, 'Renewal', package.renewalLabel),
    ];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: _surface(context), borderRadius: BorderRadius.circular(23),
        border: Border.all(color: _border(context))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: Color.alphaBlend(_blue.withValues(alpha: .06), _surface(context)),
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
          child: Row(children: [
            const Icon(Icons.layers_outlined, color: _blue, size: 23),
            const SizedBox(width: 9),
            Expanded(child: Text('Plan Summary', style: TextStyle(color: _ink(context), fontSize: 18, fontWeight: FontWeight.w900))),

          ]),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: _border(context).withValues(alpha: .5)),
              _IconDataRow(icon: rows[i].$1, label: rows[i].$2, value: rows[i].$3),
            ],
          ])),
      ]),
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
    // Same storefront reference as web's llamayaPackages.js; not verified network entitlement.
    final reference = countries.isEmpty && package.provider.toLowerCase() == 'activationsim' &&
        package.id.toUpperCase().startsWith('LYCA-');
    if (reference) {
      const retail = <String, String>{'AT': 'Austria', 'BE': 'Belgium', 'BG': 'Bulgaria', 'HR': 'Croatia', 'CY': 'Cyprus', 'CZ': 'Czechia', 'DK': 'Denmark', 'EE': 'Estonia', 'FI': 'Finland', 'FR': 'France', 'DE': 'Germany', 'GI': 'Gibraltar', 'GR': 'Greece', 'HU': 'Hungary', 'IS': 'Iceland', 'IE': 'Ireland', 'IT': 'Italy', 'LV': 'Latvia', 'LI': 'Liechtenstein', 'LT': 'Lithuania', 'LU': 'Luxembourg', 'MT': 'Malta', 'MD': 'Moldova', 'NL': 'Netherlands', 'NO': 'Norway', 'PL': 'Poland', 'PT': 'Portugal', 'RO': 'Romania', 'SK': 'Slovakia', 'SI': 'Slovenia', 'ES': 'Spain', 'SE': 'Sweden', 'CH': 'Switzerland', 'TR': 'Türkiye', 'UA': 'Ukraine', 'GB': 'United Kingdom', 'VA': 'Vatican City'};
      for (final entry in retail.entries) {
        countries[entry.key] = PackageCountry(code: entry.key, name: entry.value);
      }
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
      if (reference) ...[
        Text('37 countries · Coverage reference (not verified)', style: TextStyle(color: _muted(context), fontSize: 12)),
        const SizedBox(height: 8),
      ],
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
              Padding(padding: const EdgeInsets.all(12), child: Text('${reference ? 'Coverage reference' : 'Coverage'} · ${codes.length}',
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
      padding: const EdgeInsets.symmetric(vertical: 7),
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
