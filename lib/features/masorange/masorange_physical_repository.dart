import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'masorange_catalog.dart';
import 'masorange_repository.dart';

class MasOrangePhysicalQuote {
  const MasOrangePhysicalQuote({
    required this.inventoryId,
    required this.clientId,
    required this.sku,
    required this.iccid,
    required this.proof,
    required this.priceEur,
    required this.receivedAt,
  });

  final int inventoryId;
  final int clientId;
  final String sku;
  final String iccid;
  final String proof;
  final String priceEur;
  final DateTime receivedAt;

  bool get isFresh {
    final age = DateTime.now().toUtc().difference(receivedAt.toUtc());

    return !age.isNegative && age < const Duration(minutes: 4);
  }
}

class MasOrangePhysicalRepository {
  MasOrangePhysicalRepository({
    ApiClient? apiClient,
    TokenStorage? tokenStorage,
  }) : _api = apiClient ?? ApiClient(),
       _guard = MasOrangeRepository(
         apiClient: apiClient,
         tokenStorage: tokenStorage,
       );

  final ApiClient _api;
  final MasOrangeRepository _guard;

  Future<MasOrangePhysicalQuote> verify({
    required MasOrangeOffer offer,
    required int clientId,
    required String iccid,
  }) async {
    if (!offer.physical ||
        clientId <= 0 ||
        !RegExp(r'^[0-9]{19}$').hasMatch(iccid)) {
      throw StateError('Invalid physical SIM identity.');
    }

    final revision = AuthState.instance.sessionRevision;

    await _guard.requirePartner(revision);

    final started = DateTime.now().toUtc();

    final registration = await _api.post<Map<String, dynamic>>(
      '/api/v1/tiekom/physical-sim/iccid-verifica/',
      data: {'iccid': iccid, 'client_id': clientId, 'supplier_code': offer.id},
      parser: (response) {
        if (response is! Map ||
            response['success'] != true ||
            response['read_only'] != true ||
            response['registration_checked'] != true ||
            response['supplier_registered'] != false ||
            response['can_continue_to_checkout'] != true ||
            response['client_id'] != clientId ||
            response['supplier_code'] != offer.id ||
            response['iccid_last4'] != iccid.substring(15) ||
            response['checkout_enabled'] != false ||
            response['supplier_activation_sent'] != false ||
            response['inventory_id'] is! int ||
            (response['inventory_id'] as int) <= 0 ||
            response['registration_proof'] is! String ||
            (response['registration_proof'] as String).isEmpty) {
          throw StateError('ICCID could not be verified.');
        }

        return Map<String, dynamic>.from(response);
      },
    );

    _guard.ensureSession(revision);

    final inventoryId = registration['inventory_id'] as int;

    final result = await _api.post<MasOrangePhysicalQuote>(
      '/api/v1/tiekom/physical-sim/checkout-preview/',
      data: {
        'inventory_id': inventoryId,
        'client_id': clientId,
        'supplier_code': offer.id,
        'include_finance_preview': false,
      },
      parser: (response) {
        if (response is! Map ||
            response['success'] != true ||
            response['inventory_id'] != inventoryId ||
            response['client_id'] != clientId ||
            response['iccid_last4'] != iccid.substring(15) ||
            response['currency'] != 'EUR' ||
            response['preflight_checked'] != true ||
            response['funds_reserved'] != false ||
            response['order_created'] != false ||
            response['checkout_enabled'] != false ||
            response['supplier_activation_sent'] != false ||
            response['product'] is! Map ||
            response['product']['type'] != 'simcard' ||
            response['product']['name'] !=
                'MasOrange ${offer.dataGb}GB 30 Days') {
          throw StateError('Physical SIM quote invalid.');
        }

        final amount = '${response['selling_price']}';

        MasOrangeCatalog.cents(amount);

        return MasOrangePhysicalQuote(
          inventoryId: inventoryId,
          clientId: clientId,
          sku: offer.id,
          iccid: iccid,
          proof: registration['registration_proof'] as String,
          priceEur: amount,
          receivedAt: started,
        );
      },
    );

    _guard.ensureSession(revision);

    if (!result.isFresh) {
      throw StateError('Registration proof expired.');
    }

    return result;
  }
}
