class DailyBulkQuote {
  const DailyBulkQuote._(this.batchId, this.token, this.totalCents, this.requestedAt);

  final String batchId;
  final String token;
  final int totalCents;
  final DateTime requestedAt;

  static int _cents(Object? amount) {
    final match = RegExp(r'^([0-9]{1,9})(?:\.([0-9]{1,2}))?$')
        .firstMatch(amount?.toString() ?? '');
    if (match == null) throw const FormatException('Invalid USD quote.');
    final cents = int.parse(match.group(1)!) * 100 +
        int.parse((match.group(2) ?? '').padRight(2, '0'));
    if (cents <= 0) throw const FormatException('Invalid USD quote.');
    return cents;
  }

  factory DailyBulkQuote.fromResponse(
    Map<String, dynamic> body, {
    required List<String> cards,
    required String sku,
    required DateTime requestedAt,
  }) {
    final batch = body['batch_id'];
    final token = body['daily_quote_token'];
    final rows = body['results'];
    if (cards.isEmpty || cards.length > 100 ||
        cards.toSet().length != cards.length ||
        body['success'] != true ||
        batch is! String || batch.trim().isEmpty ||
        token is! String || token.trim().isEmpty ||
        rows is! List || rows.length != cards.length) {
      throw const FormatException('Missing verified daily quote.');
    }
    var sum = 0;
    for (var i = 0; i < cards.length; i++) {
      final row = rows[i];
      if (row is! Map || row['status'] != 'valid' ||
          row['simNum'] != cards[i] || row['wmproductId'] != sku.toUpperCase()) {
        throw const FormatException('Daily quote rows do not match the request.');
      }
      sum += _cents(row['quoted_charge_usd']);
    }
    if (sum != _cents(body['quoted_total_usd'])) {
      throw const FormatException('Daily quote total does not match individual charges.');
    }
    return DailyBulkQuote._(batch, token, sum, requestedAt);
  }

  bool isFresh(DateTime now) {
    final age = now.difference(requestedAt);
    return !age.isNegative && age < const Duration(minutes: 9, seconds: 30);
  }

  String get totalUsd => (totalCents / 100).toStringAsFixed(2);
}
