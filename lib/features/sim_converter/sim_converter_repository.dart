import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/auth/auth_state.dart';
import 'sim_converter_data.dart';

class SimConverterRepository {
  SimConverterRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  void _ensureSession(int revision) {
    final auth = AuthState.instance;

    if (!auth.isAuthenticated || auth.sessionRevision != revision) {
      throw StateError('SIM Converter session changed.');
    }
  }

  static String validateActivationCode(String input) {
    final value = input.trim();

    if (value.isEmpty ||
        value.length > 4096 ||
        RegExp(r'[\x00-\x20\x7f]').hasMatch(value)) {
      throw StateError('Invalid activation code.');
    }

    final normalized = value.startsWith('LPA:') ? value.substring(4) : value;

    final parts = normalized.split(r'$');

    if (parts.length < 3 ||
        parts.first != '1' ||
        parts[1].isEmpty ||
        parts[2].isEmpty) {
      throw StateError('Invalid LPA activation code.');
    }

    final host = parts[1];

    if (!RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(host) ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        !host.contains('.')) {
      throw StateError('Invalid SM-DP+ address.');
    }

    return value;
  }

  Future<SimConverterWorkspace> fetchConversions() async {
    final revision = AuthState.instance.sessionRevision;

    _ensureSession(revision);

    final result = await _apiClient.get<SimConverterWorkspace>(
      ApiEndpoints.simConverterConversions,
      queryParameters: const {'page_size': 100},
      parser: SimConverterWorkspace.fromResponse,
    );

    _ensureSession(revision);

    return result;
  }

  Future<ActivationParseResult> parseActivationCode(
    String activationCode,
  ) async {
    final revision = AuthState.instance.sessionRevision;

    _ensureSession(revision);

    final value = validateActivationCode(activationCode);

    final result = await _apiClient.post<ActivationParseResult>(
      ApiEndpoints.simConverterParseActivationCode,
      data: {'activation_code': value},
      parser: ActivationParseResult.fromResponse,
    );

    _ensureSession(revision);

    return result;
  }
}
