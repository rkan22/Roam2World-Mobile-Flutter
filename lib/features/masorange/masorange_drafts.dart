import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'masorange_catalog.dart';
import 'masorange_repository.dart';
import 'masorange_physical_repository.dart';

class MasOrangeDrafts {
  MasOrangeDrafts({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage(),
      _guard = MasOrangeRepository(
        apiClient: apiClient,
        tokenStorage: tokenStorage,
      );

  final ApiClient _api;
  final TokenStorage _storage;
  final MasOrangeRepository _guard;

  static final Set<String> _active = {};

  static const draftEnabled = bool.fromEnvironment(
    'MASORANGE_MOBILE_DRAFT_ENABLED',
    defaultValue: false,
  );

  static String newReference() {
    final random = Random.secure();

    return 'masorange-${List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  Future<String> _key({
    required bool physical,
    required String target,
    required int revision,
  }) async {
    await _guard.requirePartner(revision);

    final profile = await _storage.readProfile();

    _guard.ensureSession(revision);

    final userId = profile?['user_id']?.toString() ?? '';
    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty ||
        target.isEmpty ||
        !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Invalid partner identity.');
    }

    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'masorange-draft-v1',
              userId,
              role,
              physical ? 'physical' : 'esim',
              target,
            ]),
          ),
        )
        .toString();
  }

  static Map<String, dynamic> validateDraft(
    dynamic response,
    Map<String, dynamic> expected,
  ) {
    final physical = expected.containsKey('inventory_id');

    if (response is! Map ||
        response['success'] != true ||
        response['draft_id'] is! int ||
        (response['draft_id'] as int) <= 0 ||
        response['client_order_id'] != expected['client_order_id'] ||
        response['client_id'] != expected['client_id'] ||
        response['supplier_code'] != expected['supplier_code'] ||
        response['currency'] != 'EUR' ||
        response['status'] != 'blocked' ||
        response['funds_reserved'] != false ||
        response['supplier_activation_sent'] != false ||
        response['checkout_enabled'] != false ||
        (physical &&
            (response['inventory_id'] != expected['inventory_id'] ||
                response['order_created'] != false)) ||
        (!physical && response['financial_order_created'] != false)) {
      throw StateError('Draft requires reconciliation.');
    }

    if (MasOrangeCatalog.cents('${response['selling_price_eur']}') !=
        MasOrangeCatalog.cents('${expected['expected_price_eur']}')) {
      throw StateError('Draft price mismatch.');
    }

    return Map<String, dynamic>.from(response);
  }

  Future<Map<String, dynamic>> recover({
    required bool physical,
    required String target,
  }) async {
    final revision = AuthState.instance.sessionRevision;

    final key = await _key(
      physical: physical,
      target: target,
      revision: revision,
    );

    final raw = await _storage.readCheckoutReference(key);

    _guard.ensureSession(revision);

    if (raw == null) {
      return {'pending': false};
    }

    final expected = Map<String, dynamic>.from(jsonDecode(raw) as Map);

    final kind = physical ? 'physical-sim' : 'esim';

    final result = await _api.get<Map<String, dynamic>>(
      '/api/v1/tiekom/$kind/draft/status/',
      queryParameters: {'client_order_id': expected['client_order_id']},
      parser: (response) => validateDraft(response, expected),
    );

    _guard.ensureSession(revision);

    return result;
  }

  Future<Map<String, dynamic>> create({
    required MasOrangeOffer offer,
    required int clientId,
    required String priceEur,
    required DateTime quotedAt,
    required bool confirmed,
    MasOrangePhysicalQuote? physicalQuote,
  }) async {
    final age = DateTime.now().toUtc().difference(quotedAt.toUtc());

    if (!draftEnabled ||
        !confirmed ||
        clientId <= 0 ||
        age.isNegative ||
        age >= const Duration(minutes: 2)) {
      throw StateError('Draft creation unavailable.');
    }

    MasOrangeCatalog.cents(priceEur);

    if (offer.physical) {
      if (physicalQuote == null ||
          !physicalQuote.isFresh ||
          physicalQuote.clientId != clientId ||
          physicalQuote.sku != offer.id ||
          physicalQuote.inventoryId <= 0 ||
          MasOrangeCatalog.cents(physicalQuote.priceEur) !=
              MasOrangeCatalog.cents(priceEur)) {
        throw StateError('Physical SIM proof invalid.');
      }
    } else if (physicalQuote != null) {
      throw StateError('Invalid eSIM draft.');
    }

    final target = offer.physical ? physicalQuote!.iccid : '$clientId';

    final revision = AuthState.instance.sessionRevision;

    final key = await _key(
      physical: offer.physical,
      target: target,
      revision: revision,
    );

    if (!_active.add(key)) {
      throw StateError('Draft already in progress.');
    }

    try {
      final existing = await _storage.readCheckoutReference(key);

      _guard.ensureSession(revision);

      if (existing != null) {
        throw StateError('Check existing draft first.');
      }

      final expected = <String, dynamic>{
        'client_id': clientId,
        'supplier_code': offer.id,
        'client_order_id': newReference(),
        'expected_price_eur': priceEur,
        if (offer.physical) 'inventory_id': physicalQuote!.inventoryId,
      };

      // Do not persist the signed registration proof.
      await _storage.saveCheckoutReference(key, jsonEncode(expected));

      _guard.ensureSession(revision);

      final kind = offer.physical ? 'physical-sim' : 'esim';

      final result = await _api.post<Map<String, dynamic>>(
        '/api/v1/tiekom/mobile/$kind/draft/',
        data: {
          ...expected,
          if (offer.physical) 'registration_proof': physicalQuote!.proof,
        },
        parser: (response) => validateDraft(response, expected),
      );

      _guard.ensureSession(revision);

      return result;
    } finally {
      _active.remove(key);
    }
  }
}
