import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/routing/app_role.dart';
import '../../core/storage/token_storage.dart';

class CustomerDirectory {
  const CustomerDirectory({required this.customers, required this.count});

  final List<CustomerDirectoryItem> customers;
  final int count;

  /// Backwards-compatible name list used by existing callers/tests.
  List<String> get names =>
      customers.map((customer) => customer.name).toList(growable: false);

  factory CustomerDirectory.fromResponse(dynamic response) {
    final root = response is Map
        ? Map<String, dynamic>.from(response)
        : <String, dynamic>{};
    final data = root['data'] is Map
        ? Map<String, dynamic>.from(root['data'] as Map)
        : root;
    final raw = data['clients'] ?? data['results'] ?? data['items'] ?? const [];
    final customers = raw is List
        ? raw
              .whereType<Map>()
              .map(
                (item) => CustomerDirectoryItem.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .where((item) => item.name.isNotEmpty)
              .toList(growable: false)
        : const <CustomerDirectoryItem>[];
    return CustomerDirectory(
      customers: customers,
      count:
          int.tryParse(
            '${data['count'] ?? data['total'] ?? customers.length}',
          ) ??
          customers.length,
    );
  }
}

class CustomerDirectoryItem {
  const CustomerDirectoryItem({
    required this.id,
    required this.name,
    required this.email,
    required this.phoneNumber,
    required this.status,
    required this.isActive,
    required this.currentPlan,
    required this.totalOrders,
    required this.totalSpent,
    required this.totalEsims,
    required this.activeEsims,
  });

  final int? id;
  final String name;
  final String email;
  final String phoneNumber;
  final String status;
  final bool? isActive;
  final String currentPlan;
  final int totalOrders;
  final double totalSpent;
  final int totalEsims;
  final int activeEsims;

  factory CustomerDirectoryItem.fromJson(Map<String, dynamic> json) {
    final user = json['user'] is Map
        ? Map<String, dynamic>.from(json['user'] as Map)
        : const <String, dynamic>{};
    final stats = json['statistics'] is Map
        ? Map<String, dynamic>.from(json['statistics'] as Map)
        : const <String, dynamic>{};
    final first = '${json['first_name'] ?? user['first_name'] ?? ''}'.trim();
    final last = '${json['last_name'] ?? user['last_name'] ?? ''}'.trim();
    final fullName =
        '${json['full_name'] ?? json['name'] ?? json['company_name'] ?? '$first $last'}'
            .trim();
    final rawActive = json['is_active'];

    return CustomerDirectoryItem(
      id: int.tryParse('${json['id'] ?? ''}'),
      name: fullName,
      email: '${json['email'] ?? user['email'] ?? ''}'.trim(),
      phoneNumber: '${json['phone_number'] ?? user['phone_number'] ?? ''}'
          .trim(),
      status: '${json['status'] ?? ''}'.trim().toLowerCase(),
      isActive: rawActive is bool
          ? rawActive
          : rawActive == null
          ? null
          : rawActive.toString().toLowerCase() == 'true',
      currentPlan: '${json['current_plan'] ?? ''}'.trim(),
      totalOrders: _toInt(stats['total_orders'] ?? json['total_orders']),
      totalSpent: _toDouble(stats['total_spent'] ?? json['total_spent']),
      totalEsims: _toInt(stats['total_esims'] ?? json['total_esims']),
      activeEsims: _toInt(stats['active_esims'] ?? json['active_esims']),
    );
  }
}

class CustomersRepository {
  CustomersRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _tokenStorage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  Future<String> _partnerPath() async {
    final profile = await _tokenStorage.readProfile();
    final role = parseAppRole(profile?['role']?.toString());
    if (role == AppRole.dealer) return ApiEndpoints.dealerClients;
    if (role == AppRole.reseller) return ApiEndpoints.resellerClients;
    throw StateError('Partner customer workspace unavailable.');
  }

  Future<CustomerDirectory> fetchCustomers() async {
    final path = await _partnerPath();
    final items = <CustomerDirectoryItem>[];
    final seen = <int>{};
    int? total;
    for (var page = 1; page <= 100; page++) {
      final response = await _apiClient.get<dynamic>(path,
        queryParameters: {'page': page, 'page_size': 100}, parser: (v) => v);
      final normalized = response is List ? {'results': response} : response;
      if (normalized is! Map) throw StateError('Invalid customer directory.');
      final data = normalized['data'] is Map ? normalized['data'] as Map : normalized;
      final directory = CustomerDirectory.fromResponse(data);
      total ??= directory.count;
      final before = items.length;
      for (final customer in directory.customers) {
        final id = customer.id;
        if (id == null || id <= 0) continue;
        if (seen.add(id)) items.add(customer);
      }
      if (data['next'] == null && normalized['next'] == null) break;
      if (items.length == before || page == 100) {
        throw StateError('Customer directory pagination is incomplete.');
      }
    }
    return CustomerDirectory(customers: items, count: total ?? items.length);
  }

  Future<CustomerDirectoryItem> saveCustomer({
    int? id, required String name, required String email, required String phone,
  }) async {
    final path = await _partnerPath();
    final cleanName = name.trim();
    final cleanEmail = email.trim();
    final cleanPhone = phone.trim().replaceAll(RegExp(r'[\s()\-]'), '');
    if (cleanName.length < 2 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanEmail) ||
        !RegExp(r'^\+[1-9][0-9]{8,14}$').hasMatch(cleanPhone) ||
        (id != null && id <= 0)) {
      throw ArgumentError('Enter a valid name, email and international phone.');
    }
    final payload = {'full_name': cleanName, 'email': cleanEmail, 'phone_number': cleanPhone};
    CustomerDirectoryItem parse(dynamic response) {
      if (response is! Map || response['success'] == false) {
        throw StateError('Customer save not confirmed.');
      }
      final root = response['data'] is Map ? response['data'] as Map : response;
      final item = CustomerDirectoryItem.fromJson(Map<String, dynamic>.from(root));
      if (item.id == null || item.id! <= 0 || (id != null && item.id != id)) {
        throw StateError('Customer identity not confirmed.');
      }
      return item;
    }
    if (id == null) {
      return _apiClient.post<CustomerDirectoryItem>(path, data: {
        ...payload, 'country_of_travel': 'Unknown',
      }, parser: parse);
    }
    return _apiClient.patch<CustomerDirectoryItem>('$path$id/', data: payload, parser: parse);
  }
}

int _toInt(dynamic value) => int.tryParse(value?.toString() ?? '') ?? 0;
double _toDouble(dynamic value) =>
    double.tryParse(value?.toString() ?? '') ?? 0;
