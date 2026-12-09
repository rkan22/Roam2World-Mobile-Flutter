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

Future<void> showPackageCoverage(BuildContext context, MobilePackage package) async {
  final countries = packageCoverageCountries(package);
  await showModalBottomSheet<void>(context: context, isScrollControlled: true,
    showDragHandle: true, builder: (ctx) => SafeArea(child: SizedBox(
      height: MediaQuery.sizeOf(ctx).height * .75,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Coverage', style: Theme.of(ctx).textTheme.titleLarge),
          Text(package.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 12),
          if (countries.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('Region: ${package.destination}. Country-level coverage is not specified for this plan. Contact Admin for confirmation.'))
          else ...[
            SizedBox(height: 200, child: _CoverageMap(codes: countries.keys.toSet())),
            const SizedBox(height: 8),
            Text('${countries.length} countries and territories · Blue: listed coverage'),
            const Text('Small territories may not be visible on the map; see the full list below.', style: TextStyle(fontSize: 11)),
            Expanded(child: ListView(children: [for (final e in countries.entries) ListTile(dense: true, title: Text(e.value.isEmpty ? e.key : e.value), trailing: e.key.length == 2 ? Text(e.key) : null)])),
          ],
        ],
      )),
    )));
}

class _CoverageMap extends StatelessWidget {
  const _CoverageMap({required this.codes});
  final Set<String> codes;
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: rootBundle.loadString('assets/images/products/coverage_world_paths.json'),
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Text('Map unavailable; see country list.'));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final paths = Map<String, dynamic>.from(jsonDecode(snapshot.data!) as Map);
      final dark = Theme.of(context).brightness == Brightness.dark;
      final svg = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 720 290">');
      for (final e in paths.entries) {
        final fill = codes.contains(e.key) ? '#03A9F4' : (dark ? '#45566B' : '#CBD5E1');
        svg.write('<path d="${e.value}" fill="$fill" stroke="${dark ? '#18283D' : '#FFFFFF'}" stroke-width="0.45" fill-rule="evenodd"/>');
      }
      svg.write('</svg>');
      return ClipRRect(borderRadius: BorderRadius.circular(12), child: ColoredBox(
        color: dark ? const Color(0xFF172438) : const Color(0xFFEFF6FC),
        child: InteractiveViewer(minScale: 1, maxScale: 8, child: SvgPicture.string(svg.toString(), fit: BoxFit.contain)),
      ));
    },
  );
}
