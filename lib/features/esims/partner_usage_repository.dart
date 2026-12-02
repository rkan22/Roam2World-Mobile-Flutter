import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';

class PartnerUsageResult {
  const PartnerUsageResult({
    required this.provider,
    required this.usedGb,
    required this.remainingGb,
    required this.scope,
  });

  final String provider;
  final double usedGb;
  final double? remainingGb;
  final String scope;

  static double number(dynamic raw) {
    final value = double.tryParse('$raw');

    if (value == null || !value.isFinite || value < 0) {
      throw StateError('Unverified usage value.');
    }

    return value;
  }

  factory PartnerUsageResult.masOrange(dynamic response) {
    if (response is! Map ||
        response['provider'] != 'tiekom' ||
        response['source'] != 'tiekom_consumolinea' ||
        response['usage_verified'] != true ||
        response['is_live_read'] != true) {
      throw StateError('MasOrange usage unavailable.');
    }

    return PartnerUsageResult(
      provider: 'MasOrange',
      usedGb: number(response['used_gb']),
      remainingGb: null,
      scope: 'Month to date',
    );
  }
}

class PartnerUsageRepository {
  PartnerUsageRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _api = apiClient ?? ApiClient(),
      _storage = tokenStorage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  Future<PartnerUsageResult> masOrange(String iccid) async {
    if (!RegExp(r'^[0-9]{19}$').hasMatch(iccid)) {
      throw StateError('Invalid MasOrange ICCID.');
    }

    final auth = AuthState.instance;
    final revision = auth.sessionRevision;

    void ensureSession() {
      if (!auth.isAuthenticated || auth.sessionRevision != revision) {
        throw StateError('Usage session changed.');
      }
    }

    ensureSession();

    final profile = await _storage.readProfile();

    ensureSession();

    if (!const {'reseller', 'dealer'}.contains(profile?['role']?.toString())) {
      throw StateError('Partner account required.');
    }

    final result = await _api.post<PartnerUsageResult>(
      '/api/v1/tiekom/tracking/owned/usage/',
      data: {'iccid': iccid},
      parser: PartnerUsageResult.masOrange,
    );

    ensureSession();

    return result;
  }
}
