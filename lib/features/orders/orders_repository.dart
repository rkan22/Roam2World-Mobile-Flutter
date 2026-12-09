import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';
import 'package:pointycastle/digests/sha256.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/routing/app_role.dart';
import '../../core/storage/token_storage.dart';
import '../esims/esim_history_repository.dart';
import '../packages/package_catalog.dart';
import '../checkout/tsim_ota_repository.dart';
import '../checkout/llamaya_identity.dart';
import 'order_history.dart';
import 'order_result.dart';

class OrdersRepository {
  OrdersRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _tokenStorage = tokenStorage ?? TokenStorage();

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

  Future<MobileOrderResult> createOrder({
    required MobilePackage package,
    required String firstName,
    required String lastName,
    required String phone,
    String? email,
    String? imei,
    String? simNumber,
    int? clientId,
    String? customerPaymentMethod,
    String? customerPaymentNote,
    TsimOtaQuote? otaQuote,
    LlamayaIdentity? llamayaIdentity,
    String? activationDate,
  }) async {
    if (!package.canPurchase) {
      throw StateError('Package is not available for mobile checkout.');
    }
    if (package.provider.toLowerCase() == 'tiekom') {
      throw StateError('Use the dedicated MasOrange staged checkout.');
    }
    if (package.provider.toLowerCase() == 'cxtravel' &&
        package.packageType == 'simcard') {
      throw StateError('Use the dedicated physical SIM verification checkout.');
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

    final worldmove = package.provider.toLowerCase() == 'worldmove';
    final worldmoveEsim =
        worldmove && package.packageType.toLowerCase() == 'esim';
    final worldmovePhysical =
        worldmove && package.packageType.toLowerCase() == 'simcard';
    final dailyDays = package.worldmoveDailyDays;
    final cxtravel = package.provider.toLowerCase() == 'cxtravel';
    if (cxtravel) {
      final type = package.cxtravelActivationType;
      final date = DateTime.tryParse(activationDate ?? '');
      final today = DateTime.now().toIso8601String().substring(0, 10);
      if (!const [0, 1, 2, 3].contains(type) ||
          (type == 0 && (activationDate ?? '').isNotEmpty) ||
          (type != 0 && (date == null || date.toIso8601String().substring(0, 10) != activationDate || activationDate!.compareTo(today) < 0))) {
        throw StateError('Select a valid activation date for this package.');
      }
    }
    final tsim = package.provider.toLowerCase() == 'tsim';
    final llamaya =
        package.provider.toLowerCase() == 'activationsim' &&
        package.operatorKey == 'llamaya';
    if (package.provider.toLowerCase() == 'activationsim' && !llamaya) {
      throw StateError(
        'This activation product is not enabled for mobile checkout.',
      );
    }
    if (llamaya &&
        (llamayaIdentity == null ||
            package.currency != 'USD' ||
            !package.price.isFinite ||
            package.price <= 0)) {
      throw StateError('Verified USD price and customer identity required.');
    }
    final identityPayload = llamaya
        ? llamayaIdentity!.toPayload(physical: package.packageType == 'simcard')
        : null;
    final tsimPhysical = tsim && package.packageType == 'simcard';
    if (tsim &&
        (!const ['esim', 'simcard'].contains(package.packageType) ||
            !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(package.id) ||
            (!tsimPhysical && !isMobileVerifiedTsimEsimSku(package.id)))) {
      throw StateError(
        'TSIM physical or unverified SKU is not enabled for this checkout.',
      );
    }
    if ((worldmove || tsim || llamaya || cxtravel) &&
        (clientId == null ||
            clientId <= 0 ||
            !const [
              'cash',
              'bank_transfer',
              'credit_card',
            ].contains(customerPaymentMethod))) {
      throw StateError('Select a registered customer and payment method.');
    }
    final normalizedSim = _normalizedSimIdentifier(package, simNumber ?? '');
    if (worldmovePhysical && !RegExp(r'^\d{20}$').hasMatch(normalizedSim)) {
      throw StateError('Enter the complete 20-digit SIM number.');
    }
    if (tsimPhysical &&
        (otaQuote == null ||
            otaQuote.clientId != clientId ||
            otaQuote.sku != package.id ||
            otaQuote.iccid != normalizedSim ||
            package.currency != 'USD' ||
            (otaQuote.amount - package.price).abs() >= .005)) {
      throw StateError(
        'A matching server financial quote is required. Refresh the catalog if the price changed.',
      );
    }
    final key =
        _checkoutKey(
          package: package,
          firstName: firstName,
          lastName: lastName,
          phone: phone,
          email: email,
          imei: imei,
          simNumber: normalizedSim,
        ) +
        '|$clientId|$customerPaymentMethod';
    final clientOrderId = _checkoutClientOrderIds.putIfAbsent(
      key,
      _newClientOrderId,
    );

    String? cxScope;
    if (cxtravel) {
      final profile = await _tokenStorage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) throw StateError('Account unavailable.');
      cxScope = 'cxtravel-esim:$owner:$clientId:${package.id}';
      final previous = await _tokenStorage.readPendingActivation(cxScope);
      if (previous != null) throw StateError('Previous order $previous requires reconciliation. Check Orders.');
      await _tokenStorage.savePendingActivation(cxScope, clientOrderId);
    }
    String? activationScope;
    String? dailyScope;
    if (dailyDays != null) {
      final profile = await _tokenStorage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) {
        throw StateError('Authenticated account identity unavailable.');
      }
      final digest = SHA256Digest().process(Uint8List.fromList(utf8.encode(normalizedSim)));
      final lineHash = digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      dailyScope = 'kpn-daily-pending:v1:$owner:$lineHash';
      final previous = await _tokenStorage.readPendingActivation(dailyScope);
      if (previous != null) {
        final unlocked = await _apiClient.get<bool>(
          '/api/v1/mobile/worldmove/daily-status/',
          queryParameters: {'client_order_id': previous},
          parser: (response) {
            if (response is! Map) return false;
            final body = response['data'] is Map ? response['data'] as Map : response;
            return body['success'] == true && body['unlock_allowed'] == true &&
                const ['completed', 'cancelled'].contains(body['order_status']);
          },
        );
        if (unlocked) await _tokenStorage.clearPendingActivation(dailyScope);
        throw StateError('Previous daily order $previous. Check Orders before starting a new purchase.');
      }
      await _tokenStorage.savePendingActivation(dailyScope, clientOrderId);
    }
    if (llamaya) {
      final profile = await _tokenStorage.readProfile();
      final owner = profile?['id'] ?? profile?['user_id'];
      if (owner == null || owner.toString().isEmpty) {
        throw StateError('Authenticated account identity unavailable.');
      }
      activationScope = '$owner:$clientId:${package.id}';
      final previous = await _tokenStorage.readPendingActivation(
        activationScope,
      );
      if (previous != null) {
        // Only a read-only status check can release a previously attempted order.
        final terminal = await _apiClient.get<bool>(
          '/api/v1/activationsim/sales/orders/$previous/',
          parser: (response) =>
              response is Map &&
              const ['completed', 'refunded'].contains(response['status']),
        );
        if (terminal) {
          await _tokenStorage.clearPendingActivation(activationScope);
        }
        throw StateError(
          'Previous activation: $previous. Check Orders before a new purchase.',
        );
      }
      await _tokenStorage.savePendingActivation(activationScope, clientOrderId);
    }

