import 'package_catalog.dart';

/// Mirrors web masorangeCatalogPreviews.js, verified supplier codes 2026-11-10.
/// Quote inputs only. Never expose supplier amount as a partner retail price.
class MasOrangeOffer {
  const MasOrangeOffer(this.gb, this.sku, this.type, this.quoteInputEur);
  final int gb;
  final String sku, type;
  final double quoteInputEur;

  static const offers = [
    MasOrangeOffer(50, 'Orange1eSIM', 'esim', 12.90),
    MasOrangeOffer(50, 'Orange1', 'simcard', 12.90),
    MasOrangeOffer(130, 'ALV1eSIM', 'esim', 23.90),
    MasOrangeOffer(130, 'ALV1', 'simcard', 23.90),
    MasOrangeOffer(200, 'ALV2eSIM', 'esim', 28.90),
    MasOrangeOffer(200, 'ALV2', 'simcard', 28.90),
    MasOrangeOffer(300, 'ALV3eSIM', 'esim', 31.90),
    MasOrangeOffer(300, 'ALV3', 'simcard', 31.90),
  ];

  static const euCountries = [
    'Germany',
    'Austria',
    'Belgium',
    'Bulgaria',
    'Vatican City',
    'Cyprus',
    'Croatia',
    'Denmark',
    'Slovakia',
    'Slovenia',
    'Estonia',
    'Finland',
    'France',
    'Gibraltar',
    'Greece',
    'Guadeloupe',
    'French Guiana',
    'Netherlands',
    'Hungary',
    'Ireland',
    'Martinique',
    'Iceland',
    'Italy',
    'Latvia',
    'Liechtenstein',
    'Lithuania',
    'Luxembourg',
    'Malta',
    'Norway',
    'Poland',
    'Portugal',
    'Czech Republic',
    'Romania',
    'Sweden',
    'Ukraine',
    'Moldova',
  ];
  static const ukCountries = [
    'Germany',
    'Austria',
    'Belgium',
    'Bulgaria',
    'Croatia',
    'Czech Republic',
    'Cyprus',
    'Denmark',
    'Slovakia',
    'Spain',
    'Estonia',
    'Finland',
    'France',
    'Gibraltar',
    'Greece',
    'Guadeloupe',
    'French Guiana',
    'Netherlands',
    'Hungary',
    'Ireland',
    'Martinique',
    'Réunion',
    'Iceland',
    'Italy',
    'Latvia',
    'Liechtenstein',
    'Lithuania',
    'Luxembourg',
    'Malta',
    'Norway',
    'Poland',
    'Portugal',
    'United Kingdom',
    'Romania',
    'Sweden',
    'San Marino',
    'Vatican City',
  ];

  Map<String, dynamic> get quoteItem => {
    'provider': 'tiekom',
    'package_id': sku,
    'provider_price': quoteInputEur,
    'country': 'Europe',
    'region': 'Europe',
    'currency': 'EUR',
    'sim_type': type,
  };

  MobilePackage? fromPricing(Map? pricing) {
    if (pricing?['is_hidden'] == true || pricing?['sales_status'] == 'hidden') {
      return null;
    }
    final raw = pricing?['charge_amount'];
    final amount = double.tryParse('$raw');
    final visible =
        pricing?['is_price_visible'] == true &&
        amount != null &&
        amount.isFinite &&
        amount > 0 &&
        pricing?['currency']?.toString().toUpperCase() == 'EUR';
    return MobilePackage.fromJson({
      'id': sku,
      'provider': 'tiekom',
      'display_brand': 'MasOrange',
      'operator_id': 'tiekom',
      'name': 'MasOrange $gb GB 30 Days',
      'destination_key': 'europe',
      'destination': 'Europe',
      'data_gb': gb,
      'validity_days': 30,
      'package_type': type,
      'currency': 'EUR',
      'supported_countries': gb == 50 ? ukCountries : euCountries,
      'price': visible ? amount : 0,
      'is_price_visible': visible,
      'purchase_enabled':
          visible && gb != 50 && pricing?['is_available'] == true,
      'is_available': visible && gb != 50 && pricing?['is_available'] == true,
    });
  }
}
