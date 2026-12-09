import 'package_catalog.dart';

String catalogPhotoOperatorKey(MobilePackage p) {
    final provider = p.provider.toLowerCase();
    final sku = p.id.toUpperCase();
    final key = p.operatorKey.toLowerCase().replaceAll('_', '-');
    final text = '${p.displayProvider} ${p.name}'.toLowerCase();
    if (provider == 'cxtravel' && (const {'PE_693930774D206', 'PE_693930774C083', 'PE_6939307749127'}.contains(sku) ||
        key == 'orange-es' || text.contains('orange-es') || text.contains('orange spain'))) return 'orange-spain';
    if (provider == 'tiekom' || provider == 'masorange') return 'masorange';
    if (provider == 'activationsim' && sku.startsWith('LYCA-')) return 'llamaya';
    if (provider == 'cxtravel' && const {
      'PE_6B0E435946DE6', 'PE_6B0E43594BC7C', 'PE_6B0E43594DCA2',
      'PE_6B0E43594FE46', 'PE_6B0E435951E3C',
    }.contains(sku)) return 'ctexcel';
    if (provider == 'worldmove') {
      if (isMobileKpnSku(sku)) return 'kpn';
      if (isMobilePluscellLiteSku(sku)) return 'pluscell-lite';
      if (sku.startsWith('WM-E-J1-WLD-O-')) return 'orange-world';
      if (sku.startsWith('WM-E-J1-O-')) return 'worldmove';
      if (sku.startsWith('WM-E-J1-O2EU-')) return 'o2';
      if (sku.startsWith('WM-E-J1-LBES-')) return 'lebara';
      if (sku.startsWith('WM-TR-') || sku.startsWith('WM-E-TR-')) return 'catalog-turkcell';
    }
    if (provider == 'tsim' && (key == 'tsim-turkiye' || key == 'turkey' ||
        key == 'turktelekom' || p.destinationKey == 'turkey' || p.destinationKey == 'turkiye')) return 'tsim-turkiye';
    if (const {'balcell-lite', 'pluscell-lite'}.contains(key) || text.contains('pluscell lite')) return 'pluscell-lite';
    if (provider == 'tsim' && isMobileCaucasusSku(sku)) return 'caucasus';
    if (const {'balcell', 'pluscell', 'tsim'}.contains(key)) return 'pluscell';
    if (key == 'llamaya' || text.contains('llamaya') || text.contains('llamya')) return 'llamaya';
    if (const {'masorange', 'tiekom', 'mas-orange'}.contains(key) || text.contains('masorange')) return 'masorange';
    if (key == 'ctexcel' || text.contains('ctexcel')) return 'ctexcel';
    if (key == 'o2' || key.startsWith('o2-') || RegExp(r'\bo2\b').hasMatch(text)) return 'o2';
    if (key.startsWith('lebara') || text.contains('lebara')) return 'lebara';
    if (key == 'vodafone' || key.startsWith('vodafone-') || text.contains('vodafone')) return 'vodafone';
    return key.isEmpty ? 'catalog-other' : key;
  }

const _folder = 'assets/images/products/';
const _europe = <String, String>{
  'masorange': 'operator_france.jpg',
  'worldmove': 'operator_italy.jpg',
  'llamaya': 'operator_spain_coast.jpg',
  'orange-spain': 'operator_spain_city.jpg',
  'vodafone': 'operator_germany.jpg',
  'ctexcel': 'operator_uk.jpg',
  'o2': 'operator_poland.jpg',
  'lebara': 'operator_rome.jpg',
};

String operatorCoverAsset(MobilePackage p, String region) {
  final key = catalogPhotoOperatorKey(p);
  final file = switch (region) {
    'europe' => _europe[key],
    'turkey' => 'operator_istanbul.jpg',
    'usa' => 'operator_usa.jpg',
    'asia' => 'operator_asia.jpg',
    _ => null,
  };
  return file == null ? destinationCoverAsset(region) : '$_folder$file';
}

bool hasBundledOperatorPhoto(MobilePackage p, String region) =>
    operatorCoverAsset(p, region).endsWith('.jpg');

// Use original high-resolution bundled photographs, not enlarged thumbnails.
String destinationCoverAsset(String region) => '$_folder${switch (region) {
  'turkey' => 'operator_istanbul.jpg',
  'europe' => 'operator_france.jpg',
  'usa' => 'operator_usa.jpg',
  'asia' => 'operator_asia.jpg',
  _ => 'destination_$region.png',
}}';
