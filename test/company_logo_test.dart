import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/profile/profile_repository.dart';

void main() {
  test('reads persisted company logo from profile preferences', () {
    final profile = MobileUserProfile.fromResponse({
      'success': true,
      'data': {
        'user': {
          'id': 300,
          'role': 'dealer',
          'profile': {
            'preferences': {
              'company_logo_url': 'https://storage.googleapis.com/roam2world-b2b-storage/logo.png',
            },
          },
        },
      },
    });
    expect(profile.companyLogoUrl,
        'https://storage.googleapis.com/roam2world-b2b-storage/logo.png');
  });

  test('missing or unsafe logo falls back to default branding', () {
    expect(MobileUserProfile.fromResponse({}).companyLogoUrl, isEmpty);
    expect(MobileUserProfile.safeCompanyLogoUrl('http://example.com/logo.png'), isEmpty);
    expect(MobileUserProfile.safeCompanyLogoUrl('javascript:alert(1)'), isEmpty);
  });

  test('rejects unsupported file and oversized uploads before network', () async {
    final repository = ProfileRepository();
    await expectLater(repository.uploadCompanyLogo(Uint8List(1), 'logo.svg'),
        throwsFormatException);
    await expectLater(repository.uploadCompanyLogo(Uint8List(3 * 1024 * 1024 + 1), 'logo.png'),
        throwsFormatException);
    await expectLater(repository.uploadCompanyLogo(Uint8List(0), 'logo.webp'),
        throwsFormatException);
  });
}
