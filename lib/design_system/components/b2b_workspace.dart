import 'package:flutter/material.dart';

/// A route-local visual system. Dashboard and authentication retain their
/// existing theme. Business screens keep their own scrolling and controllers.
class B2BWorkspace extends StatelessWidget {
  const B2BWorkspace({super.key, required this.child});
  final Widget child;

  static ThemeData themeFor(ThemeData base) {
    final dark = base.brightness == Brightness.dark;
    const brand = Color(0xFF03A9F4);
    final primary = dark ? const Color(0xFF55C9FF) : const Color(0xFF0278B5);
    final surface = dark ? const Color(0xFF142033) : Colors.white;
    final background = dark ? const Color(0xFF0C1422) : const Color(0xFFF4F7FB);
    final border = dark ? const Color(0xFF344358) : const Color(0xFFDCE5EF);
    final ink = dark ? const Color(0xFFF0F5FC) : const Color(0xFF172B43);
    final muted = dark ? const Color(0xFFA5B8CE) : const Color(0xFF516579);
    final scheme = base.colorScheme.copyWith(
      primary: primary, onPrimary: Colors.white, surface: surface,
      onSurface: ink, onSurfaceVariant: muted, outline: border,
      outlineVariant: border, primaryContainer: brand.withValues(alpha: .14),
      onPrimaryContainer: primary,
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border),
    );
    return base.copyWith(
      colorScheme: scheme, scaffoldBackgroundColor: background, canvasColor: background,
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink).copyWith(
        headlineLarge: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: ink, letterSpacing: -.5),
        headlineMedium: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: ink),
        bodyMedium: TextStyle(fontSize: 14, height: 1.4, color: muted),
        bodySmall: TextStyle(fontSize: 12, height: 1.4, color: muted),
      ),
      appBarTheme: base.appBarTheme.copyWith(backgroundColor: background,
        foregroundColor: ink, elevation: 0, scrolledUnderElevation: 0,
        centerTitle: false, toolbarHeight: 60),
      cardTheme: base.cardTheme.copyWith(
        color: surface, elevation: 0, shape: shape.copyWith(side: BorderSide(color: border))),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true, fillColor: surface, border: inputBorder, enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(borderSide: BorderSide(color: primary, width: 2)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        hintStyle: TextStyle(color: muted), labelStyle: TextStyle(color: muted)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: primary, foregroundColor: Colors.white, elevation: 0,
        minimumSize: const Size(0, 48), shape: shape)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        foregroundColor: primary, side: BorderSide(color: border),
        minimumSize: const Size(0, 48), shape: shape)),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: surface, selectedColor: brand.withValues(alpha: .14),
        side: BorderSide(color: border), labelStyle: TextStyle(color: ink, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(data: themeFor(Theme.of(context)), child: child);
}
