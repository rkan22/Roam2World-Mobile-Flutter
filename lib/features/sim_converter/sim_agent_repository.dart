import '../../core/api/api_client.dart';

class SimAgentRepository {
  SimAgentRepository({ApiClient? client}) : _client = client ?? ApiClient();
  final ApiClient _client;
  static const base = '/api/v1/sim-agent';

  static dynamic payload(dynamic raw) {
    if (raw is! Map || raw['success'] != true || !raw.containsKey('data')) {
      throw const FormatException('Invalid SIM Agent response');
    }
    return raw['data'];
  }

  static Map<String, dynamic> object(dynamic raw) {
    final data = payload(raw);
    if (data is! Map) throw const FormatException('Invalid SIM Agent object');
    return Map<String, dynamic>.from(data);
  }

  static List<Map<String, dynamic>> rows(dynamic raw) {
    final data = payload(raw);
    final list = data is Map ? data['results'] : data;
    if (list is! List || list.any((item) => item is! Map)) {
      throw const FormatException('Invalid SIM Agent list');
    }
    return list.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> devices() =>
      _client.get('$base/devices/', parser: rows);
  Future<List<Map<String, dynamic>>> jobs() =>
      _client.get('$base/jobs/', parser: rows);
  Future<Map<String, dynamic>> credits() =>
      _client.get('$base/credits/', parser: object);
  Future<Map<String, dynamic>> statistics() =>
      _client.get('$base/statistics/', queryParameters: {'source': 'remote'}, parser: object);

  Future<Map<String, dynamic>> queue(String deviceId, int esimId) =>
      _client.post('$base/jobs/', data: {'device_id': deviceId, 'esim_id': esimId}, parser: object);

  Future<void> cancel(String jobId) =>
      _client.delete('$base/jobs/${Uri.encodeComponent(jobId)}/');

  Future<List<Map<String, dynamic>>> creditRequests() =>
      _client.get('$base/credit-requests/', parser: rows);

  Future<Map<String, dynamic>> requestCredits(int credits) {
    if (!const [10, 25, 50, 100].contains(credits)) throw ArgumentError('Invalid credit amount');
    return _client.post('$base/credit-requests/', data: {'credits': credits}, parser: object);
  }

  Future<Map<String, dynamic>> reviewCredit(String id, {required bool approve}) =>
      _client.post('$base/credit-requests/${Uri.encodeComponent(id)}/review/',
        data: {'action': approve ? 'approve' : 'reject', 'payment_confirmed': approve}, parser: object);

  Future<Map<String, dynamic>> transferCredits(int dealerId, String amount) =>
      _client.post('$base/credits/transfer/', data: {'dealer_id': dealerId, 'amount': amount}, parser: object);

  static bool canTransfer(Map<String, dynamic> credit, String amount) {
    if (!RegExp(r'^\d+(?:\.\d{1,2})?
    final amount = double.tryParse('$value');
    return amount != null && amount.isFinite && amount >= 0 ? amount : null;
  }

  static bool canQueue(Map<String, dynamic> credit) {
    final fee = euro(credit['provisioning_fee']);
    final available = euro(credit['available_balance']);
    return credit['currency'] == 'EUR' && fee != null && fee > 0 &&
        available != null && available >= fee;
  }

  static bool pendingForEsim(List<Map<String, dynamic>> jobs, int esimId) =>
      jobs.any((job) => '${job['esim_id']}' == '$esimId' &&
          const ['queued', 'claimed'].contains(job['status']));
}
).hasMatch(amount)) return false;
    final value = euro(amount);
    final available = euro(credit['available_balance']);
    return credit['currency'] == 'EUR' && value != null && value > 0 &&
        available != null && value <= available;
  }

  static double? euro(dynamic value) {
    final amount = double.tryParse('$value');
    return amount != null && amount.isFinite && amount >= 0 ? amount : null;
  }

  static bool canQueue(Map<String, dynamic> credit) {
    final fee = euro(credit['provisioning_fee']);
    final available = euro(credit['available_balance']);
    return credit['currency'] == 'EUR' && fee != null && fee > 0 &&
        available != null && available >= fee;
  }

  static bool pendingForEsim(List<Map<String, dynamic>> jobs, int esimId) =>
      jobs.any((job) => '${job['esim_id']}' == '$esimId' &&
          const ['queued', 'claimed'].contains(job['status']));
}
