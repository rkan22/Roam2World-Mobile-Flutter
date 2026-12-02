import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'worldmove_fixed_catalog.dart';

class WorldmoveBulkRepository {
  WorldmoveBulkRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  static List<String> parseIccids(String input) {
    final values = input
        .split(RegExp(r'[\s,;]+'))
        .where((value) => value.isNotEmpty)
        .toList();

    if (values.isEmpty ||
        values.length > 100 ||
        values.toSet().length != values.length ||
        values.any((value) => !RegExp(r'^[0-9]{20}$').hasMatch(value))) {
      throw StateError('Invalid or duplicate ICCID.');
    }

    return List.unmodifiable(values);
  }

  static Map<String, dynamic> parsePreview(
    dynamic data,
    List<String> iccids,
    String sku,
  ) {
    if (data is! Map ||
        data['provider'] != 'worldmove' ||
        data['read_only'] != true ||
        data['validate_only'] != true ||
        data['funds_reserved'] != false ||
        data['supplier_purchase_sent'] != false ||
        data['checkout_enabled'] != false ||
        data['currency'] != 'USD' ||
        data['results'] is! List ||
        data['count'] != iccids.length) {
      throw StateError('Invalid bulk quote.');
    }

    final rows = data['results'] as List;

    if (rows.length != iccids.length) {
      throw StateError('Bulk result count mismatch.');
    }

    var total = 0;
    var valid = 0;

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];

      if (row is! Map ||
          row['index'] != i ||
          row['simNum'] != iccids[i] ||
          row['wmproductId'] != sku) {
        throw StateError('Bulk quote identity mismatch.');
      }

      if (row['success'] == true) {
        if (row['status'] != 'valid' ||
            row['currency'] != 'USD' ||
            row['client_id'] is! int ||
            (row['client_id'] as int) <= 0) {
          throw StateError('Invalid row confirmation.');
        }

        total += WorldmoveFixedCatalog.cents('${row['quoted_charge_usd']}');

        valid++;
      } else if (row['success'] != false || row['status'] != 'blocked') {
        throw StateError('Unverified bulk result.');
      }
    }

    if (data['valid_count'] != valid) {
      throw StateError('Valid row count mismatch.');
    }

    if (valid == rows.length) {
      if (data['success'] != true ||
          WorldmoveFixedCatalog.cents('${data['quoted_total_usd']}') != total) {
        throw StateError('Bulk total mismatch.');
      }
    } else {
      if (data['success'] != false || data['quoted_total_usd'] != null) {
        throw StateError('Partial batch cannot be approved.');
      }
    }

    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> preview({
    required List<String> iccids,
    required WorldmoveFixedOffer offer,
  }) async {
    final validated = parseIccids(iccids.join('\n'));

    if (!offer.physical || WorldmoveFixedCatalog.isDailySku(offer.id)) {
      throw StateError('Fixed physical package required.');
    }

    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    void ensureSession() {
      if (!auth.isAuthenticated || auth.sessionRevision != revision) {
        throw StateError('Session changed.');
      }
    }

    ensureSession();

    final profile = await _storage.readProfile();

    ensureSession();

    if (!const {'reseller', 'dealer'}.contains(profile?['role'])) {
      throw StateError('Partner required.');
    }

    final result = await _api.post<Map<String, dynamic>>(
      '/api/v1/mobile/worldmove/fixed-preview/',
      data: {
        'items': [
          for (final iccid in validated)
            {'simNum': iccid, 'wmproductId': offer.id},
        ],
      },
      parser: (data) => parsePreview(data, validated, offer.id),
    );

    ensureSession();

    return result;
  }
}
