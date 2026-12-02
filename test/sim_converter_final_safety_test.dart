import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/sim_converter/sim_converter_data.dart';
import 'package:roam2world_mobile_flutter/features/sim_converter/sim_converter_repository.dart';

void main() {
  test('valid LPA activation code', () {
    const code = r'LPA:1$example.com$ABC123';

    expect(SimConverterRepository.validateActivationCode(code), code);
  });

  test('valid activation code without LPA prefix', () {
    const code = r'1$example.com$ABC123';

    expect(SimConverterRepository.validateActivationCode(code), code);
  });

  for (final value in [
    '',
    'invalid',
    r'LPA:1$$ABC',
    r'LPA:1$example.com$',
    r'LPA:1$https://example.com$ABC',
  ]) {
    test('invalid activation code rejected: $value', () {
      expect(
        () => SimConverterRepository.validateActivationCode(value),
        throwsStateError,
      );
    });
  }

  test('explicit invalid cannot be overridden by success', () {
    final result = ActivationParseResult.fromResponse({
      'success': true,
      'data': {
        'valid': false,
        'smdp_address': 'example.com',
        'matching_id': 'ABC',
      },
    });

    expect(result.valid, isFalse);
  });

  test('missing matching ID rejected', () {
    final result = ActivationParseResult.fromResponse({
      'success': true,
      'valid': true,
      'smdp_address': 'example.com',
    });

    expect(result.valid, isFalse);
  });

  test('complete valid parsed response', () {
    final result = ActivationParseResult.fromResponse({
      'success': true,
      'data': {
        'valid': true,
        'smdp_address': 'example.com',
        'matching_id': 'ABC',
      },
    });

    expect(result.valid, isTrue);
  });
}
