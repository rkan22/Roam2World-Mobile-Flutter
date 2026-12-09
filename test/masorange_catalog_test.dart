import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/packages/masorange_catalog.dart';

void main() {
  test(
    'web catalog identities remain distinct and honor verified availability',
    () {
      final offers = MasOrangeOffer.offers;
      expect(offers.length, 8);
      expect(offers.map((o) => o.sku).toSet().length, 8);
      expect(offers.map((o) => o.gb).toSet(), {50, 130, 200, 300});
      for (final offer in offers) {
        final package = offer.fromPricing({
          'is_price_visible': true,
          'charge_amount': '35',
          'currency': 'EUR',
          'is_available': true,
        })!;
        expect(package.price, 35);
        expect(package.packageType, offer.type);
        expect(package.canPurchase, offer.gb != 50);
        expect(package.withPrice(40).canPurchase, offer.gb != 50);
        final unavailable = offer.fromPricing({
          'is_price_visible': true,
          'charge_amount': '35',
          'currency': 'EUR',
          'is_available': false,
        })!;
        expect(unavailable.canPurchase, isFalse);
        expect(unavailable.withPrice(40).canPurchase, isFalse);
      }
    },
  );

  test('hidden and unverified price cannot become retail price', () {
    final offer = MasOrangeOffer.offers.first;
    expect(offer.fromPricing({'sales_status': 'hidden'}), isNull);
    expect(offer.fromPricing(null)!.price, 0);
    expect(
      offer.fromPricing({
        'is_price_visible': true,
        'charge_amount': '15',
        'currency': 'USD',
      })!.price,
      0,
    );
  });
}
