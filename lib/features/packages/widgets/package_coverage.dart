import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../package_catalog.dart';

Map<String, String> packageCoverageCountries(MobilePackage package) {
  final countries = <String, String>{};
  for (final country in package.supportedCountries) {
    final code = country.code.trim().toUpperCase();
    if ((RegExp(r'^[A-Z]{2}$').hasMatch(code) || const {'CHANNEL-ISLANDS', 'AZORES', 'MADEIRA', 'FRENCH-CARIBBEAN'}.contains(code)) && code != 'EU' && code != 'WW') {
      countries[code == 'UK' ? 'GB' : code] = country.name;
    }
  }
  if (countries.isEmpty) {
    final destination = package.destinationKey.trim().toLowerCase();
    final code = package.countryCode.trim().toUpperCase();
    // Never infer regional coverage from the first country in an API response.
    if (destination == 'turkey' || destination == 'turkiye') {
      if (code == 'TR') countries['TR'] = 'Türkiye';
    } else if (const ['usa', 'united states', 'us'].contains(destination)) {
      if (code == 'US') countries['US'] = 'United States';
    } else if (destination == code.toLowerCase() && RegExp(r'^[A-Z]{2}$').hasMatch(code) && code != 'EU' && code != 'WW') {
      countries[code == 'UK' ? 'GB' : code] = package.destination;
    }
  }
  return countries;
}

// Coordinates use the bundled map's equirectangular projection.
const _territoryLocations = <String, Offset>{
  'MT': Offset(14.4, 35.9), 'MC': Offset(7.4, 43.7),
  'VA': Offset(12.45, 41.9), 'SM': Offset(12.45, 43.94),
  'LI': Offset(9.55, 47.16), 'AD': Offset(1.6, 42.5),
  'GI': Offset(-5.35, 36.14), 'JE': Offset(-2.13, 49.21),
  'GG': Offset(-2.58, 49.46), 'IM': Offset(-4.54, 54.23),
  'CHANNEL-ISLANDS': Offset(-2.5, 49.3),
  'FO': Offset(-6.8, 62), 'AX': Offset(20, 60.2),
  'AZORES': Offset(-28, 38.5), 'MADEIRA': Offset(-16.9, 32.7),
  'IC': Offset(-15.5, 28.3), 'GP': Offset(-61.55, 16.25),
  'MQ': Offset(-61, 14.65), 'MF': Offset(-63.05, 18.08),
  'GF': Offset(-53.1, 4), 'RE': Offset(55.5, -21.1),
  'YT': Offset(45.15, -12.8), 'LU': Offset(6.13, 49.61),
};

// A regional label is not an explicit list of islands: retain it in the
// country list, but do not invent a coordinate or expand its coverage.
Set<String> packageCoverageMarkerCodes(Set<String> codes) =>
    codes.intersection(_territoryLocations.keys.toSet());

bool packageCoverageStartsInEurope(MobilePackage package) =>
    const {'europe', 'eu', 'balkans'}.contains(package.destinationKey.trim().toLowerCase());

Future<void> showPackageCoverage(BuildContext context, MobilePackage package) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _CoverageSheet(package: package),
  );
}

class _CoverageSheet extends StatefulWidget {
  const _CoverageSheet({required this.package});
  final MobilePackage package;

  @override
  State<_CoverageSheet> createState() => _CoverageSheetState();
}

class _CoverageSheetState extends State<_CoverageSheet> {
  String _query = '';
  late bool _europe = packageCoverageStartsInEurope(widget.package);
  static const _blue = Color(0xFF03A9F4);

