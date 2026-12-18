import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Uses the actual wallet currency; display-currency selection is independent.
class BalanceAlertCard extends StatelessWidget {
  const BalanceAlertCard({
    super.key,
    required this.balance,
    required this.currency,
    required this.isDealer,
    required this.onAction,
    required this.onDismiss,
    this.hideBalance = false,
  });

  final double balance;
  final String currency;
  final bool isDealer;
  final VoidCallback onAction;
  final VoidCallback onDismiss;
  final bool hideBalance;

  static bool isLow(double balance, String currency, bool isDealer) =>
      const ['EUR', 'USD'].contains(currency.trim().toUpperCase()) &&
      balance.isFinite &&
      balance <= (isDealer ? 5 : 20);

  @override
  Widget build(BuildContext context) {
    if (!isLow(balance, currency, isDealer)) return const SizedBox.shrink();
    final critical = balance <= (isDealer ? 0 : 5);
    final threshold = critical ? (isDealer ? 0 : 5) : (isDealer ? 5 : 20);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = critical
        ? (dark ? const Color(0xFFF87171) : const Color(0xFFB91C1C))
        : (dark ? const Color(0xFFFBBF24) : const Color(0xFFA16207));
    final border = accent.withValues(alpha: .35);
    final format = NumberFormat.simpleCurrency(
      locale: 'en_US', name: currency.trim().toUpperCase(), decimalDigits: 2,
    );
    final title = critical ? 'Critical balance alert' : 'Low balance warning';
    final label = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget metric(String name, String value, {Color? color}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: label),
            const SizedBox(height: 4),
            Text(value, style: theme.textTheme.titleLarge?.copyWith(
              color: color, fontWeight: FontWeight.w800,
            )),
          ],
        ),
      ),
    );

    return Semantics(
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(13),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accent),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(Icons.warning_amber_rounded, color: accent, size: 24),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text('Your wallet balance is at or below the minimum threshold.', style: label),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Dismiss balance alert',
                              onPressed: onDismiss,
                              icon: const Icon(Icons.close, size: 19),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            metric('Current balance', hideBalance ? '••••••' : format.format(balance), color: accent),
                            Container(width: 1, height: 40, color: theme.dividerColor),
                            metric('Minimum threshold', format.format(threshold)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: onAction,
                            icon: const Icon(Icons.credit_card_outlined),
                            label: Text(isDealer ? 'Request balance' : 'Top up balance'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF03A9F4),
                              foregroundColor: const Color(0xFF092B40),
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                            ),
                          ),
                        ),
                        if (isDealer) Center(child: Text('From your reseller', style: label))
                        else if (currency.trim().toUpperCase() == 'EUR') ...[
                          const SizedBox(height: 6),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            children: [
                              for (final mark in const [
                                ('assets/images/dashboard/payment_revolut.png', 'Revolut Pay'),
                                ('assets/images/dashboard/payment_stripe.png', 'Stripe'),
                              ])
                                Container(
                                  width: 80, height: 30,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    border: Border.all(color: theme.colorScheme.outlineVariant),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Image.asset(mark.$1, semanticLabel: mark.$2,
                                    fit: BoxFit.contain),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
