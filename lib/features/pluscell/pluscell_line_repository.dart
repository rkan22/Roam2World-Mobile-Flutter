import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import 'pluscell_operations.dart';
import 'pluscell_line_catalog.dart';

class PluscellLineRepository {
  PluscellLineRepository({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  Future<Map<String, dynamic>> renewalPackages({
    required String iccid,
    required int esimId,
  }) async {
    if (esimId <= 0 || !RegExp(r'^[0-9]{19,22}$').hasMatch(iccid)) {
      throw StateError('Invalid eSIM identity.');
    }

    final revision = AuthState.instance.sessionRevision;
    final guard = PluscellOperations();

    guard.ensureSession(revision);

    final result = await _api.get<Map<String, dynamic>>(
      '/api/v1/tsim/esim-renewal-packages/',
      queryParameters: {'iccid': iccid},
      parser: (response) {
        final data = Map<String, dynamic>.from(response as Map);

        if (data['success'] != true ||
            data['iccid'] != iccid ||
            data['esim_id'] != esimId ||
            data['packages'] is! List) {
          throw StateError('Renewal catalog unavailable.');
        }

        return data;
      },
    );

    guard.ensureSession(revision);

    return result;
  }

  Future<Map<String, dynamic>> otaPackages(int inventoryId) async {
    if (inventoryId <= 0) {
      throw StateError('Invalid inventory identity.');
    }

    final revision = AuthState.instance.sessionRevision;
    final guard = PluscellOperations();

    guard.ensureSession(revision);

    final result = await _api.get<Map<String, dynamic>>(
      '/api/v1/tsim/physical-ota-packages/',
      queryParameters: {'inventory_id': inventoryId},
      parser: (response) {
        final data = Map<String, dynamic>.from(response as Map);

        if (data['success'] != true || data['inventory_id'] != inventoryId) {
          throw StateError('OTA catalog unavailable.');
        }

        return data;
      },
    );

    guard.ensureSession(revision);

    return result;
  }

  Future<List<PluscellStockCard>> stock() async {
    final revision = AuthState.instance.sessionRevision;
    final guard = PluscellOperations();

    guard.ensureSession(revision);

    final result = await _api.get<List<PluscellStockCard>>(
      '/api/v1/tsim/physical-ota-inventory/',
      parser: PluscellStockCard.parse,
    );

    guard.ensureSession(revision);

    return result;
  }

  Future<List<PluscellLineOffer>> offers({
    required PluscellOperation operation,
    required int targetId,
    String? iccid,
  }) async {
    if (operation == PluscellOperation.esim) {
      throw StateError('Invalid line operation.');
    }

    final response = operation == PluscellOperation.ota
        ? await otaPackages(targetId)
        : await renewalPackages(iccid: iccid ?? '', esimId: targetId);

    return PluscellLineOffer.parse(
      response,
      operation: operation,
      targetId: targetId,
    );
  }
}
