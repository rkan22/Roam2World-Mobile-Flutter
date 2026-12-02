import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

class CheckoutProgress extends StatelessWidget {
  const CheckoutProgress({super.key, required this.currentStep});

  final int currentStep;

  static const _labels = <String>['Cart', 'Details', 'Review', 'Result'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      label: 'Checkout step ${currentStep + 1} of ${_labels.length}',
      child: Row(
        children: [
          for (var index = 0; index < _labels.length; index++) ...[
            Expanded(
              flex: 1,
              child: _ProgressStep(
                number: index + 1,
                label: _labels[index],
                active: index <= currentStep,
                current: index == currentStep,
                theme: theme,
              ),
            ),
            if (index < _labels.length - 1)
              SizedBox(
                width: 14,
                child: Divider(color: index < currentStep
                    ? AppColors.primary : theme.colorScheme.outlineVariant),
              ),
          ],
        ],
      ),
    );
  }
}

class _ProgressStep extends StatelessWidget {
  const _ProgressStep({
    required this.number,
    required this.label,
    required this.active,
    required this.current,
    required this.theme,
  });

  final int number;
  final String label;
  final bool active;
  final bool current;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final foreground = active
        ? AppColors.primary
        : theme.colorScheme.onSurfaceVariant;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: current
                ? AppColors.primary
                : active
                ? AppColors.primaryLight
                : theme.colorScheme.surface,
            shape: BoxShape.circle,
            border: Border.all(
              color: active
                  ? AppColors.primary
                  : theme.colorScheme.outlineVariant,
            ),
          ),
          child: Text(
            '$number',
            style: theme.textTheme.labelSmall?.copyWith(
              color: current ? Colors.white : foreground,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: foreground,
            fontWeight: current ? FontWeight.w900 : FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
