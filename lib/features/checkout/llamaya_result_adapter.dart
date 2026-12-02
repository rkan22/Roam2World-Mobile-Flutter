import '../orders/order_result.dart';
import 'llamaya_order_result.dart';

class LlamayaResultAdapter {
  static MobileOrderResult convert(
    LlamayaOrderResult result, {
    required String packageName,
  }) {
    final amount = double.tryParse(result.amountUsd);

    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        result.orderId.isEmpty) {
      throw StateError('Invalid Llamaya order receipt.');
    }

    final ready = result.hasReadyQr;

    final status = result.isRefunded
        ? 'refunded'
        : result.isDelivered
        ? 'completed'
        : 'processing';

    return MobileOrderResult(
      orderId: result.orderId,
      orderNumber: result.orderNumber,
      status: status,
      packageName: packageName,
      totalAmount: amount,
      currency: 'USD',
      customerName: '',
      esimId: result.esimId,
      activationCode: ready ? result.activationCode : null,
      qrReady: ready,
      installAvailable: false,
    );
  }
}
