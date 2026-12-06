import 'package:flutter/material.dart';

/// Centralized, Material 3-compatible Notiq brand tokens.
class NotiqTheme {
  NotiqTheme._();

  static const violet = Color(0xFF635BFF);
  static const teal = Color(0xFF18B6A4);
  static const dark = Color(0xFF11182B);
  static const canvas = Color(0xFFF8F9FB);
  static const ink = Color(0xFF17191F);
  static const muted = Color(0xFF667085);
  static const darkSurface = Color(0xFF121722);
  static const darkCanvas = Color(0xFF0C1018);
  static const darkPrimary = Color(0xFF8D84FF);
  static const radiusSmall = 8.0;
  static const radiusControl = 12.0;
  static const radiusCard = 16.0;
  static const pagePadding = 16.0;
  static const success = Color(0xFF16A34A);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFDC2626);
  static const info = Color(0xFF0284C7);
  static Color outgoingBubble(ColorScheme s) => s.brightness == Brightness.dark ? const Color(0xFF352D49) : const Color(0xFFECE7FA);
  static Color outgoingText(ColorScheme s) => s.brightness == Brightness.dark ? const Color(0xFFF6F3FF) : s.onSurface;
  static Color readReceipt(ColorScheme s) => s.brightness == Brightness.dark ? const Color(0xFF78E2D3) : const Color(0xFF006F64);
  static Color incomingBubble(ColorScheme s) => s.brightness == Brightness.dark ? const Color(0xFF292624) : Colors.white;

  static ThemeData conversation(ThemeData base) {
    final isDark = base.brightness == Brightness.dark;
    final background = isDark ? const Color(0xFF1D1B1A) : const Color(0xFFF6F3EF);
    final chrome = isDark ? const Color(0xFF171615) : const Color(0xFFFCFAF7);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      appBarTheme: base.appBarTheme.copyWith(backgroundColor: chrome),
      colorScheme: base.colorScheme.copyWith(
        surface: chrome,
        surfaceContainerLow: background,
        surfaceContainerHighest: isDark ? const Color(0xFF332F2D) : const Color(0xFFECE6E1),
        onSurfaceVariant: isDark ? const Color(0xFFB6ADA7) : const Color(0xFF675F5B),
        outlineVariant: isDark ? const Color(0xFF3C3633) : const Color(0xFFE3DCD6),
      ),
    );
  }

  static ThemeData light() => _build(Brightness.light);
  static ThemeData darkTheme() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? darkPrimary : violet;
    final outline = isDark ? const Color(0xFF252D3B) : const Color(0xFFE8EAF0);
    final subtle = isDark ? const Color(0xFFA3ACC0) : muted;
    final scheme = ColorScheme.fromSeed(
      seedColor: violet,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: isDark ? darkCanvas : Colors.white,
      primaryContainer: isDark ? const Color(0xFF2D2951) : const Color(0xFFEEF0FF),
      onPrimaryContainer: isDark ? const Color(0xFFD8D4FF) : const Color(0xFF4F46E5),
      secondary: isDark ? const Color(0xFF78E2D3) : const Color(0xFF007C70),
      onSecondary: isDark ? darkCanvas : Colors.white,
      surface: isDark ? darkSurface : Colors.white,
      surfaceContainerLow: isDark ? const Color(0xFF181E2A) : const Color(0xFFF4F6F8),
      surfaceContainerHighest: isDark ? const Color(0xFF202735) : const Color(0xFFEEF1F5),
      onSurface: isDark ? const Color(0xFFF6F7FB) : ink,
      onSurfaceVariant: subtle,
      outlineVariant: outline,
      outline: isDark ? const Color(0xFF343D4D) : const Color(0xFFD8DCE5),
      error: isDark ? const Color(0xFFFFB4AB) : danger,
      onError: isDark ? const Color(0xFF690005) : Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? darkCanvas : canvas,
      splashFactory: InkRipple.splashFactory,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? darkCanvas : canvas,
        foregroundColor: scheme.onSurface,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
          side: BorderSide(color: outline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        floatingLabelStyle: TextStyle(color: primary),
        hintStyle: TextStyle(color: subtle),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radiusControl)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusControl),
          borderSide: BorderSide(color: outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusControl),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusControl)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: outline),
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusControl)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surface,
        selectedColor: scheme.primaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
      listTileTheme: ListTileThemeData(iconColor: scheme.onSurfaceVariant, textColor: scheme.onSurface, minVerticalPadding: 8),
      dialogTheme: DialogThemeData(backgroundColor: scheme.surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusCard))),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: scheme.surface, surfaceTintColor: Colors.transparent, showDragHandle: true, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(radiusCard)))),
      floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary, elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusCard))),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusControl))),
      popupMenuTheme: PopupMenuThemeData(position: PopupMenuPosition.under, color: scheme.surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusControl))),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: scheme.surfaceContainerHighest),
      dividerTheme: DividerThemeData(color: outline, thickness: 1),
      dividerColor: outline,
      textTheme: TextTheme(
        headlineSmall: TextStyle(
          color: scheme.onSurface,
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
        ),
        titleLarge: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        titleMedium: TextStyle(color: scheme.onSurface, fontSize: 16, fontWeight: FontWeight.w600),
        bodyMedium: TextStyle(color: scheme.onSurface, fontSize: 14, height: 1.35),
        bodySmall: TextStyle(color: subtle, fontSize: 12, height: 1.3),
        labelSmall: TextStyle(color: subtle, fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
  }
}
