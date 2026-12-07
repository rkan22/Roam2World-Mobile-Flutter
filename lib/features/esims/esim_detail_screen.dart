import 'dart:ui' as ui;
import 'dart:math';
import '../../core/storage/token_storage.dart';

import 'package:flutter/material.dart';

import '../../shared/widgets/r2w_toast.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/content_state.dart';
import 'esim_catalog.dart';
import 'euicc_profile_manager_screen.dart';
import 'esims_repository.dart';
import 'lpa_install_screen.dart';
import 'widgets/esim_display_helpers.dart';

class EsimDetailScreen extends StatefulWidget {
  const EsimDetailScreen({super.key, required this.initialEsim});

  final MobileEsim initialEsim;

  @override
  State<EsimDetailScreen> createState() => _EsimDetailScreenState();
}

class _EsimDetailScreenState extends State<EsimDetailScreen> {
  final _repository = EsimsRepository();
  late MobileEsim _esim;
  bool _loading = true;
  bool _operating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _esim = widget.initialEsim;
    _load();
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/esims');
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _repository.fetchEsimDetail(widget.initialEsim.id);
      if (mounted) setState(() => _esim = result);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'eSIM details could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copy(String value, String label) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    R2WToast.info(context, '$label copied.');
  }

  Future<void> _shareQr() async {
    final qrData = _esim.qrCode.isNotEmpty
        ? _esim.qrCode
        : _esim.activationCode;
    if (qrData.isEmpty) return;

    try {
      final painter = QrPainter(
        data: qrData,
        version: QrVersions.auto,
        gapless: true,
      );
      final imageData = await painter.toImageData(
        1024,
        format: ui.ImageByteFormat.png,
      );
      if (imageData == null || !mounted) {
        throw StateError('QR image could not be created.');
      }

      final renderBox = context.findRenderObject() as RenderBox?;
      final origin = renderBox == null
          ? null
          : renderBox.localToGlobal(Offset.zero) & renderBox.size;

      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              imageData.buffer.asUint8List(),
              mimeType: 'image/png',
              name: 'roam2world-esim-qr.png',
            ),
          ],
          subject: 'Roam2World eSIM installation',
          text: 'Scan this QR code to install the customer eSIM.',
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      R2WToast.error(context, 'QR code could not be shared.');
    }
  }

  Future<void> _openLpa() async {
    if (!_esim.hasQr) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => LpaInstallScreen(esim: _esim)));
  }

  Future<void> _openProfileManager() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EuiccProfileManagerScreen()),
    );
  }

  Future<void> _refreshProviderData({required bool live}) async {
    if (_operating) return;
    setState(() => _operating = true);
    try {
      final data = await _repository.fetchOwnedUsage(_esim, live: live);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(live ? 'Verified provider usage' : 'Stored usage',
                    style: Theme.of(context).textTheme.titleLarge),
                if (data['usage_stale'] == true)
                  const Text('This reading may be out of date.'),
                if (data['has_usage_snapshot'] == false)
                  const Text('No usage snapshot available.')
                else ...[
                  for (final field in const [('Total', 'total_gb'), ('Used', 'used_gb'), ('Remaining', 'remaining_gb'), ('High-speed remaining', 'high_speed_remaining_gb')])
                    ListTile(
                      title: Text(field.$1),
                      trailing: Text(_usageValue(data[field.$2])),
                    ),
                ],
                if ((data['checked_at'] ?? data['provider_usage_checked_at']) != null)
                  Text('Checked: ${data['checked_at'] ?? data['provider_usage_checked_at']}'),
                if (!live) const Text('Stored information, not a live reading.'),
              ],
            ),
          ),
        ),
      );
      if (mounted && live) await _load();
    } on ApiException catch (error) {
      if (mounted) R2WToast.error(context, error.message);
    } catch (_) {
      if (mounted) R2WToast.error(context, 'No verified usage is available.');
    } finally {
      if (mounted) setState(() => _operating = false);
    }
  }

  Future<void> _showOwnedPlanQuotes() async {
    if (_operating) return;
    setState(() => _operating = true);
    try {
      final line = _esim;
      final isPluscell = line.isExplicitEsim && line.providerKey.toLowerCase() == 'tsim';
      final scope = isPluscell ? 'pluscell_renewal_${line.id}' : 'worldmove_daily_${line.id}';
      final storage = TokenStorage();
      final canCheckout = isPluscell || (line.isPhysical && line.providerKey.toLowerCase() == 'worldmove');
      if (canCheckout) {
        final pending = await storage.readPendingActivation(scope);
        if (!mounted) return;
        if (pending != null && pending.isNotEmpty) {
          if (isPluscell) {
            await _checkPendingRenewal(storage, scope, pending);
          } else {
            await _checkPendingTopup(storage, scope, pending);
          }
          return;
        }
      }
      final options = await _repository.fetchOwnedPlanQuotes(line);
      if (!mounted) return;
      final selected = await showModalBottomSheet<OwnedPlanQuote>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .7,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                Text(line.isPhysical ? 'Top-up packages' : 'Renewal packages',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text('ICCID: ${line.iccid}'),
                Text(canCheckout ? 'Select a server-approved package.' : 'Server quoted prices. Paid renewal is not enabled in this app.'),
                if (options.isEmpty)
                  const ListTile(title: Text('No verified price available.')),
                for (final quote in options)
                  ListTile(
                    enabled: canCheckout && quote.released,
                    onTap: canCheckout && quote.released ? () => Navigator.pop(context, quote) : null,
                    title: Text(esimDisplayPackageName(quote.name)),
                    subtitle: Text([
                      if (quote.days != null) '${quote.days} days',
                      quote.released ? 'Server approved' : 'Not released',
                    ].join(' · ')),
                    trailing: Text('USD ${quote.usdPrice!.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      final payment = await _confirmTopup(line, selected);
      if (payment == null || !mounted) return;
      final prefix = isPluscell ? 'tsim' : 'wm';
      final reference = '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 30)}';
      if (await storage.readPendingActivation(scope) != null) {
        throw StateError('A prior top-up is pending.');
      }
      await storage.savePendingActivation(scope, reference);
      if (!mounted) return;
      try {
        if (isPluscell) {
          await _repository.submitOwnedPluscellRenewal(
            line, selected, reference: reference, payment: payment);
        } else {
          await _repository.submitOwnedWorldmoveTopup(line, selected, reference: reference, payment: payment);
        }
      } catch (_) {
        // A transport or supplier error does not prove the order was unsent.
        // Keep the reference and check only the authoritative status endpoint.
      }
      if (mounted) {
        if (isPluscell) {
          await _checkPendingRenewal(storage, scope, reference);
        } else {
          await _checkPendingTopup(storage, scope, reference);
        }
      }
    } on ApiException catch (error) {
      if (mounted) R2WToast.error(context, error.message);
    } catch (_) {
      if (mounted) R2WToast.error(context, 'No verified quote is available.');
    } finally {
      if (mounted) setState(() => _operating = false);
    }
  }

  Future<String?> _confirmTopup(MobileEsim line, OwnedPlanQuote quote) {
    String payment = 'cash';
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(line.isPhysical ? 'Confirm SIM top-up' : 'Confirm eSIM renewal'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(esimDisplayPackageName(quote.name)),
                Text('ICCID: ${line.iccid}'),
                Text('Wallet debit: USD ${quote.usdPrice!.toStringAsFixed(2)}'),
                const SizedBox(height: 12),
                const Text('Customer payment method'),
                DropdownButton<String>(
                  value: payment,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
                    DropdownMenuItem(value: 'credit_card', child: Text('Credit card')),
                  ],
                  onChanged: (value) {
                    if (value != null) update(() => payment = value);
                  },
                ),
                const Text('This submits one paid order. A pending result must be reconciled before another purchase.'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, payment), child: const Text('Confirm and pay')),
          ],
        ),
      ),
    );
  }

  Future<void> _checkPendingRenewal(
    TokenStorage storage, String scope, String reference,
  ) async {
    try {
      final status = await _repository.fetchPluscellRenewalStatus(reference);
      if (status['unlock_allowed'] == true && status['status'] == 'completed') {
        await storage.clearPendingActivation(scope);
        if (!mounted) return;
        R2WToast.success(context, 'Renewal completed.');
        await _load();
        return;
      }
    } catch (_) {
      // Missing status does not prove a purchase was unsent.
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Renewal status pending'),
        content: Text('Do not submit another renewal. Check Orders or contact support with reference: $reference. Reopen Renewal packages to check the status again.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _checkPendingTopup(TokenStorage storage, String scope, String reference) async {
    try {
      final status = await _repository.fetchWorldmoveTopupStatus(reference);
      if (status['unlock_allowed'] == true) {
        await storage.clearPendingActivation(scope);
        if (!mounted) return;
        if (status['order_status'] == 'completed') {
          R2WToast.success(context, 'Top-up completed.');
        } else {
          R2WToast.info(context, 'Previous top-up was reconciled.');
        }
        await _load();
        return;
      }
    } catch (_) {
      // Missing or unreachable status is not evidence of safe cancellation.
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Top-up status pending'),
        content: Text('Do not submit another top-up. Check the order status again or contact support with reference: $reference'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  String _usageValue(dynamic value) {
    final number = double.tryParse('$value');
    return number != null && number.isFinite && number >= 0
        ? '${number.toStringAsFixed(2)} GB' : 'Not available';
  }

  String _date(DateTime? value) {
    if (value == null) return 'Not available';
    final local = value.toLocal();
    return '${local.day.toString().padLeft(2, '0')}.${local.month.toString().padLeft(2, '0')}.${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = _esim.hasQr ? AppColors.success : AppColors.warning;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Row(
                children: [
                  IconButton.filledTonal(
                    onPressed: _goBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: B2BSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _esim.isPhysical ? 'SIM details' : 'eSIM details',
                          style: theme.textTheme.headlineMedium,
                        ),
                        const SizedBox(height: B2BSpacing.xxs),
                        Text(
                          _esim.isPhysical ? 'Physical SIM information' : 'Customer provisioning and installation',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: B2BSpacing.lg),
              if (_loading)
                const ContentLoadingState(label: 'Loading eSIM details...')
              else if (_error != null)
                ContentErrorState(message: _error!, onRetry: _load)
              else ...[
                Container(
                  padding: const EdgeInsets.all(B2BSpacing.xl),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(B2BRadius.xl),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                    boxShadow: theme.brightness == Brightness.light
                        ? B2BShadows.card
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(B2BRadius.md),
                            ),
                            child: const Icon(
                              Icons.sim_card_rounded,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: B2BSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  esimDisplayPackageName(_esim.packageName),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: B2BSpacing.xxs),
                                Text(
                                  _esim.customerName.isEmpty
                                      ? 'Customer not assigned'
                                      : _esim.customerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: B2BSpacing.sm),
                          _StatusBadge(
                            status: _esim.hasQr ? 'Ready' : _esim.status,
                            color: statusColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: B2BSpacing.lg),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(B2BSpacing.md),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(B2BRadius.md),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _esim.hasQr
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.hourglass_top_rounded,
                              color: statusColor,
                            ),
                            const SizedBox(width: B2BSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _esim.hasQr
                                        ? 'Ready to install'
                                        : 'Provisioning in progress',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _esim.hasQr
                                        ? 'Activation data is available for this line.'
                                        : 'Activation data will appear after provisioning finishes.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: B2BSpacing.lg),
                if (!_esim.isPhysical && _esim.lineType != 'unknown') ...[
                Text('Installation', style: theme.textTheme.titleLarge),
                const SizedBox(height: B2BSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(B2BSpacing.lg),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(B2BRadius.xl),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _esim.hasQr
                                  ? 'Installation QR'
                                  : 'Installation pending',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          _StatusBadge(
                            status: _esim.hasQr ? 'QR READY' : 'PENDING',
                            color: statusColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: B2BSpacing.lg),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(B2BRadius.lg),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: _esim.hasQr
                            ? QrImageView(
                                data: _esim.qrCode.isNotEmpty
                                    ? _esim.qrCode
                                    : _esim.activationCode,
                                size: 184,
                              )
                            : const SizedBox(
                                height: 184,
                                child: Center(
                                  child: Icon(
                                    Icons.hourglass_top_rounded,
                                    size: 58,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                      ),
                      if (_esim.hasQr) ...[
                        const SizedBox(height: B2BSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _copy(
                                  _esim.qrCode.isNotEmpty
                                      ? _esim.qrCode
                                      : _esim.activationCode,
                                  'QR data',
                                ),
                                icon: const Icon(Icons.copy_rounded),
                                label: const Text('Copy data'),
                              ),
                            ),
                            const SizedBox(width: B2BSpacing.sm),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _shareQr,
                                icon: const Icon(Icons.ios_share_rounded),
                                label: const Text('Share QR'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: B2BSpacing.lg),
                ],
                _InfoCard(
                  esim: _esim,
                  expiryLabel: _date(_esim.expiresAt),
                  onCopyIccid: () => _copy(_esim.iccid, 'ICCID'),
                ),
                const SizedBox(height: B2BSpacing.lg),
                Text('Actions', style: theme.textTheme.titleLarge),
                const SizedBox(height: B2BSpacing.sm),
                if (_esim.capabilities['usage'] == true)
                  _ActionButton(
                    onPressed: _operating ? null : () => _refreshProviderData(live: false),
                    icon: Icons.history_rounded,
                    label: 'Stored usage',
                    filled: false,
                    loading: _operating,
                  ),
                if (_esim.capabilities['live_usage_request'] is Map) ...[
                  const SizedBox(height: B2BSpacing.sm),
                  _ActionButton(
                    onPressed: _operating ? null : () => _refreshProviderData(live: true),
                    icon: Icons.sync_rounded,
                    label: 'Check live usage',
                    filled: false,
                    loading: _operating,
                  ),
                ],
                if (_esim.capabilities['renewal_options_request'] is Map ||
                    _esim.capabilities['topup_options_request'] is Map) ...[
                  const SizedBox(height: B2BSpacing.sm),
                  _ActionButton(
                    onPressed: _operating ? null : _showOwnedPlanQuotes,
                    icon: Icons.add_card_rounded,
                    label: _esim.isPhysical ? 'Top-up packages' : 'Renewal packages',
                    filled: false,
                    loading: _operating,
                  ),
                ],
                if (_esim.hasQr) ...[
                  const SizedBox(height: B2BSpacing.sm),
                  _ActionButton(
                    onPressed: _openLpa,
                    icon: Icons.install_mobile_rounded,
                    label: 'Install on device',
                    filled: true,
                  ),
                ],
                const SizedBox(height: B2BSpacing.sm),
                _ActionButton(
                  onPressed: _openProfileManager,
                  icon: Icons.sim_card_rounded,
                  label: 'Manage eUICC profiles',
                  filled: false,
                ),
                if (_esim.hasQr && _esim.activationCode.isNotEmpty) ...[
                  const SizedBox(height: B2BSpacing.sm),
                  _ActionButton(
                    onPressed: () =>
                        _copy(_esim.activationCode, 'Activation details'),
                    icon: Icons.copy_rounded,
                    label: 'Copy activation details',
                    filled: false,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    required this.filled,
    this.loading = false,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final bool filled;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final iconWidget = loading
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon);
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: filled
          ? FilledButton.icon(
              onPressed: onPressed,
              icon: iconWidget,
              label: Text(label),
            )
          : OutlinedButton.icon(
              onPressed: onPressed,
              icon: iconWidget,
              label: Text(label),
            ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status, required this.color});

  final String status;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(B2BRadius.pill),
    ),
    child: Text(
      status,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w900),
    ),
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.esim,
    required this.expiryLabel,
    required this.onCopyIccid,
  });

  final MobileEsim esim;
  final String expiryLabel;
  final VoidCallback onCopyIccid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(B2BSpacing.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(B2BRadius.xl),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Provisioning details',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: B2BSpacing.sm),
          _InfoRow(
            label: 'Customer',
            value: esim.customerName.isEmpty
                ? 'Not assigned'
                : esim.customerName,
          ),
          _InfoRow(
            label: 'ICCID',
            value: esim.iccid.isEmpty ? 'Pending' : esim.iccid,
            icon: esim.iccid.isEmpty ? null : Icons.copy_rounded,
            onTap: esim.iccid.isEmpty ? null : onCopyIccid,
          ),
          _InfoRow(
            label: 'Install status',
            value: esimDisplayStatus(esim.installStatus),
          ),
          _InfoRow(label: 'Expires', value: expiryLabel, last: true),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.last = false,
    this.icon,
    this.onTap,
  });

  final String label;
  final String value;
  final bool last;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(B2BRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 8),
              Icon(icon, size: 18, color: AppColors.primary),
            ],
          ],
        ),
      ),
    ),
  );
}
