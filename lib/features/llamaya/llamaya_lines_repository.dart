import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import 'llamaya_line.dart';
import 'llamaya_usage.dart';

class LlamayaLinesRepository {
  LlamayaLinesRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  static const _base = '/api/v1/activationsim/sales/lines';

  void _verifySession(int revision) {
    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Line session changed.');
    }
  }

  Future<LlamayaLinePage> fetchLines({int page = 1, int limit = 50}) async {
    if (page < 1 || limit < 1 || limit > 100) {
      throw ArgumentError('Invalid pagination.');
    }

    final revision = AuthState.instance.sessionRevision;

    final result = await _apiClient.get<LlamayaLinePage>(
      '$_base/',
      queryParameters: {'page': page, 'limit': limit},
      parser: LlamayaLinePage.fromResponse,
    );

    _verifySession(revision);

    return result;
  }

  static String parseInstallationQr(dynamic response) {
    if (response is! Map ||
        response['available'] != true ||
        response['status'] != 'completed' ||
        response['source'] != 'stored_original_activation' ||
        response['new_qr_issued'] != false) {
      throw StateError('Installation QR unavailable.');
    }

    final code = response['activation_code']?.toString() ?? '';

    if (!code.startsWith(r'LPA:1$') ||
        code.split(r'$').length < 3 ||
        RegExp(r'\s').hasMatch(code)) {
      throw StateError('Invalid installation QR.');
    }

    return code;
  }

  Future<String> fetchInstallationQr(LlamayaLine line) async {
    if (!line.canReadQr ||
        !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(line.reference)) {
      throw StateError('QR unavailable for this line.');
    }

    final revision = AuthState.instance.sessionRevision;

    final result = await _apiClient.get<String>(
      '$_base/${line.reference}/installation-qr/',
      parser: parseInstallationQr,
    );

    _verifySession(revision);

    return result;
  }

  Future<LlamayaUsage> fetchUsage(LlamayaLine line) async {
    final mobileNumber = line.mobileNumber;

    if (!line.canCheckUsage ||
        mobileNumber == null ||
        mobileNumber.isEmpty ||
        !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(line.reference)) {
      throw StateError('Usage unavailable for this line.');
    }

    final revision = AuthState.instance.sessionRevision;

    final result = await _apiClient.get<LlamayaUsage>(
      '$_base/${line.reference}/usage/',
      parser: (response) =>
          LlamayaUsage.fromResponse(response, mobileNumber: mobileNumber),
    );

    _verifySession(revision);

    return result;
  }
}
