import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../orders/order_result.dart';

class LlamayaResultScreen extends StatefulWidget {
  const LlamayaResultScreen({super.key, required this.result});
  final MobileOrderResult result;
  @override
  State<LlamayaResultScreen> createState() => _LlamayaResultScreenState();
}

class _LlamayaResultScreenState extends State<LlamayaResultScreen> {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final complete = result.status == 'completed';
    final code = result.activationCode;
    final expiry = result.qrExpiresAt;
    final showQr =
        complete &&
        result.installAvailable &&
        code != null &&
        code.startsWith('LPA:') &&
        expiry != null &&
        expiry.isAfter(DateTime.now());
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activation result'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(
            complete ? Icons.check_circle_outline : Icons.info_outline,
            size: 56,
          ),
          const SizedBox(height: 16),
          Text(
            complete ? 'Activation completed' : 'Order refunded',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          Text(result.packageName),
          Text('Order: ${result.orderNumber}'),
          if (result.mobileNumber?.isNotEmpty == true)
            Text('Mobile number: ${result.mobileNumber}'),
          if (result.iccid?.isNotEmpty == true) Text('ICCID: ${result.iccid}'),
          if (complete) Text('Wallet charge: ${result.formattedTotal}'),
          const SizedBox(height: 20),
          if (showQr) ...[
            Center(
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: code, size: 220),
              ),
            ),
            Text('Install before ${expiry.toLocal()}'),
            const Text('Installation QR expiry is not package expiry.'),
          ] else if (complete && result.installAvailable)
            const Text('Installation QR expired. Contact support.'),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => context.go('/orders'),
            child: const Text('View orders'),
          ),
        ],
      ),
    );
  }
}
