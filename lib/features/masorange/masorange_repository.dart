import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

import 'masorange_catalog.dart';

class MasOrangeRepository {
  MasOrangeRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  void ensureSession(int revision) {
    final auth = AuthState.instance;

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('MasOrange session changed.');
    }
  }

  Future<void> requirePartner(int revision) async {
    ensureSession(revision);

    final profile = await _storage.readProfile();

    ensureSession(revision);

    if (!const {'reseller', 'dealer'}.contains(profile?['role']?.toString()) ||
        (profile?['user_id']?.toString() ?? '').isEmpty) {
      throw StateError('Partner account required.');
    }
  }

  Future<MasOrangeCatalog> fetchCatalog() async {
    final revision = AuthState.instance.sessionRevision;

    await requirePartner(revision);

    final result = await _api.get<MasOrangeCatalog>(
      '/api/v1/tiekom/mobile/catalog/',
      parser: MasOrangeCatalog.fromResponse,
    );

    ensureSession(revision);

    return result;
  }

  Future<Map<String, dynamic>> quoteEsim({
    required MasOrangeOffer offer,
    required int clientId,
  }) async {
    if (offer.physical || clientId <= 0) {
      throw StateError('Invalid eSIM checkout.');
    }

    final revision = AuthState.instance.sessionRevision;

    await requirePartner(revision);

    final result = await _api.post<Map<String, dynamic>>(
      '/api/v1/tiekom/esim/checkout-preview/',
      data: {
        'client_id': clientId,
        'supplier_code': offer.id,
        'include_finance_preview': true,
      },
      parser: (response) {
        if (response is! Map ||
            response['success'] != true ||
            response['provider'] != 'tiekom' ||
            response['client_id'] != clientId ||
            response['currency'] != 'EUR' ||
            response['preflight_checked'] != true ||
            response['funds_reserved'] != false ||
            response['order_created'] != false ||
            response['supplier_activation_sent'] != false ||
            response['checkout_enabled'] != false ||
            response['finance_preview'] is! Map ||
            response['product'] is! Map) {
          throw StateError('Invalid MasOrange quote.');
        }

        final product = response['product'] as Map;

        if (product['supplier_code'] != offer.id ||
            product['type'] != 'esim' ||
            product['data_gb'] != offer.dataGb ||
            product['validity_days'] != 30) {
          throw StateError('Quote identity mismatch.');
        }

        MasOrangeCatalog.cents('${response['selling_price']}');

        return Map<String, dynamic>.from(response);
      },
    );

    ensureSession(revision);

    return result;
  }
}
