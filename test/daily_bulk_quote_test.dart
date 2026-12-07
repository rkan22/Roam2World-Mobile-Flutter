import 'package:flutter_test/flutter_test.dart';
import 'package:roam2world_mobile_flutter/features/esims/daily_bulk_quote.dart';

void main() {
  const cards = ['89882110000000000001', '89882110000000000002'];
  const sku = 'WM-EU-B-10GB-7D';
  final now = DateTime.utc(2026, 12, 7);
  Map<String, dynamic> payload() => {
    'success': true, 'batch_id': 'batch-1', 'daily_quote_token': 'signed-token',
    'quoted_total_usd': '20.30',
    'results': [
      for (final card in cards)
        {'status': 'valid', 'simNum': card, 'wmproductId': sku, 'quoted_charge_usd': '10.15'},
    ],
  };
  DailyBulkQuote parse(Map<String, dynamic> body) => DailyBulkQuote.fromResponse(
    body, cards: cards, sku: sku, requestedAt: now,
  );

  test('exact decimal totals and signed quote are preserved', () {
    final quote = parse(payload());
    expect(quote.totalCents, 2030);
    expect(quote.totalUsd, '20.30');
    expect(quote.token, 'signed-token');
    expect(quote.batchId, 'batch-1');
  });
  test('missing token or mismatched total blocks payment', () {
    expect(() => parse(payload()..remove('daily_quote_token')), throwsFormatException);
    expect(() => parse(payload()..['quoted_total_usd'] = '20.31'), throwsFormatException);
    expect(() => parse(payload()..['quoted_total_usd'] = 'NaN'), throwsFormatException);
  });
  test('wrong SIM, SKU or failed row blocks payment', () {
    for (final field in ['simNum', 'wmproductId', 'status', 'quoted_charge_usd']) {
      final body = payload();
      (body['results'] as List).first[field] = 'invalid';
      expect(() => parse(body), throwsFormatException);
    }
  });
  test('expired and future-dated quotes are rejected', () {
    final quote = parse(payload());
    expect(quote.isFresh(now.add(const Duration(minutes: 9))), isTrue);
    expect(quote.isFresh(now.add(const Duration(minutes: 9, seconds: 30))), isFalse);
    expect(quote.isFresh(now.subtract(const Duration(seconds: 1))), isFalse);
  });
}
