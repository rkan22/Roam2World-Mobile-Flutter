import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/esims/esim_catalog.dart';
import 'package:roam2world_mobile_flutter/features/llamaya/llamaya_provider.dart';

MobileEsim line({
  String provider = 'Llamaya',
  String actual = 'activationsim',
  String name = 'Llamaya 25GB',
}) => MobileEsim.fromJson({
  'id': 888,
  'display_provider': provider,
  'actual_provider': actual,
  'package_name': name,
});

void main() {
  test('Llamaya display brand is supported', () {
    expect(LlamayaProvider.matches(line()), isTrue);
  });

  test('legacy Lyca Spain brand is supported', () {
    expect(LlamayaProvider.matches(line(provider: 'Lyca Spain')), isTrue);
  });

  test('ActivationSIM Llamaya package is supported', () {
    expect(LlamayaProvider.matches(line(provider: 'activationsim')), isTrue);
  });

  test('Movistar is excluded', () {
    expect(
      LlamayaProvider.matches(
        line(provider: 'Movistar', name: 'Movistar Europe Plus'),
      ),
      isFalse,
    );
  });

  test('Movistar package overrides ambiguous brand', () {
    expect(
      LlamayaProvider.matches(line(name: 'Movistar Europe Plus')),
      isFalse,
    );
  });

  test('unknown ActivationSIM line is excluded', () {
    expect(
      LlamayaProvider.matches(
        line(provider: 'activationsim', name: 'Europe 25GB'),
      ),
      isFalse,
    );
  });

  test('Worldmove remains unaffected', () {
    expect(
      LlamayaProvider.matches(
        line(provider: 'KPN', actual: 'worldmove', name: 'Europe 50GB'),
      ),
      isFalse,
    );
  });

  test('CXTravel Llamaya offer remains separate', () {
    expect(
      LlamayaProvider.matches(
        line(provider: 'CXTravel', actual: 'cxtravel', name: 'Llamaya 25GB'),
      ),
      isFalse,
    );
  });
}
