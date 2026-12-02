import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/checkout/llamaya_stock_repository.dart';

void main() {
  const iccid = '8934048123456789012';

  final parse = LlamayaStockRepository.parseAvailableStock;

  test('available stock is selectable', () {
    expect(
      parse({
        'data': [
          {'iccid': iccid, 'status': 'available'},
        ],
      }),
      [iccid],
    );
  });

  test('reserved and activated stock is excluded', () {
    expect(
      parse({
        'data': [
          for (final status in ['reserved', 'activated', 'sold', 'pending'])
            {'iccid': iccid, 'status': status},
        ],
      }),
      isEmpty,
    );
  });

  test('invalid ICCID is excluded', () {
    expect(
      parse({
        'data': [
          {'iccid': '123', 'status': 'available'},
          {'iccid': 'ABC', 'status': 'available'},
        ],
      }),
      isEmpty,
    );
  });

  test('duplicate stock is removed', () {
    expect(
      parse({
        'data': [
          {'iccid': iccid, 'status': 'available'},
          {'iccid': iccid, 'status': 'available'},
        ],
      }),
      [iccid],
    );
  });

  test('malformed response returns empty stock', () {
    expect(parse(null), isEmpty);
    expect(parse({'data': 'invalid'}), isEmpty);
  });

  test('20-digit ICCID is supported', () {
    expect(
      parse({
        'data': [
          {'iccid': '${iccid}0', 'status': 'available'},
        ],
      }),
      ['${iccid}0'],
    );
  });
}
