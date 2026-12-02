import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

MobilePackage makePackage(String provider, String id, String label) {
  return MobilePackage.fromJson({
    'id': id,
    'provider': provider,
    'display_provider': label,
    'name': 'Europe 25GB 30 Days',
    'data_gb': 25,
    'validity_days': 30,
    'price': 15,
    'currency': 'EUR',
    'package_type': 'esim',
  });
}

void main() {
  final cases = [
    ('tsim', 'TS-001', 'TSIM', 'Pluscell', 'pluscell'),
    (
      'worldmove',
      'WM-E-J1-O-25',
      'Orange Europe',
      'Pluscell Lite',
      'worldmove',
    ),
    ('worldmove', 'WM-EU-B-25', 'KPN Europe', 'KPN', 'kpn'),
    ('worldmove', 'WM-TR-25', 'T.T Turkey', 'Turkcell', 'turkey'),
    ('activationsim', 'LL-25', 'Lyca Spain', 'Llamaya', 'llamaya'),
    ('activationsim', 'LL-50', 'Llamaya', 'Llamaya', 'llamaya'),
    ('activationsim', 'MOV-001', 'Movistar', 'Movistar', 'movistar'),
    ('masorange', 'MO-001', 'MasOrange', 'MasOrange', 'masorange'),
    ('worldmove', 'WM-E-J1-VDFES-25', 'Vodafone', 'Vodafone', 'vodafone'),
    (
      'worldmove',
      'WM-E-J1-WLD-25',
      'Orange World',
      'Orange World',
      'orange-world',
    ),
  ];

  for (final (provider, id, label, brand, operator) in cases) {
    test('$label maps to $brand without changing identity', () {
      final package = makePackage(provider, id, label);

      expect(package.displayProvider, brand);
      expect(package.operatorKey, operator);
      expect(package.provider, provider);
      expect(package.id, id);
      expect(package.price, 15);
      expect(package.currency, 'EUR');
    });
  }
}
