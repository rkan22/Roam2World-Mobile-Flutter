import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/storage/token_storage.dart';
import '../packages/package_catalog.dart';
import '../packages/llamaya_catalog.dart';
import 'llamaya_checkout_input.dart';
import 'llamaya_order_result.dart';
import 'llamaya_stock_repository.dart';

class LlamayaCheckoutRepository {
  LlamayaCheckoutRepository({ApiClient? apiClient, TokenStorage? tokenStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _tokenStorage = tokenStorage ?? TokenStorage();

  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  static final Set<String> _active = {};

  static const _base = '/api/v1/activationsim/sales';

  String _newReference() {
    final random = Random.secure();

    final suffix = List.generate(
      24,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();

    return 'llamaya-mobile-$suffix';
  }

  void _ensureSession(int revision) {
    if (AuthState.instance.sessionRevision != revision) {
      throw StateError('Checkout session changed.');
    }
  }

  Future<LlamayaOrderResult> checkout({
    required MobilePackage package,
    required LlamayaCheckoutInput input,
  }) async {
    final revision = AuthState.instance.sessionRevision;

    if (package.provider.toLowerCase() != 'activationsim' ||
        package.displayProvider.toLowerCase() != 'llamaya' ||
        package.id != input.productId ||
        !const {'esim', 'simcard'}.contains(package.packageType) ||
        input.physicalSim != (package.packageType == 'simcard')) {
      throw StateError('Invalid Llamaya package.');
    }

    final profile = await _tokenStorage.readProfile();

    _ensureSession(revision);

    final userId = profile?['user_id']?.toString() ?? '';

    final role = profile?['role']?.toString() ?? '';

    if (userId.isEmpty || !const {'reseller', 'dealer'}.contains(role)) {
      throw StateError('Authenticated partner required.');
    }

    final key = sha256
        .convert(
          utf8.encode(
            jsonEncode(['llamaya-initial-sale-v1', userId, role, package.id]),
          ),
        )
        .toString();

    if (!_active.add(key)) {
      throw StateError('Checkout already in progress.');
    }

    try {
      final existing = await _tokenStorage.readCheckoutReference(key);

      _ensureSession(revision);

      if (existing != null) {
        final result = await _recover(existing, revision);

        if (result.simType != (input.physicalSim ? 'sim' : 'esim')) {
          throw StateError('Recovered order requires reconciliation.');
        }

        if (result.isDelivered || result.isRefunded) {
          await _tokenStorage.deleteCheckoutReference(key);
        }

        return result;
      }

      if (!package.hasValidWalletCharge ||
          package.walletChargeAmount != input.expectedAmountUsd) {
        throw StateError('Invalid confirmed wallet charge.');
      }

      final data = input.toJson();

      final latest = await _apiClient.get<PackageCatalog>(
        '$_base/packages/',
        parser: (response) => LlamayaCatalog.fromResponse(response, role: role),
      );

      _ensureSession(revision);

      final matches = latest.packages
          .where((item) => item.id == package.id)
          .toList();

      if (matches.length != 1 ||
          matches.single.packageType != package.packageType ||
          matches.single.walletChargeAmount != input.expectedAmountUsd ||
          !matches.single.hasValidWalletCharge) {
        throw StateError('Package or price changed. Refresh the catalog.');
      }

      if (input.physicalSim) {
        final stock = await LlamayaStockRepository(
          apiClient: _apiClient,
        ).fetchAvailableStock();

        _ensureSession(revision);

        if (!stock.contains(input.iccid)) {
          throw StateError('Selected physical SIM is no longer available.');
        }
      }

      final reference = _newReference();

      data['client_reference'] = reference;

      await _tokenStorage.saveCheckoutReference(key, reference);

      _ensureSession(revision);

      final result = await _apiClient.post<LlamayaOrderResult>(
        '$_base/checkout/',
        data: data,
        parser: (response) => LlamayaOrderResult.fromResponse(
          response,
          expectedReference: reference,
        ),
      );

      _ensureSession(revision);

      if (result.simType != (input.physicalSim ? 'sim' : 'esim') ||
          double.tryParse(result.amountUsd) !=
              double.tryParse(input.expectedAmountUsd)) {
        throw StateError('Order receipt requires reconciliation.');
      }

      if (result.isDelivered || result.isRefunded) {
        await _tokenStorage.deleteCheckoutReference(key);
      }

      return result;
    } finally {
      _active.remove(key);
    }
  }

  Future<LlamayaOrderResult> _recover(String reference, int revision) async {
    _ensureSession(revision);

    final result = await _apiClient.get<LlamayaOrderResult>(
      '$_base/orders/$reference/',
      parser: (response) => LlamayaOrderResult.fromResponse(
        response,
        expectedReference: reference,
      ),
    );

    _ensureSession(revision);

    return result;
  }
}
