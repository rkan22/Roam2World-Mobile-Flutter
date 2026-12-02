import 'package:material_ui/material_ui.dart';

import '../../core/currency/display_currency_controller.dart';

class B2BPrice extends StatelessWidget {
  const B2BPrice({
    super.key,
    required this.amount,
    this.currency = 'USD',
    this.style,
    this.showOriginal = false,
  });

  final String amount;
  final String currency;
  final TextStyle? style;
  final bool showOriginal;

  @override
  Widget build(BuildContext context) {
    final value = double.tryParse(amount);

    if (value == null || !value.isFinite || value < 0) {
      return const Text('Price unavailable');
    }

    return ListenableBuilder(
      listenable: DisplayCurrencyController.changes,
      builder: (context, _) {
        final target = DisplayCurrencyController.code(
          DisplayCurrencyController.selected.value,
        );

        final converted = DisplayCurrencyController.convert(
          value,
          fromCurrency: currency,
          toCurrency: target,
        );

        final formatted = DisplayCurrencyController.format(
          value,
          fromCurrency: currency,
        );

        final textStyle =
            style ??
            Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatted,
              style: textStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (showOriginal && converted != null && currency != target)
              Text(
                '$currency $amount',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        );
      },
    );
  }
}
