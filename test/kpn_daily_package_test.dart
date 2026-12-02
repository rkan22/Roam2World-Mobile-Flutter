import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/kpn/kpn_daily_package.dart';

void main() {
  test('exactly five supported daily packages', () {
    expect(KpnDailyPackage.supported.length, 5);
  });

  for (final days in [7, 10, 15, 20, 30]) {
    test('$days day SKU resolves correctly', () {
      final package = KpnDailyPackage.fromId('WM-EU-B-10GB-${days}D');

      expect(package, isNotNull);
      expect(package!.days, days);
      expect(package.requiresPhysicalSim, isTrue);
      expect(package.dataLabel, '10 GB/day');
    });
  }

  test('raw supplier SKU cannot be purchased directly', () {
    expect(KpnDailyPackage.fromId('WM-EU-B-10GB'), isNull);
  });

  test('unsupported durations rejected', () {
    for (final days in [0, 1, 5, 14, 60]) {
      expect(KpnDailyPackage.fromId('WM-EU-B-10GB-${days}D'), isNull);
    }
  });

  test('fixed quota packages are not daily packages', () {
    for (final gb in [20, 30, 50]) {
      expect(KpnDailyPackage.isDailySku('WM-EU-B-${gb}GB'), isFalse);
    }
  });

  test('valid ICCID accepted', () {
    expect(KpnDailyPackage.validIccid('89340481234567890123'), isTrue);
  });

  test('invalid ICCID rejected', () {
    for (final value in [
      '',
      '1234',
      '8934048123456789012',
      '893404812345678901234',
      '8934048123456789012X',
      '8934048123456789012 ',
    ]) {
      expect(KpnDailyPackage.validIccid(value), isFalse);
    }
  });

  test('daily quota and throttle are preserved', () {
    expect(KpnDailyPackage.dailyHighSpeedGb, 10);
    expect(KpnDailyPackage.throttleSpeed, '128Kbps');
  });
}
