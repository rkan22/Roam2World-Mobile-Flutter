import 'package:flutter/material.dart';
import '../../core/currency/currency_controller.dart';

class CurrencySwitcherButton extends StatefulWidget {
  const CurrencySwitcherButton({super.key, this.compact = false});
  final bool compact;

  @override
  State<CurrencySwitcherButton> createState() => _CurrencySwitcherButtonState();
}

class _CurrencySwitcherButtonState extends State<CurrencySwitcherButton> {
  final controller = CurrencyController.instance;

  @override
  void initState() {
    super.initState();
    controller.initialize();
  }

  Widget _flag(String currency, double size) {
    final code = switch (currency) {
      'TRY' => 'tr',
      'USD' => 'us',
      _ => 'eu',
    };
    return ClipOval(
      child: Image.asset(
        'assets/images/dashboard/flag_$code.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Icon(Icons.public, size: size),
      ),
    );
  }

  String _name(String currency) => switch (currency) {
    'TRY' => 'Turkish Lira',
    'USD' => 'US Dollar',
    _ => 'Euro',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final current = controller.selectedCurrency;
        return PopupMenuButton<String>(
          tooltip: 'Display currency: $current',
          onSelected: controller.selectCurrency,
          position: PopupMenuPosition.under,
          itemBuilder: (_) => [
            for (final currency in CurrencyController.supportedCurrencies)
              PopupMenuItem(
                value: currency,
                child: Row(
                  children: [
                    _flag(currency, 28),
                    const SizedBox(width: 10),
                    Expanded(child: Text('$currency · ${_name(currency)}')),
                    if (currency == current)
                      Icon(Icons.check_rounded, color: scheme.primary, size: 18),
                  ],
                ),
              ),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _flag(current, widget.compact ? 28 : 30),
                Icon(Icons.keyboard_arrow_down_rounded,
                    size: 16, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        );
      },
    );
  }
}
