import 'dart:math';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/auth/auth_state.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/routing/app_role.dart';
import '../../core/storage/token_storage.dart';
import '../esims/esim_history_repository.dart';
import '../packages/package_catalog.dart';
import '../kpn/kpn_daily_package.dart';
import '../packages/cxtravel_catalog.dart';
import 'order_history.dart';
import 'order_result.dart';

class OrdersRepository {
  OrdersRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _tokenStorage = tokenStorage ?? TokenStorage();

  static final Set<String> _activeCxTravelCheckouts = <String>{};

  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;
  final Map<String, String> _checkoutClientOrderIds = <String, String>{};

  Future<OrderHistory> fetchOrders({String? status, String? search}) async {
    final profile = await _tokenStorage.readProfile();
    final role = parseAppRole(profile?['role']?.toString());
    final isAdmin = role == AppRole.admin;

    final query = <String, dynamic>{};
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }

    final history = await _apiClient.get<OrderHistory>(
      isAdmin ? ApiEndpoints.mobileAdminOrders : ApiEndpoints.mobileOrders,
      queryParameters: query,
      parser: OrderHistory.fromResponse,
    );

    final enrichedHistory = await _enrichCustomerNames(history);
    if (!isAdmin) return enrichedHistory;

    final normalizedStatus = status?.trim().toLowerCase() ?? '';
    final normalizedSearch = search?.trim().toLowerCase() ?? '';
    final filtered = enrichedHistory.orders
        .where((order) {
          final statusMatches =
              normalizedStatus.isEmpty ||
              order.status.toLowerCase() == normalizedStatus;
          final searchMatches =
              normalizedSearch.isEmpty ||
              order.orderNumber.toLowerCase().contains(normalizedSearch) ||
              order.packageName.toLowerCase().contains(normalizedSearch) ||
              order.customerName.toLowerCase().contains(normalizedSearch);
          return statusMatches && searchMatches;
        })
        .toList(growable: false);