    try {
      final result = await _apiClient.post<MobileOrderResult>(
        llamaya
            ? '/api/v1/activationsim/sales/checkout/'
            : tsimPhysical
            ? '/api/v1/tsim/physical-ota-pay/'
            : tsim
            ? '/api/v1/tsim/esim-checkout/'
            : worldmovePhysical
            ? ApiEndpoints.mobileWorldmoveTopup
            : worldmoveEsim
            ? ApiEndpoints.mobileWorldmoveOrders
            : '/api/v1/mobile/b2b/checkout/',
        data: cxtravel ? {
          'provider': 'cxtravel', 'category': 'cxtravel', 'package_id': package.id,
          'client_order_id': clientOrderId, 'client_id': clientId, 'qty': 1,
          if (package.cxtravelActivationType != 0) 'active_time': activationDate,
          'customer_payment_method': customerPaymentMethod,
          'customer_payment_note': customerPaymentNote ?? '',
        } : llamaya
            ? {
                'product_id': package.id,
                'client_reference': clientOrderId,
                'client_id': clientId,
                'customer': identityPayload,
                'total_periods': 1,
                'expected_amount_usd': package.price.toStringAsFixed(2),
                'customer_payment_method': customerPaymentMethod,
                'customer_payment_note': customerPaymentNote ?? '',
              }
            : tsim
            ? {
                if (tsimPhysical) 'inventory_id': otaQuote!.inventoryId,
                'channel_dataplan_id': package.id,
                'client_id': clientId,
                'client_order_id': clientOrderId,
                'customer_payment_method': customerPaymentMethod,
                'customer_payment_note': customerPaymentNote ?? '',
              }
            : {
                if (worldmove) ...{
                  'provider': 'worldmove',
                  'wmproductId': package.id,
                  'qty': 1,
                  if (worldmoveEsim) 'qrcodeType': 2,
                  if (worldmovePhysical) 'simNum': normalizedSim,
                  if (worldmovePhysical) 'day': dailyDays ?? 1,
                  if (dailyDays != null)
                    'quoted_charge_usd': package.dailyQuoteUsd!.toStringAsFixed(
                      2,
                    ),
                  'client_id': clientId,
                  'customer_payment_method': customerPaymentMethod,
                  'customer_payment_note': customerPaymentNote ?? '',
                } else
                  'category': package.packageType.isNotEmpty
                      ? package.packageType
                      : package.destinationKey,
                'package_id': package.id,
                'quantity': 1,
                'customer_first_name': firstName.trim(),
                'customer_last_name': lastName.trim(),
                'customer_phone': phone.trim(),
                if (email != null && email.trim().isNotEmpty)
                  'customer_email': email.trim(),
                'client_order_id': clientOrderId,
                if (normalizedSim.isNotEmpty) 'sim_iccid': normalizedSim,
              },
        parser: (response) {
          if (cxtravel) {
            final root = response as Map;
            final body = root['data'] is Map ? root['data'] as Map : root;
            if (body['code'] != 'CXTRAVEL_DELIVERED' || body['qr_ready'] != true) {
              throw StateError('CXTravel order is not confirmed delivered. Check Orders before retrying.');
            }
            return MobileOrderResult.fromResponse(response);
          }
          if (llamaya) {
            final body = response as Map;
            final status = body['status']?.toString();
            if (status != 'completed' && status != 'refunded') {
              throw StateError(
                'Activation outcome is pending. Check Orders before retrying.',
              );
            }
            final expiry = DateTime.tryParse(
              body['qr_expires_at']?.toString() ?? '',
            );
            final code = body['activation_code']?.toString() ?? '';
            final install =
                status == 'completed' &&
                package.packageType == 'esim' &&
                expiry != null &&
                expiry.isAfter(DateTime.now()) &&
                code.startsWith('LPA:');
            return MobileOrderResult.fromResponse({
              'order_id': body['order_id'] ?? '',
              'order_number': body['public_reference'] ?? body['order_number'],
              'order_status': status,
              'package_name': package.name,
              'total_amount': body['amount'],
              'currency': body['currency'],
              'esim_id': body['esim_id'],
              'mobile_number': body['mobile_number'],
              'iccid': body['iccid'],
              'qr_expires_at': body['qr_expires_at'],
              'activation_code': install ? code : null,
              'install_available': install,
            });
          }
          if (tsim) {
            final body = response as Map;
            final id = body['financial_order_id'];
            if (body['success'] != true ||
                (int.tryParse('$id') ?? 0) <= 0 ||
                body['do_not_retry'] == true) {
              throw StateError(
                'TSIM order outcome requires review. Check Orders before retrying.',
              );
            }
            return MobileOrderResult.fromResponse({
              'order_id': id,
              'order_status': 'processing',
              'package_name': package.name,
            });
          }
          final result = MobileOrderResult.fromResponse(response);
          if (worldmove) {
            final root = response as Map;
            final body = root['data'] is Map ? root['data'] as Map : root;
            if ((body['success'] ?? root['success']) != true ||
                result.orderId.isEmpty ||
                body['manual_review_required'] == true ||
                body['do_not_retry'] == true ||
                body['order_reconciliation_required'] == true ||
                (dailyDays != null && body['order_status'] != 'completed')) {
              throw StateError(
                'Order outcome requires review. Check Orders before retrying.',
              );
            }
          }
          return result;
        },
      );
      if (cxScope != null) await _tokenStorage.clearPendingActivation(cxScope);
      if (activationScope != null) {
        await _tokenStorage.clearPendingActivation(activationScope);
      }
      if (dailyScope != null && result.status == 'completed') {
        await _tokenStorage.clearPendingActivation(dailyScope);
      }
      // Daily acceptance is not completion: retain the same reference for review.
      if (dailyDays == null || result.status == 'completed') {
        _checkoutClientOrderIds.remove(key);
      }
      return result;
    } catch (_) {
      rethrow;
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
      package.provider,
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
