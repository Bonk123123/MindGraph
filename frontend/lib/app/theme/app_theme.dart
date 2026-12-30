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

  static const _darkScheme = ColorScheme.dark(
    primary: Color(0xFFB49AFF),
    onPrimary: Color(0xFF1C1334),
    primaryContainer: Color(0xFF33274F),
    onPrimaryContainer: Color(0xFFE4D9FF),
    secondary: Color(0xFF78B6FF),
    onSecondary: Color(0xFF0B2137),
    secondaryContainer: Color(0xFF1D3249),
    onSecondaryContainer: Color(0xFFD1E5FF),
    tertiary: Color(0xFF6DDFC8),
    onTertiary: Color(0xFF062922),
    tertiaryContainer: Color(0xFF133A34),
    onTertiaryContainer: Color(0xFFB2F8E9),
    error: Color(0xFFFF9A9F),
    onError: Color(0xFF410E17),
    errorContainer: Color(0xFF432127),
    onErrorContainer: Color(0xFFFFDADD),
    surface: Color(0xFF08090B),
    surfaceDim: Color(0xFF08090B),
    surfaceBright: Color(0xFF2E3038),
    surfaceContainerLowest: Color(0xFF08090B),
    surfaceContainerLow: Color(0xFF0E1013),
    surfaceContainer: Color(0xFF121418),
    surfaceContainerHigh: Color(0xFF1A1C22),
    surfaceContainerHighest: Color(0xFF24262C),
    onSurface: Color(0xFFF4F4F6),
    onSurfaceVariant: Color(0xFF9A9DA8),
    outline: Color(0xFF71747F),
    outlineVariant: Color(0xFF24262C),
    inverseSurface: Color(0xFFF4F4F6),
    onInverseSurface: Color(0xFF121418),
    inversePrimary: Color(0xFF6443AC),
    surfaceTint: Colors.transparent,
  );

  static ThemeData _build(Brightness brightness, {bool reducedMotion = false}) {
    final scheme = brightness == Brightness.dark
        ? _darkScheme
        : ColorScheme.fromSeed(
            seedColor: Colors.deepPurple,
            brightness: brightness,
            contrastLevel: 0.5,
          );
    const radius = BorderRadius.all(Radius.circular(14));
    const shape = RoundedRectangleBorder(borderRadius: radius);
    const focusWidth = 2.0;
    WidgetStateProperty<BorderSide?> focusOutline(Color color) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(color: color, width: focusWidth)
              : null,
        );
    final surfaceFocusOutline = focusOutline(scheme.primary);
    final buttonMotion = ButtonStyle(
      animationDuration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      foregroundBuilder: reducedMotion ? null : _buttonFeedback,
    );

    final base = ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: reducedMotion ? NoSplash.splashFactory : null,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: reducedMotion
                ? const _NoPageTransition()
                : const _PageTransition(),
        },
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        hoverColor: scheme.primary.withValues(alpha: 0.045),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.error)
                ? scheme.error
                : states.contains(WidgetState.focused)
                ? scheme.primary
                : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
        alignLabelWithHint: true,
        prefixIconConstraints: const BoxConstraints(
          minWidth: 48,
          minHeight: 48,
        ),
        prefixIconColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
        suffixIconColor: scheme.onSurfaceVariant,
        border: const OutlineInputBorder(borderRadius: radius),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(
            color: Color.lerp(scheme.outlineVariant, scheme.outline, 0.28)!,
          ),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error),
        ),
        errorMaxLines: 3,
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: focusWidth),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error, width: focusWidth),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.medium,
          vertical: 18,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: buttonMotion.copyWith(
          shape: const WidgetStatePropertyAll(shape),
          side: focusOutline(scheme.onPrimary),
          minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: buttonMotion.copyWith(
          shape: const WidgetStatePropertyAll(shape),
          side: surfaceFocusOutline,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: buttonMotion.copyWith(side: surfaceFocusOutline),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: buttonMotion.copyWith(
          shape: const WidgetStatePropertyAll(shape),
          side: surfaceFocusOutline,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: shape.copyWith(side: BorderSide(color: scheme.outlineVariant)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        shape: shape,
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 8,
        actionsPadding: const EdgeInsets.only(right: 8),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.surfaceContainerHighest,
        contentTextStyle: TextStyle(color: scheme.onSurface),
        actionTextColor: scheme.primary,
        shape: shape,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.28),
        selectionHandleColor: scheme.primary,
      ),
    );
    final text = base.textTheme;
    return base.copyWith(
      textTheme: text.copyWith(
        headlineSmall: text.headlineSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.6,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        bodyLarge: text.bodyLarge?.copyWith(letterSpacing: 0, height: 1.45),
        bodyMedium: text.bodyMedium?.copyWith(letterSpacing: 0, height: 1.45),
        labelLarge: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

Widget _buttonFeedback(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) {
  final pressed = states.contains(WidgetState.pressed);
  return AnimatedScale(
    scale: pressed ? 0.92 : 1,
    duration: Duration(milliseconds: pressed ? 90 : 180),
    curve: Curves.easeOutCubic,
    child: child,
  );
}

class _PageTransition extends PageTransitionsBuilder {
  const _PageTransition();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: progress.drive(
          Tween(begin: const Offset(0.035, 0), end: Offset.zero),
        ),
        textDirection: Directionality.of(context),
        child: child,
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