  @override
  Widget build(BuildContext context) {
    final countries = packageCoverageCountries(widget.package);
    final query = _query.trim().toLowerCase();
    final entries = countries.entries.where((e) =>
        e.key.toLowerCase().contains(query) || e.value.toLowerCase().contains(query)).toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, keyboard + 12),
        child: SizedBox(
          height: (media.size.height * .82 - keyboard).clamp(180.0, media.size.height * .82).toDouble(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(child: Text('Coverage', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
                if (countries.isNotEmpty)
                  DecoratedBox(
                    decoration: BoxDecoration(color: _blue.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Text('${countries.length} destinations', style: const TextStyle(color: _blue, fontWeight: FontWeight.w700))),
                  ),
              ]),
              const SizedBox(height: 4),
              Text(widget.package.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 10),
              if (countries.isEmpty)
                Text('Region: ${widget.package.destination}. Country-level coverage is not specified for this plan. Contact Admin for confirmation.')
              else ...[
                if (keyboard == 0) ...[
                  SizedBox(height: 190, child: Stack(children: [
                    Positioned.fill(child: _CoverageMap(key: ValueKey(_europe), codes: countries.keys.toSet(), europe: _europe)),
                    Positioned(right: 8, top: 8, child: Material(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _europe = !_europe),
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.public, size: 16), const SizedBox(width: 5),
                            Text(_europe ? 'World' : 'Europe', style: theme.textTheme.labelMedium),
                          ])),
                      ),
                    )),
                  ])),
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.circle, size: 9, color: _blue),
                    const SizedBox(width: 6),
                    Expanded(child: Text(_europe ? 'Listed coverage · World view for overseas regions' : 'Listed coverage · Zoom to explore', style: theme.textTheme.bodySmall)),
                  ]),
                  const SizedBox(height: 10),
                ],
                TextField(
                  key: const ValueKey('coverage-search'),
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: 'Search countries',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(child: entries.isEmpty
                  ? const Center(child: Text('No matching destinations'))
                  : LayoutBuilder(builder: (context, constraints) => GridView.builder(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: constraints.maxWidth >= 650 ? 3 : constraints.maxWidth >= 320 ? 2 : 1,
                      mainAxisExtent: 42, crossAxisSpacing: 8, mainAxisSpacing: 2,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final e = entries[index];
                      return Row(children: [
                        _CoverageFlag(code: e.key),
                        const SizedBox(width: 7),
                        Expanded(child: Text(e.value.isEmpty ? e.key : e.value, maxLines: 2,
                          overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurface, fontWeight: FontWeight.w600))),
                      ]);
                    },
                  )),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverageFlag extends StatelessWidget {
  const _CoverageFlag({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    Widget fallback() => const Icon(Icons.public, size: 24, color: Color(0xFF03A9F4));
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(code) || code == 'IC' || code == 'XK') return fallback();
    return ClipOval(child: SizedBox(width: 26, height: 26, child: Image.asset(
      'icons/flags/png100px/${code.toLowerCase()}.png',
      package: 'country_icons', fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback(),
    )));
  }
}

class _CoverageMap extends StatelessWidget {
  const _CoverageMap({super.key, required this.codes, required this.europe});
  final Set<String> codes;
  final bool europe;
  static final _map = rootBundle.loadString('assets/images/products/coverage_world_paths.json');

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _map,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Text('Map unavailable; see country list.'));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final paths = Map<String, dynamic>.from(jsonDecode(snapshot.data!) as Map);
      final dark = Theme.of(context).brightness == Brightness.dark;
      final viewBox = europe ? '285 15 195 112' : '0 0 720 290';
      final svg = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="$viewBox">');
      final stroke = dark ? '#18283D' : '#FFFFFF';
      for (final e in paths.entries) {
        // The bundled France path includes a separate French Guiana polygon.
        // Color that polygon independently, rather than infer overseas coverage.
        final parts = e.key == 'FR' ? (e.value as String).split(RegExp(r'(?=M)')).where((p) => p.trim().isNotEmpty) : [e.value as String];
        for (final part in parts) {
          final firstX = double.tryParse(RegExp(r'^M\s*(-?[\d.]+)').firstMatch(part.trim())?.group(1) ?? '');
          final code = e.key == 'FR' && firstX != null && firstX < 300 ? 'GF' : e.key;
          final fill = codes.contains(code) ? '#03A9F4' : (dark ? '#45566B' : '#CBD5E1');
          svg.write('<path d="$part" fill="$fill" stroke="$stroke" stroke-width="0.45" fill-rule="evenodd"/>');
        }
      }
      for (final code in packageCoverageMarkerCodes(codes)) {
        final point = _territoryLocations[code]!;
        final x = 360 + 2 * point.dx;
        final y = 170 - 2 * point.dy;
        final r = europe ? 1.05 : 2.0;
        svg.write('<circle cx="$x" cy="$y" r="$r" fill="#03A9F4" stroke="$stroke" stroke-width="0.5"/>');
      }
      svg.write('</svg>');
      return ClipRRect(borderRadius: BorderRadius.circular(12), child: ColoredBox(
        color: dark ? const Color(0xFF172438) : const Color(0xFFEFF6FC),
        child: InteractiveViewer(minScale: 1, maxScale: 8, child: SvgPicture.string(svg.toString(), fit: BoxFit.contain)),
      ));
    },
  );
}
