import 'package:flutter/material.dart';

/// Center forms and operational lists on wide screens without changing their
/// scroll controllers, validation, or existing navigation.
abstract final class WorkspaceLayout {
  static EdgeInsets pagePadding(BuildContext context, {double top = 16, double bottom = 32, double maxWidth = 1180}) {
    final width = MediaQuery.sizeOf(context).width;
    final gutter = width < 360 ? 12.0 : width < 720 ? 16.0 : 28.0;
    final side = width > maxWidth + gutter * 2 ? (width - maxWidth) / 2 : gutter;
    return EdgeInsets.fromLTRB(side, top, side, bottom);
  }
}

class WorkspaceSection extends StatelessWidget {
  const WorkspaceSection({super.key, required this.title, required this.icon, this.subtitle, this.child});
  final String title;
  final IconData icon;
  final String? subtitle;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 42, height: 42,
            decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: scheme.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            if (subtitle != null) ...[const SizedBox(height: 3), Text(subtitle!, style: theme.textTheme.bodySmall)],
          ])),
        ]),
        if (child != null) ...[const SizedBox(height: 16), child!],
      ]),
    );
  }
}

class WorkspaceCards extends StatelessWidget {
  const WorkspaceCards({super.key, required this.children, this.minWidth = 360});
  final List<Widget> children;
  final double minWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    const gap = 12.0;
    final columns = MediaQuery.textScalerOf(context).scale(14) > 19 ? 1 :
        ((constraints.maxWidth + gap) / (minWidth + gap)).floor().clamp(1, 3).toInt();
    final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
    return Wrap(spacing: gap, runSpacing: gap, children: [
      for (final child in children) SizedBox(width: width, child: child),
    ]);
  });
}
