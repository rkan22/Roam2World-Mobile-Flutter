import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/auth/auth_state.dart';

import '../llamaya_line.dart';
import '../llamaya_line_matcher.dart';
import '../llamaya_lines_repository.dart';
import 'llamaya_usage_card.dart';

class LlamayaOwnedUsage extends StatefulWidget {
  const LlamayaOwnedUsage({
    super.key,
    required this.esimId,
    required this.iccid,
  });

  final String esimId;
  final String iccid;

  @override
  State<LlamayaOwnedUsage> createState() => _LlamayaOwnedUsageState();
}

class _LlamayaOwnedUsageState extends State<LlamayaOwnedUsage> {
  final _repository = LlamayaLinesRepository();

  late Future<LlamayaLine?> _line;

  @override
  void initState() {
    super.initState();
    _line = _findLine();
  }

  Future<LlamayaLine?> _findLine() async {
    final esimId = widget.esimId;
    final iccid = widget.iccid;

    if (esimId.isEmpty || iccid.isEmpty) {
      return null;
    }

    final lines = <LlamayaLine>[];

    for (int page = 1; page <= 20; page++) {
      final result = await _repository.fetchLines(page: page, limit: 100);

      lines.addAll(result.lines);

      if (!result.hasMore) {
        return LlamayaLineMatcher.find(
          lines: lines,
          esimId: esimId,
          iccid: iccid,
        );
      }
    }

    throw StateError('Line lookup limit reached.');
  }

  bool _qrLoading = false;

  Future<void> _showOriginalQr(LlamayaLine line) async {
    if (_qrLoading || !line.canReadQr) return;

    final revision = AuthState.instance.sessionRevision;

    setState(() => _qrLoading = true);

    try {
      final code = await _repository.fetchInstallationQr(line);

      if (!mounted || AuthState.instance.sessionRevision != revision) {
        return;
      }

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Installation QR'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                  data: code,
                  version: QrVersions.auto,
                  size: 220,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Original activation QR. '
                'Current installation validity is not confirmed.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (!mounted || AuthState.instance.sessionRevision != revision) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Original installation QR unavailable.')),
      );
    } finally {
      if (mounted) setState(() => _qrLoading = false);
    }
  }

  void _reload() {
    setState(() {
      _line = _findLine();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LlamayaLine?>(
      future: _line,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Column(
                children: [
                  LinearProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Checking Llamaya line...'),
                ],
              ),
            ),
          );
        }

        final line = snapshot.data;

        if (snapshot.hasError || line == null) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Usage temporarily unavailable'),
              subtitle: const Text(
                'A verified Llamaya line could not be matched.',
              ),
              trailing: IconButton(
                onPressed: _reload,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          );
        }

        return Column(
          children: [
            LlamayaUsageCard(
              key: ValueKey(line.reference),
              line: line,
              repository: _repository,
            ),
            if (line.canReadQr) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.qr_code_rounded,
                    color: Color(0xFF03A9F4),
                  ),
                  title: const Text('Installation QR'),
                  subtitle: const Text('View original activation QR'),
                  trailing: _qrLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: _qrLoading ? null : () => _showOriginalQr(line),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
