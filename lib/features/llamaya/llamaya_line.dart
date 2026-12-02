class LlamayaLine {
  const LlamayaLine({
    required this.reference,
    required this.orderId,
    required this.packageName,
    required this.simType,
    required this.bundlePending,
    this.esimId,
    this.iccid,
    this.mobileNumber,
    this.validityDays,
    this.createdAt,
  });

  final String reference;
  final String orderId;
  final String packageName;
  final String simType;
  final bool bundlePending;

  final String? esimId;
  final String? iccid;
  final String? mobileNumber;
  final int? validityDays;
  final DateTime? createdAt;

  bool get isPhysicalSim => simType == 'sim';

  bool get canCheckUsage => !bundlePending;

  bool get canReadQr => simType == 'esim' && !bundlePending;

  static LlamayaLine? fromJson(dynamic row) {
    if (row is! Map ||
        row['display_brand']?.toString().toLowerCase() != 'llamaya') {
      return null;
    }

    final reference = row['reference']?.toString() ?? '';
    final type = row['sim_type']?.toString() ?? '';
    final orderId = row['financial_order_id']?.toString() ?? '';

    if (!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(reference) ||
        !const {'esim', 'sim'}.contains(type) ||
        orderId.isEmpty) {
      return null;
    }

    return LlamayaLine(
      reference: reference,
      orderId: orderId,
      packageName: row['package_name']?.toString() ?? 'Llamaya',
      simType: type,
      bundlePending:
          row['bundle_pending'] != false || row['bundle_status'] != 'completed',
      esimId: row['esim_id']?.toString(),
      iccid: row['iccid']?.toString(),
      mobileNumber: row['mobile_number']?.toString(),
      validityDays: int.tryParse('${row['validity_days']}'),
      createdAt: DateTime.tryParse('${row['created_at']}'),
    );
  }
}

class LlamayaLinePage {
  const LlamayaLinePage({
    required this.lines,
    required this.total,
    required this.page,
    required this.limit,
  });

  final List<LlamayaLine> lines;
  final int total;
  final int page;
  final int limit;

  bool get hasMore => limit > 0 && page * limit < total;

  factory LlamayaLinePage.fromResponse(dynamic response) {
    if (response is! Map || response['data'] is! List) {
      throw StateError('Invalid Llamaya line response.');
    }

    final lines = <LlamayaLine>[];
    final seen = <String>{};

    for (final row in response['data'] as List) {
      final line = LlamayaLine.fromJson(row);

      if (line != null && seen.add(line.reference)) {
        lines.add(line);
      }
    }

    return LlamayaLinePage(
      lines: List.unmodifiable(lines),
      total: int.tryParse('${response['total']}') ?? 0,
      page: int.tryParse('${response['page']}') ?? 1,
      limit: int.tryParse('${response['limit']}') ?? 10,
    );
  }
}
