import 'package:flutter/material.dart';

import '../../shared/presentation/design_system/app_spacing.dart';

abstract final class AppTheme {
  static final light = _build(Brightness.light);
  static final dark = _build(Brightness.dark);
  static final lightReducedMotion = _build(
    Brightness.light,
    reducedMotion: true,
  );
  static final darkReducedMotion = _build(Brightness.dark, reducedMotion: true);

  static ThemeData _build(Brightness brightness, {bool reducedMotion = false}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.deepPurple,
      brightness: brightness,
      contrastLevel: 0.5,
    );
    const radius = BorderRadius.all(Radius.circular(12));
    const shape = RoundedRectangleBorder(borderRadius: radius);
    const focusWidth = 2.0;
    WidgetStateProperty<BorderSide?> focusOutline(Color color) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(color: color, width: focusWidth)
              : null,
        );
    final surfaceFocusOutline = focusOutline(scheme.primary);

    return ThemeData(
      colorScheme: scheme,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: reducedMotion ? NoSplash.splashFactory : null,
      pageTransitionsTheme: reducedMotion
          ? PageTransitionsTheme(
              builders: {
                for (final platform in TargetPlatform.values)
                  platform: const _NoPageTransition(),
              },
            )
          : null,
      inputDecorationTheme: InputDecorationThemeData(
        border: const OutlineInputBorder(borderRadius: radius),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: focusWidth),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error, width: focusWidth),
        ),
        contentPadding: const EdgeInsets.all(AppSpacing.medium),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(shape),
          side: focusOutline(scheme.onPrimary),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(shape),
          side: surfaceFocusOutline,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(side: surfaceFocusOutline),
      ),
    );
  }
}

class _NoPageTransition extends PageTransitionsBuilder {
  const _NoPageTransition();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