    return OrderHistory(orders: filtered, count: filtered.length);
  }

  Future<OrderHistory> _enrichCustomerNames(OrderHistory history) async {
    if (history.orders.every((order) => order.customerName.trim().isNotEmpty)) {
      return history;
    }

    try {
      final page = await _apiClient.get<EsimHistoryPage>(
        ApiEndpoints.mobileEsimHistory,
        queryParameters: const {'limit': 200, 'offset': 0},
        parser: (response) {
          final root = Map<String, dynamic>.from(response as Map);
          final raw = root['data'] is List ? root['data'] as List : const [];
          return EsimHistoryPage(
            items: raw
                .whereType<Map>()
                .map(
                  (item) =>
                      EsimHistoryItem.fromJson(Map<String, dynamic>.from(item)),
                )
                .toList(),
            totalCount:
                int.tryParse(
                  '${root['total_count'] ?? root['count'] ?? raw.length}',
                ) ??
                raw.length,
            hasMore: root['has_more'] == true,
          );
        },
      );

      final byEsimId = <int, String>{};
      final byOrderNumber = <String, String>{};
      for (final item in page.items) {
        final name = item.customerName.trim();
        if (name.isEmpty) continue;
        if (item.id > 0) byEsimId[item.id] = name;
        final orderNumber = item.orderNumber.trim().toLowerCase();
        if (orderNumber.isNotEmpty) byOrderNumber[orderNumber] = name;
      }

      final orders = history.orders
          .map((order) {
            if (order.customerName.trim().isNotEmpty) return order;
            final byId = order.esimId == null ? null : byEsimId[order.esimId!];
            final byNumber =
                byOrderNumber[order.orderNumber.trim().toLowerCase()];
            final name = (byId ?? byNumber ?? '').trim();
            return name.isEmpty ? order : order.withCustomerName(name);
          })
          .toList(growable: false);

      return OrderHistory(orders: orders, count: history.count);
    } catch (_) {
      return history;
    }
  }

  Future<void> _verifyCxTravelOffer(MobilePackage package, String role) async {
    final path = switch (role) {
      'reseller' => '/api/v1/cxtravel/reseller-pricing-catalog/',
      'dealer' => '/api/v1/cxtravel/dealer-catalog-preview/',
      _ => null,
    };

    if (path == null) {
      throw StateError('CXTravel checkout is not available for this account.');
    }

    final catalog = await _apiClient.get<PackageCatalog>(
      path,
      parser: (response) => CxTravelCatalog.fromResponse(response, role: role),
    );

    final matches = catalog.packages
        .where((item) => item.id == package.id)
        .toList();

    if (matches.length != 1) {
      throw StateError('CXTravel package is no longer available.');
    }

    final current = matches.single;

    if (!package.hasValidWalletCharge ||
        !current.hasValidWalletCharge ||
        current.walletChargeCurrency != package.walletChargeCurrency ||
        current.walletChargeValue != package.walletChargeValue) {
      throw StateError(
        'Wallet charge changed. Refresh and confirm the new price.',
      );
    }

    if (current.currency != package.currency ||
        (current.price - package.price).abs() > 0.000001) {
      throw StateError('Package price changed. Refresh the catalog.');
    }

    if (current.activationDateRequired != package.activationDateRequired) {
      throw StateError('Activation requirements changed.');
    }
  }

  Future<MobileOrderResult> refreshCxTravelQr(MobileOrderSummary order) async {
    if (!order.canRefreshQr) {
      throw StateError('QR refresh is not available for this order.');
    }

    final revision = AuthState.instance.sessionRevision;

    final reference = order.clientOrderId;

    final status = await _apiClient.get<Map<String, dynamic>>(
      '/api/v1/cxtravel/mobile/order-status/',
      queryParameters: {'client_order_id': reference},
      parser: (response) => Map<String, dynamic>.from(response as Map),
    );

    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Order session changed.');
    }

    if (status['success'] != true ||
        status['provider'] != 'cxtravel' ||
        status['read_only'] != true ||
        status['client_order_id'] != reference ||
        status['order_id']?.toString() != order.id.toString() ||
        status['manual_reconciliation_required'] == true) {
      throw StateError('Order could not be verified.');
    }

    final packageId = status['package_id']?.toString() ?? '';

    if (packageId.isEmpty) {
      throw StateError('Order package could not be verified.');
    }

    return _recoverCxTravelOrder(
      reference: reference,
      packageId: packageId,
      sessionRevision: revision,
    );
  }

  Future<MobileOrderResult> _recoverCxTravelOrder({
    required String reference,
    required String packageId,
    required int sessionRevision,
  }) async {
    void ensureSession() {
      if (AuthState.instance.sessionRevision != sessionRevision) {
        throw StateError('Checkout session changed.');
      }
    }

    ensureSession();

    final current = await _apiClient.get<MobileOrderResult>(
      '/api/v1/cxtravel/mobile/order-status/',
      queryParameters: {'client_order_id': reference},
      parser: (response) {
        final data = Map<String, dynamic>.from(response as Map);

        if (data['success'] != true ||
            data['provider'] != 'cxtravel' ||
            data['client_order_id'] != reference ||
            data['package_id'] != packageId ||
            data['read_only'] != true) {
          throw StateError('Existing order could not be verified.');
        }

        if (data['manual_reconciliation_required'] == true) {
          throw StateError('Existing order requires support review.');
        }

        return MobileOrderResult.fromResponse(data);
      },
    );

    ensureSession();

    if (!current.isPending) {
      return current;
    }

    final result = await _apiClient.post<MobileOrderResult>(
      '/api/v1/cxtravel/mobile/order-readback/',
      data: {'client_order_id': reference},
      parser: (response) {
        final data = Map<String, dynamic>.from(response as Map);

        if (data['provider'] != 'cxtravel' ||
            data['client_order_id'] != reference ||
            data['order_id']?.toString() != current.orderId) {
          throw StateError('Readback identity could not be verified.');
        }

        return MobileOrderResult.fromResponse(data);
      },
    );

    ensureSession();

    return result;
  }

  Future<MobileOrderResult> createOrder({
    required MobilePackage package,
    required String firstName,
    required String lastName,
    required String phone,
    String? email,
    String? imei,
    String? simNumber,
    DateTime? activationDate,
  }) async {
    if (const {
      'movistar_api',
      'movistar',
      'activationsim',
    }.contains(package.provider.trim().toLowerCase())) {
      throw StateError('This provider requires its dedicated checkout flow.');
    }

    final sku = package.id.trim().toUpperCase();

    if (sku == KpnDailyPackage.supplierSku || KpnDailyPackage.isDailySku(sku)) {
      throw StateError('KPN daily packages require dedicated SIM top-up.');
    }

    if (const {
      'tsim',
      'pluscell',
      'balcell',
      'tiekom',
      'masorange',
      'mas_orange',
    }.contains(package.provider.trim().toLowerCase())) {
      throw StateError('Provider requires verified dedicated checkout.');
    }

    final isAdmin = package.provider.toLowerCase() == 'manual';
    if (isAdmin) {
      return _createLegacyManualOrder(
        package: package,
        firstName: firstName,
        lastName: lastName,
        phone: phone,
        imei: imei,
        simNumber: simNumber,
      );
    }

    final normalizedSim = _normalizedSimIdentifier(package, simNumber ?? '');
    final key = _checkoutKey(
      package: package,
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      email: email,
      imei: imei,
      simNumber: normalizedSim,
    );
    final isCxTravel = package.provider.trim().toLowerCase() == 'cxtravel';

    String? activeTime;

    if (isCxTravel && activationDate != null) {
      final today = DateTime.now();
      final selected = DateTime(
        activationDate.year,
        activationDate.month,
        activationDate.day,
      );

      final minimum = DateTime(today.year, today.month, today.day);

      if (selected.isBefore(minimum)) {
        throw ArgumentError('Activation date cannot be in the past.');
      }

      activeTime = selected.toIso8601String().substring(0, 10);
    }

    final sessionRevision = AuthState.instance.sessionRevision;
    String? persistentKey;
    String? checkoutRole;
    late final String clientOrderId;

    if (isCxTravel) {
      final profile = await _tokenStorage.readProfile();
      final userId = profile?['user_id']?.toString() ?? '';
      final role = profile?['role']?.toString() ?? '';
      checkoutRole = role;

      if (userId.isEmpty || role.isEmpty) {
        throw StateError('Authenticated checkout identity required.');
      }

      persistentKey = sha256
          .convert(utf8.encode(jsonEncode([userId, role, key])))
          .toString();

      if (!_activeCxTravelCheckouts.add(persistentKey)) {
        throw StateError('Checkout already in progress.');
      }
    }

    try {
      if (persistentKey != null) {
        final stored = await _tokenStorage.readCheckoutReference(persistentKey);

        if (stored != null) {
          final recovered = await _recoverCxTravelOrder(
            reference: stored,
            packageId: package.id,
            sessionRevision: sessionRevision,
          );

          if (recovered.isCompleted && recovered.hasReadyQr) {
            await _tokenStorage.deleteCheckoutReference(persistentKey);
            _checkoutClientOrderIds.remove(persistentKey);
          }

          return recovered;
        }

        if (stored == null) {
          await _verifyCxTravelOffer(package, checkoutRole!);

          if (package.activationDateRequired && activeTime == null) {
            throw StateError('Activation date is required.');
          }

          if (AuthState.instance.sessionRevision != sessionRevision) {
            throw StateError('Checkout session changed.');
          }
        }

        clientOrderId =
            stored ??
            _checkoutClientOrderIds.putIfAbsent(
              persistentKey,
              _newClientOrderId,
            );

        await _tokenStorage.saveCheckoutReference(persistentKey, clientOrderId);

        if (AuthState.instance.sessionRevision != sessionRevision) {
          throw StateError('Checkout session changed.');
        }
      } else {
        clientOrderId = _checkoutClientOrderIds.putIfAbsent(
          key,
          _newClientOrderId,
        );
      }

      final result = await _apiClient.post<MobileOrderResult>(
        '/api/v1/mobile/b2b/checkout/',
        data: {
          'category': package.packageType.isNotEmpty
              ? package.packageType
              : package.destinationKey,
          'package_id': package.id,
          if (package.provider.trim().toLowerCase() == 'cxtravel')
            'provider': 'cxtravel',
          if (isCxTravel && activeTime != null) 'active_time': activeTime,
          if (isCxTravel) 'expected_charge_amount': package.walletChargeAmount,
          if (isCxTravel)
            'expected_charge_currency': package.walletChargeCurrency,
          'quantity': 1,
          'customer_first_name': firstName.trim(),
          'customer_last_name': lastName.trim(),
          'customer_phone': phone.trim(),
          if (email != null && email.trim().isNotEmpty)
            'customer_email': email.trim(),
          'client_order_id': clientOrderId,
          if (normalizedSim.isNotEmpty) 'sim_iccid': normalizedSim,
        },
        parser: (response) => MobileOrderResult.fromResponse(response),
      );
      if (isCxTravel && AuthState.instance.sessionRevision != sessionRevision) {
        throw StateError('Checkout session changed.');
      }

      if (result.isCompleted && (!isCxTravel || result.hasReadyQr)) {
        if (persistentKey != null) {
          await _tokenStorage.deleteCheckoutReference(persistentKey);
          _checkoutClientOrderIds.remove(persistentKey);
        } else {
          _checkoutClientOrderIds.remove(key);
        }
      }
      return result;
    } finally {
      if (persistentKey != null) {
        _activeCxTravelCheckouts.remove(persistentKey);
      }
    }
  }

  String _checkoutKey({
    required MobilePackage package,
    required String firstName,
    required String lastName,
    required String phone,
    String? email,
    String? imei,
    String? simNumber,
  }) {
    return [
      package.provider.trim().toLowerCase(),
      package.id,
      package.packageType,
      firstName.trim().toLowerCase(),
      lastName.trim().toLowerCase(),
      phone.trim(),
      email?.trim().toLowerCase() ?? '',
      imei?.trim() ?? '',
      simNumber ?? '',
    ].join('|');
  }

  Future<MobileOrderResult> _createLegacyManualOrder({
    required MobilePackage package,
    required String firstName,
    required String lastName,
    required String phone,
    String? imei,
    String? simNumber,
  }) {
    return _apiClient.post<MobileOrderResult>(
      ApiEndpoints.manualRequest,
      data: {
        'package_id': package.id,
        'customer_name': '${firstName.trim()} ${lastName.trim()}'.trim(),
        'customer_first_name': firstName.trim(),
        'customer_last_name': lastName.trim(),
        'customer_phone': phone.trim(),
        if (imei != null && imei.trim().isNotEmpty) 'imei': imei.trim(),
        if (simNumber != null && simNumber.trim().isNotEmpty)
          'simNum': simNumber.replaceAll(RegExp(r'\D'), ''),
      },
      parser: (response) {
        final enriched = Map<String, dynamic>.from(response as Map);
        enriched.putIfAbsent('package_name', () => package.name);
        enriched.putIfAbsent('price', () => package.price);
        enriched.putIfAbsent('currency', () => package.currency);
        enriched.putIfAbsent('customer_first_name', () => firstName.trim());
        enriched.putIfAbsent('customer_last_name', () => lastName.trim());
        return MobileOrderResult.fromResponse(enriched);
      },
    );
  }

  String _normalizedSimIdentifier(MobilePackage package, String raw) {
    if (raw.trim().isEmpty) return '';
    if (package.provider.toLowerCase() == 'tgt' &&
        package.packageType.toLowerCase() == 'simcard') {
      return raw
          .replaceAll(RegExp(r'[\s-]'), '')
          .toUpperCase()
          .replaceAll(RegExp(r'[^0-9A-Z]'), '');
    }
    return raw.replaceAll(RegExp(r'\D'), '');
  }

  String _newClientOrderId() {
    final random = Random.secure();
    final suffix = List.generate(
      12,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    return 'mobile-${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }
}
