import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/checkout/tsim_ota_repository.dart';

void main() {
  TsimOtaQuote quote(double amount) => TsimOtaQuote(
    inventoryId: 1, clientId: 2, iccid: '89860220190715179554',
    sku: 'verified-sku', amount: amount,
  );

  test('OTA payment binds confirmed amount and exact card and customer', () {
    final payload = TsimOtaRepository.paymentPayload(
      quote(5.23), 'R2W-TEST-123', 'cash',
    );
    expect(payload['expected_amount_usd'], '5.23');
    expect(payload['inventory_id'], 1);
    expect(payload['client_id'], 2);
    expect(payload['channel_dataplan_id'], 'verified-sku');
    expect(payload['client_order_id'], 'R2W-TEST-123');
    expect(payload['customer_payment_method'], 'cash');
  });

  test('invalid amounts and payment methods fail closed', () {
    for (final amount in [0.0, -1.0, 1.234, double.nan, double.infinity]) {
      expect(() => TsimOtaRepository.cents(quote(amount)), throwsFormatException);
    }
    expect(() => TsimOtaRepository.paymentPayload(quote(5), 'R2W-TEST-123', 'unknown'), throwsFormatException);
  });

  test('independent payment references are unique', () {
    final references = List.generate(20, (_) => TsimOtaRepository.newReference());
    expect(references.toSet().length, 20);
    expect(references.every((r) => r.length == 47), isTrue);
  });
}
