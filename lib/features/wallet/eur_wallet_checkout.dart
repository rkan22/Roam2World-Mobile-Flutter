import 'dart:convert';

import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';
import '../../core/api/api_exception.dart';
import '../../core/config/app_environment.dart';
import '../../core/storage/token_storage.dart';
import 'wallet_repository.dart';

enum WalletGateway { revolut, stripe }

int parseEurTopUpCents(String value) {
  final text = value.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,5}(\.\d{1,2})?$').hasMatch(text)) {
    throw const FormatException('Enter a valid EUR amount with at most two decimal places.');
  }
  final pieces = text.split('.');
  final cents = int.parse(pieces.first) * 100 +
      (pieces.length == 2 ? int.parse(pieces.last.padRight(2, '0')) : 0);
  if (cents < 1 || cents > 1000000) {
    throw const FormatException('Enter an amount between €0.01 and €10,000.00.');
  }
  return cents;
}

String formatEurTopUpCents(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

Map<String, dynamic> _payload(dynamic response) {
  if (response is! Map || response['success'] == false) {
    throw const FormatException('Payment response was not confirmed.');
  }
  final data = response['data'] ?? response;
  if (data is! Map) throw const FormatException('Invalid payment response.');
  return Map<String, dynamic>.from(data);
}

Uri trustedCheckoutUrl(WalletGateway gateway, String value) {
  final uri = Uri.tryParse(value);
  final hosts = gateway == WalletGateway.revolut
      ? const ['checkout.revolut.com', 'sandbox-checkout.revolut.com']
      : const ['checkout.stripe.com'];
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
      uri.port != 443 || !hosts.contains(uri.host) || uri.path.isEmpty || uri.path == '/') {
    throw const FormatException('Unrecognized payment checkout address.');
  }
  return uri;
}

class EurWalletCheckout {
  const EurWalletCheckout({
    required this.gateway, required this.paymentId, required this.reference,
    required this.cents, required this.url,
  });

  final WalletGateway gateway;
  final int paymentId;
  final String reference;
  final int cents;
  final Uri url;

  factory EurWalletCheckout.fromResponse(WalletGateway gateway, int cents, dynamic response) {
    final data = _payload(response);
    final id = int.tryParse('${data['payment_id']}');
    final ref = (data[gateway == WalletGateway.revolut ? 'order_id' : 'session_id'] ?? '').toString();
    if (data['currency'] != 'EUR' || id == null || id <= 0 || ref.isEmpty ||
        (gateway == WalletGateway.stripe && !ref.startsWith('cs_')) ||
        parseEurTopUpCents('${data['amount']}') != cents) {
      throw const FormatException('Payment identity or EUR amount did not match.');
    }
    return EurWalletCheckout(gateway: gateway, paymentId: id, reference: ref,
      cents: cents, url: trustedCheckoutUrl(gateway, '${data['checkout_url']}'));
  }

  Map<String, dynamic> toJson() => {
    'gateway': gateway.name, 'payment_id': paymentId,
    'currency': 'EUR', 'amount': formatEurTopUpCents(cents),
    'checkout_url': url.toString(),
    (gateway == WalletGateway.revolut ? 'order_id' : 'session_id'): reference,
  };

  factory EurWalletCheckout.fromStored(String raw) {
    final data = _payload(jsonDecode(raw));
    final gateway = WalletGateway.values.byName('${data['gateway']}');
    return EurWalletCheckout.fromResponse(gateway, parseEurTopUpCents('${data['amount']}'), data);
  }
}

enum EurWalletPaymentState { pending, completed, terminalFailure }

EurWalletPaymentState parseEurWalletPaymentState(
  EurWalletCheckout checkout, dynamic response,
) {
  final data = _payload(response);
  if ('${data['payment_id']}' != '${checkout.paymentId}' || data['currency'] != 'EUR') {
    throw const FormatException('Payment verification identity did not match.');
  }
  final state = (data['status'] ?? data['local_status'] ?? '').toString().toLowerCase();
  if (state == 'completed' && data['finance_review_required'] != true) {
    final reportedAmount = data['amount'] ?? data['amount_total'];
    if (reportedAmount != null &&
        parseEurTopUpCents('$reportedAmount') != checkout.cents) {
      throw const FormatException('Verified payment amount did not match.');
    }
    return EurWalletPaymentState.completed;
  }
  if (const ['failed', 'cancelled', 'canceled', 'expired'].contains(state)) {
    return EurWalletPaymentState.terminalFailure;
  }
  return EurWalletPaymentState.pending;
}

