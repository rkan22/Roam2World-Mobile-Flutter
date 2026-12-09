import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';
import 'package:roam2world_mobile_flutter/features/packages/widgets/package_coverage.dart';

void main() {
  test('marks only explicitly listed small destinations', () {
    expect(packageCoverageMarkerCodes({'MT', 'GI', 'GF', 'FR', 'FRENCH-CARIBBEAN'}), {'MT', 'GI', 'GF'});
    expect(packageCoverageMarkerCodes({'FR', 'ES'}), isEmpty);
  });
  test('European plans start zoomed in, global plans do not', () {
    MobilePackage plan(String region) => MobilePackage.fromJson({'id': 'test', 'destination_key': region, 'name': 'Coverage test'});
    expect(packageCoverageStartsInEurope(plan('europe')), isTrue);
    expect(packageCoverageStartsInEurope(plan('global')), isFalse);
  });
}
