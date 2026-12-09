import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/package_catalog.dart';

void main() {
  test('exact web verified TSIM eSIM identities only', () {
    expect(isMobileVerifiedTsimEsimSku('388fa094057f45d78d938e4a3fa4675c'), isTrue);
    expect(isMobileVerifiedTsimEsimSku('675fd0a921034d19b3b9110ac97f77e1'), isTrue);
    expect(isMobileVerifiedTsimEsimSku('00000000000000000000000000000000'), isFalse);
  });
}
