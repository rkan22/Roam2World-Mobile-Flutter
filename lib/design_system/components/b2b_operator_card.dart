import 'package:material_ui/material_ui.dart';

import '../../shared/widgets/b2b_price.dart';
import 'b2b_surface.dart';
import 'b2b_sim_icon.dart';

class B2BOperatorCard extends StatelessWidget {
  const B2BOperatorCard({
    super.key,
    required this.brand,
    required this.name,
    required this.dataLabel,
    required this.validityLabel,
    required this.amount,
    required this.physical,
    this.currency = 'USD',
    this.speedLabel,
    this.onTap,
    this.actionLabel = 'View Package',
  });

  final String brand;
  final String name;
  final String dataLabel;
  final String validityLabel;
  final String amount;
  final bool physical;
  final String currency;
  final String? speedLabel;
  final VoidCallback? onTap;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return B2BSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: B2BSimIcon(physical: physical),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      brand,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      physical ? 'Physical SIM' : 'eSIM',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (speedLabel != null) Chip(label: Text(speedLabel!)),
            ],
          ),

          const SizedBox(height: 16),

          SizedBox(
            height: 48,
            child: Text(
              name,
              style: theme.textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _Metric(label: 'Data', value: dataLabel),
              ),
              Expanded(
                child: _Metric(label: 'Validity', value: validityLabel),
              ),
            ],
          ),

          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: Text('Partner price', style: theme.textTheme.bodySmall),
              ),
              B2BPrice(amount: amount, currency: currency, showOriginal: true),
            ],
          ),

          const SizedBox(height: 16),

          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onTap, child: Text(actionLabel)),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(
          value,
          style: theme.textTheme.titleMedium,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