class EurWalletCheckoutRepository {
  EurWalletCheckoutRepository({ApiClient? apiClient, TokenStorage? tokenStorage,
    WalletRepository? walletRepository})
      : _api = apiClient ?? ApiClient(),
        _storage = tokenStorage ?? TokenStorage(),
        _wallet = walletRepository ?? WalletRepository();

  final ApiClient _api;
  final TokenStorage _storage;
  final WalletRepository _wallet;
  bool _creating = false;

  Future<String> _scope() async {
    final profile = await _storage.readProfile();
    final id = profile?['user_id']?.toString() ?? '';
    if (profile?['role'] != 'reseller' || id.isEmpty) {
      throw StateError('Reseller login required.');
    }
    return Uri.encodeComponent('${AppEnvironment.apiBaseUrl}:$id');
  }

  Future<EurWalletCheckout?> pending() async {
    final raw = await _storage.readPendingWalletCheckout(await _scope());
    return raw == null ? null : EurWalletCheckout.fromStored(raw);
  }

  Future<EurWalletCheckout> create(WalletGateway gateway, int cents) async {
    if (_creating) throw StateError('Checkout is already being created.');
    _creating = true;
    try {
      if (cents < 1 || cents > 1000000) throw const FormatException('Invalid EUR amount.');
      final scope = await _scope();
      if (await _storage.readPendingWalletCheckout(scope) != null) {
        throw StateError('Check your existing payment first.');
      }
      final wallet = await _wallet.fetchSmartWalletStatus();
      if (wallet.role != 'reseller' || wallet.currency != 'EUR' || await _scope() != scope) {
        throw StateError('An active reseller EUR wallet is required.');
      }
      final amount = formatEurTopUpCents(cents);
      parseEurTopUpCents(amount);
      final result = await _api.post<EurWalletCheckout>(
        gateway == WalletGateway.revolut
            ? ApiEndpoints.eurRevolutWalletCheckout
            : ApiEndpoints.eurStripeWalletCheckout,
        data: {'amount': amount, 'currency': 'EUR'},
        parser: (response) => EurWalletCheckout.fromResponse(gateway, cents, response),
      );
      // Save before opening the external checkout; a new session is never
      // created automatically when the user returns or the app restarts.
      await _storage.savePendingWalletCheckout(scope, jsonEncode(result.toJson()));
      if (await _scope() != scope) throw StateError('Account changed.');
      return result;
    } finally {
      _creating = false;
    }
  }

  Future<EurWalletPaymentState> verify(EurWalletCheckout checkout) async {
    final scope = await _scope();
    final stored = await _storage.readPendingWalletCheckout(scope);
    if (stored == null) throw StateError('No pending checkout.');
    final saved = EurWalletCheckout.fromStored(stored);
    if (saved.paymentId != checkout.paymentId || saved.gateway != checkout.gateway ||
        saved.reference != checkout.reference || saved.cents != checkout.cents) {
      throw StateError('Checkout does not match this account.');
    }
    EurWalletPaymentState result;
    try {
      result = await _api.post<EurWalletPaymentState>(
      checkout.gateway == WalletGateway.revolut
          ? ApiEndpoints.eurRevolutWalletVerify
          : ApiEndpoints.eurStripeWalletVerify,
      data: checkout.gateway == WalletGateway.revolut
          ? {'payment_id': checkout.paymentId, 'order_id': checkout.reference}
          : {'session_id': checkout.reference, 'type': 'balance_topup'},
      parser: (response) => parseEurWalletPaymentState(checkout, response),
      );
    } on ApiException {
      if (checkout.gateway != WalletGateway.stripe) rethrow;
      // The verify endpoint can reject uncaptured sessions. Read the
      // authenticated local status; this never starts another charge.
      result = await _api.get<EurWalletPaymentState>(
        ApiEndpoints.eurStripeWalletStatus,
        queryParameters: {'session_id': checkout.reference},
        parser: (response) => parseEurWalletPaymentState(checkout, response),
      );
    }
    if (result != EurWalletPaymentState.pending) {
      await _storage.clearPendingWalletCheckout(scope);
      _wallet.invalidateCache();
    }
    return result;
  }
}
