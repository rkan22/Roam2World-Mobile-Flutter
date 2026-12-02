class LlamayaUsage {
  const LlamayaUsage({
    required this.totalBytes,
    required this.usedBytes,
    required this.remainingBytes,
    required this.packageCount,
    required this.firstExpiry,
    required this.latestExpiry,
  });

  final int totalBytes;
  final int usedBytes;
  final int remainingBytes;
  final int packageCount;

  final DateTime firstExpiry;
  final DateTime latestExpiry;

  static const _bytesPerGb = 1024 * 1024 * 1024;

  double get totalGb => totalBytes / _bytesPerGb;

  double get usedGb => usedBytes / _bytesPerGb;

  double get remainingGb => remainingBytes / _bytesPerGb;

  double get remainingRatio =>
      (remainingBytes / totalBytes).clamp(0.0, 1.0).toDouble();

  int get daysRemaining {
    final hours = latestExpiry.difference(DateTime.now()).inHours;

    return hours <= 0 ? 0 : (hours / 24).ceil();
  }

  static String? _phone(dynamic value) {
    final phone = value?.toString() ?? '';

    if (!RegExp(r'^(?:\+34)?[0-9]{9}$').hasMatch(phone)) {
      return null;
    }

    return phone.substring(phone.length - 9);
  }

  static DateTime? _date(dynamic value) {
    if (value is! String || !RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(value)) {
      return null;
    }

    return DateTime.tryParse(value);
  }

  factory LlamayaUsage.fromResponse(
    dynamic response, {
    required String mobileNumber,
    DateTime? now,
  }) {
    if (response is! Map || response['data'] is! Map) {
      throw StateError('Usage unavailable.');
    }

    final data = response['data'] as Map;

    if (data['simulated'] != false ||
        data['dataSource'] != 'masorange_readonly' ||
        !const {'active', 'in-use'}.contains(data['lineStatus'])) {
      throw StateError('Usage is not verified.');
    }

    final expectedPhone = _phone(mobileNumber);

    if (expectedPhone == null || _phone(data['msisdn']) != expectedPhone) {
      throw StateError('Usage line mismatch.');
    }

    final rawBonuses = data['bonuses'];

    if (rawBonuses is! List) {
      throw StateError('Usage measurements unavailable.');
    }

    final bonuses = rawBonuses
        .whereType<Map>()
        .where(
          (bonus) =>
              (bonus['catalogueId'] ?? '').toString().startsWith('PO_Travel_'),
        )
        .toList();

    final reference = now ?? DateTime.now();

    int total = 0;
    int used = 0;
    int remaining = 0;
    int count = 0;

    DateTime? firstExpiry;
    DateTime? latestExpiry;

    final seen = <String>{};

    for (final bonus in bonuses) {
      final id = bonus['id'];

      if (bonuses.length > 1 &&
          (id is! String || id.trim().isEmpty || !seen.add(id.trim()))) {
        throw StateError('Duplicate or missing package ID.');
      }

      final expiry = _date(bonus['expirationDate']);
      final activated = _date(bonus['activationDate']);

      if (expiry == null ||
          expiry.year < 2020 ||
          expiry.year >= 2090 ||
          (bonus['activationDate'] != null && activated == null) ||
          (bonuses.length > 1 && activated == null) ||
          (activated != null && activated.isAfter(expiry))) {
        throw StateError('Invalid package validity.');
      }

      if (!expiry.isAfter(reference) ||
          (activated != null && activated.isAfter(reference))) {
        continue;
      }

      final measurements = bonus['consumptionSummary'];

      if (measurements is! List) {
        throw StateError('Usage measurement missing.');
      }

      final rows = measurements
          .whereType<Map>()
          .where(
            (row) => row['consumptionType'] == 'DATA' && row['unit'] == 'BYTE',
          )
          .toList();

      if (rows.length != 1) {
        throw StateError('Invalid usage measurement.');
      }

      final row = rows.single;

      final t = row['totalAmount'];
      final u = row['consumedAmount'];
      final r = row['remainingAmount'];

      if (t is! int ||
          u is! int ||
          r is! int ||
          t <= 0 ||
          u < 0 ||
          r < 0 ||
          u > t ||
          r > t ||
          (t - u - r).abs() > 1048576) {
        throw StateError('Inconsistent usage amounts.');
      }

      total += t;
      used += u;
      remaining += r;
      count++;

      if (firstExpiry == null || expiry.isBefore(firstExpiry)) {
        firstExpiry = expiry;
      }

      if (latestExpiry == null || expiry.isAfter(latestExpiry)) {
        latestExpiry = expiry;
      }
    }

    if (count == 0 || firstExpiry == null || latestExpiry == null) {
      throw StateError('No verified active data package.');
    }

    return LlamayaUsage(
      totalBytes: total,
      usedBytes: used,
      remainingBytes: remaining,
      packageCount: count,
      firstExpiry: firstExpiry,
      latestExpiry: latestExpiry,
    );
  }
}
