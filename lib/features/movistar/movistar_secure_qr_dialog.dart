import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/auth/auth_state.dart';

class MovistarSecureQrDialog extends StatelessWidget {
  const MovistarSecureQrDialog({
    super.key,
    required this.code,
    required this.sessionRevision,
  });

  final String code;
  final int sessionRevision;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthState.instance,
      builder: (context, child) {
        final valid =
            AuthState.instance.sessionRevision == sessionRevision &&
            AuthState.instance.isAuthenticated;

        return AlertDialog(
          title: const Text('Movistar eSIM'),
          content: valid
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Scan to install your eSIM'),
                    const SizedBox(height: 16),
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(10),
                      child: SizedBox(
                        width: 220,
                        height: 220,
                        child: QrImageView(
                          data: code,
                          size: 220,
                          version: QrVersions.auto,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Keep this installation QR private.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                )
              : const Text('Session expired. Sign in again.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}
