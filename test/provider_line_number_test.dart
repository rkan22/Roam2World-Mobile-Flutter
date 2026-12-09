import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/core/models/provider_line_number.dart';
import 'package:roam2world_mobile_flutter/features/esims/esim_catalog.dart';
import 'package:roam2world_mobile_flutter/features/orders/order_result.dart';

void main() {
  test('explicit provider number accepted, missing or malformed ignored', () {
    expect(providerLineNumber(['', null, '+33600000001']), '+33600000001');
    expect(providerLineNumber([123456789, '000000000', '89000000000000000001']), isNull);
    expect(MobileEsim.fromJson({'phone_number': '+33600000001'}).mobileNumber, '+33600000001');
    expect(MobileEsim.fromJson({'customer_phone': '+33600000001'}).mobileNumber, isEmpty);
    expect(MobileOrderResult.fromResponse({'data': {'activation': {'phone_number': '+33600000001'}}}).mobileNumber, '+33600000001');
    expect(MobileOrderResult.fromResponse({'customer_phone': '+33600000001'}).mobileNumber, isNull);
  });
}
