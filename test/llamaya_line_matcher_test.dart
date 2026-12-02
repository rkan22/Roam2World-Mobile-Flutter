import 'package:flutter_test/flutter_test.dart';

import 'package:roam2world_mobile_flutter/features/llamaya/llamaya_line.dart';
import 'package:roam2world_mobile_flutter/features/llamaya/llamaya_line_matcher.dart';

LlamayaLine line({
  String id = '888',
  String iccid = '8934048123456789012',
  bool pending = false,
}) => LlamayaLine(
  reference: 'TEST-001',
  orderId: '992',
  packageName: 'Llamaya 25GB',
  simType: 'esim',
  bundlePending: pending,
  esimId: id,
  iccid: iccid,
);

LlamayaLine? match(List<LlamayaLine> lines) => LlamayaLineMatcher.find(
  lines: lines,
  esimId: '888',
  iccid: '8934048123456789012',
);

void main() {
  test('exact ID and ICCID match', () {
    expect(match([line()]), isNotNull);
  });

  test('wrong eSIM ID is rejected', () {
    expect(match([line(id: '999')]), isNull);
  });

  test('wrong ICCID is rejected', () {
    expect(match([line(iccid: '123')]), isNull);
  });

  test('pending bundle is excluded', () {
    expect(match([line(pending: true)]), isNull);
  });

  test('ambiguous matches are rejected', () {
    expect(match([line(), line()]), isNull);
  });

  test('empty inventory returns no match', () {
    expect(match([]), isNull);
  });
}
