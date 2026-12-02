import 'dart:convert';
import 'dart:typed_data';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'masorange_repository.dart';

class MasOrangeDeliveryRepository {
  MasOrangeDeliveryRepository({
    ApiClient? apiClient,
    TokenStorage? tokenStorage,
  }) : _api = apiClient ?? ApiClient(),
       _guard = MasOrangeRepository(
         apiClient: apiClient,
         tokenStorage: tokenStorage,
       );

  final ApiClient _api;
  final MasOrangeRepository _guard;

  static Uint8List parseQr(dynamic data, int orderId) {
    if (data is! Map ||
        data['success'] != true ||
        data['provider'] != 'tiekom' ||
        data['order_id'] != orderId ||
        data['qr_verified'] != true ||
        data['mime_type'] != 'image/png' ||
        data['qr_base64'] is! String) {
      throw StateError('Verified QR unavailable.');
    }

    final encoded = data['qr_base64'] as String;

    if (encoded.isEmpty || encoded.length > 2666668) {
      throw StateError('Invalid QR data size.');
    }

    final bytes = base64Decode(encoded);

    const signature = [137, 80, 78, 71, 13, 10, 26, 10];

    if (bytes.length <= 8 || bytes.length > 2000000) {
      throw StateError('Invalid QR image.');
    }

    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) {
        throw StateError('Invalid PNG signature.');
      }
    }

    return bytes;
  }

  static Map<String, String> parsePinPuk(dynamic data, int orderId) {
    if (data is! Map || data['order_id'] != orderId) {
      throw StateError('PIN/PUK identity mismatch.');
    }

    final result = <String, String>{};

    for (final field in ['pin1', 'pin2', 'puk1', 'puk2']) {
      final value = data[field];

      if (value == null) continue;

      final pattern = field.startsWith('puk') ? r'^[0-9]{8}$' : r'^[0-9]{4,8}$';

      if (value is! String || !RegExp(pattern).hasMatch(value)) {
        throw StateError('Invalid PIN/PUK response.');
      }

      result[field] = value;
    }

    if (result.isEmpty) {
      throw StateError('PIN/PUK unavailable.');
    }

    return Map.unmodifiable(result);
  }

  Future<Uint8List> fetchQr(int orderId) async {
    if (orderId <= 0) {
      throw StateError('Invalid order ID.');
    }

    final revision = AuthState.instance.sessionRevision;

    await _guard.requirePartner(revision);

    final result = await _api.get<Uint8List>(
      '/api/v1/tiekom/mobile/orders/$orderId/qr/',
      parser: (data) => parseQr(data, orderId),
    );

    _guard.ensureSession(revision);

    return result;
  }

  Future<Map<String, String>> fetchPinPuk(int orderId) async {
    if (orderId <= 0) {
      throw StateError('Invalid order ID.');
    }

    final revision = AuthState.instance.sessionRevision;

    await _guard.requirePartner(revision);

    final result = await _api.get<Map<String, String>>(
      '/api/v1/tiekom/mobile/orders/$orderId/pin-puk/',
      parser: (data) => parsePinPuk(data, orderId),
    );

    _guard.ensureSession(revision);

    return result;
  }
}
