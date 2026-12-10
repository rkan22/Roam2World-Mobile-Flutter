class VerifiedUsage {
  const VerifiedUsage({this.total, this.used, this.remaining, this.highSpeed,
    this.estimatedRemaining, this.stale = false, this.monthly = false,
    this.observedAt, this.expiresAt, this.activationDeadline, this.latestPackageExpiry, this.packageCount});
  final double? total, used, remaining, highSpeed, estimatedRemaining;
  final bool stale, monthly;
  final String? observedAt, expiresAt, activationDeadline, latestPackageExpiry;
  final int? packageCount;

  static double? number(dynamic value) {
    if (value == null || value is bool || value.toString().trim().isEmpty) return null;
    final n = double.tryParse(value.toString());
    return n != null && n.isFinite && n >= 0 ? n : null;
  }

  static VerifiedUsage? normalize(String provider, Map data) {
    if (provider == 'cxtravel') {
      if (data['read_only'] != true ||
          !const ['orange', 'llamaya', 'vodafone'].contains(data['operator'])) {
        return null;
      }
      final remaining = data['usage_verified'] == true &&
          data['operator'] != 'vodafone' && data['usage_error'] == null
          ? number(data['remaining_gb']) : null;
      final expiry = data['expiry_date'];
      return VerifiedUsage(remaining: remaining,
        expiresAt: expiry is String && DateTime.tryParse(expiry) != null ? expiry : null);
    }
    final nested = data['data'];
    final root = nested is Map && nested['verified_usage'] is Map ? nested : data;
    final v = root['verified_usage'] is Map ? root['verified_usage'] as Map : root;
    if (provider == 'tsim') {
      if (v['verified_supplier'] != 'tsim') return null;
      final total = number(v['total_gb']);
      final used = number(v['used_gb']);
      final remaining = number(v['remaining_gb']);
      final speed = number(v['high_speed_remaining_gb']);
      final complete = v['usage_measurements_available'] == true &&
        total != null && total > 0 && used != null && remaining != null &&
        (total - used - remaining).abs() <= .002;
      if (!complete && (v['partial_measurements_available'] != true ||
          (used == null && speed == null))) {
        return null;
      }
      return VerifiedUsage(total: complete ? total : null, used: used,
        remaining: complete ? remaining : null, highSpeed: speed,
        stale: v['usage_stale'] == true,
        observedAt: v['provider_usage_checked_at']?.toString(),
        expiresAt: v['provider_plan_expires_at']?.toString(),
        activationDeadline: v['provider_activation_deadline']?.toString());
    }
    if (provider == 'worldmove') {
      if (v['source'] != 'worldmove_query_usage' && v['verified_supplier'] != 'worldmove') return null;
      return VerifiedUsage(used: number(v['used_gb']),
        total: number(v['total_gb']),
        highSpeed: v['remaining_source'] == 'purchase_allowance_minus_supplier_usage'
          ? number(v['high_speed_remaining_gb']) : null,
        stale: v['usage_stale'] == true,
        observedAt: (v['checked_at'] ?? v['provider_usage_checked_at'])?.toString(),
        expiresAt: v['expires_at']?.toString());
    }
    if (provider == 'tiekom') {
      if (data['provider'] != 'tiekom' || data['usage_verified'] != true ||
          !const ['esim', 'physical'].contains(data['record_type']) ||
          data['used_unit'] != 'GB' || data['remaining_gb'] != null) {
        return null;
      }
      final used = number(data['used_gb']);
      if (used == null) return null;
      final stale = data['usage_stale'] == true;
      return VerifiedUsage(used: used, monthly: true, stale: stale,
        estimatedRemaining: !stale && data['estimate_is_supplier_verified'] == false &&
          data['estimate_source'] == 'local_sku_minus_month_to_date'
          ? number(data['estimated_remaining_gb']) : null,
        observedAt: data['observed_at']?.toString());
    }
    if (provider == 'activationsim') {
      if (v['verified_supplier'] == 'masorange_readonly' && v['usage_measurements_available'] == true) {
        final t = number(v['total_gb']), u = number(v['used_gb']), r = number(v['remaining_gb']);
        if (t != null && t > 0 && u != null && r != null && (t-u-r).abs() <= .002) {
          return VerifiedUsage(total: t, used: u, remaining: r, stale: v['usage_stale'] == true,
            observedAt: v['verified_at']?.toString(), expiresAt: (v['first_package_expiry'] ?? v['expires_at'])?.toString(),
            latestPackageExpiry: v['latest_package_expiry']?.toString(),
            packageCount: v['package_count'] is int ? v['package_count'] as int : null);
        }
        return null;
      }
      final source = nested is Map ? nested : data;
      if (source['simulated'] != false || source['dataSource'] != 'masorange_readonly') return null;
      final bonuses = source['bonuses'];
      if (bonuses is! List) return null;
      final plans = bonuses.whereType<Map>().where((p) =>
        (p['catalogueId'] ?? '').toString().toLowerCase().startsWith('po_travel_') &&
        p['consumptionSummary'] is List &&
        (p['consumptionSummary'] as List).whereType<Map>().any((e) => e['consumptionType'] == 'DATA' && e['unit'] == 'BYTE')).toList();
      if (plans.isEmpty) return null;
      final seen = <String>{};
      final now = DateTime.now();
      double total = 0, used = 0, remaining = 0;
      DateTime? earliest, latest;
      int count = 0;
      for (final plan in plans) {
        final id = (plan['id'] ?? '').toString().trim();
        if (plans.length > 1 && (id.isEmpty || !seen.add(id))) return null;
        final expiry = DateTime.tryParse((plan['expirationDate'] ?? '').toString());
        final activation = DateTime.tryParse((plan['activationDate'] ?? '').toString());
        if (plans.length > 1 && (expiry == null || activation == null)) return null;
        if ((expiry != null && !expiry.isAfter(now)) || (activation != null && activation.isAfter(now))) continue;
        final entries = (plan['consumptionSummary'] as List).whereType<Map>()
          .where((e) => e['consumptionType'] == 'DATA').toList();
        if (entries.isEmpty) return null;
        for (final e in entries) {
          if (e['unit'] != 'BYTE') return null;
          final t = number(e['totalAmount']), r = number(e['remainingAmount']), u = number(e['consumedAmount']);
          if (t == null || t <= 0 || r == null || r > t ||
              (u != null && (u > t || (t-u-r).abs() > 1048576))) return null;
          total += t; remaining += r; used += u ?? (t-r);
        }
        count++;
        if (expiry != null && expiry.year < 2090) {
          if (earliest == null || expiry.isBefore(earliest)) earliest = expiry;
          if (latest == null || expiry.isAfter(latest)) latest = expiry;
        }
      }
      if (total <= 0) return null;
      const gib = 1073741824;
      return VerifiedUsage(total: total/gib, used: used/gib, remaining: remaining/gib,
        observedAt: source['queriedAt']?.toString(), expiresAt: earliest?.toIso8601String(), latestPackageExpiry: latest?.toIso8601String(), packageCount: count);
    }
    return null;
  }
}
