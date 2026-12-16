import 'package:flutter/material.dart';

/// The five blues in the Pluto Vault palette, plus surface and text tints.
abstract final class VaultPalette {
  static const navy = Color(0xFF003366);
  static const deepBlue = Color(0xFF00509E);
  static const blue = Color(0xFF007ACC);
  static const sky = Color(0xFF66A3FF);
  static const paleBlue = Color(0xFFCCE0FF);

  static const background = Color(0xFFF5F9FF);
  static const ink = navy;
  static const muted = Color(0xFF3D5875);
  static const accent = deepBlue;
  static const accentSoft = paleBlue;
  static const border = paleBlue;
  static const field = Color(0xFFF8FBFF);
  static const error = Color(0xFFB42318);
  static const errorSoft = Color(0xFFFFF1F0);
  static const warning = deepBlue;
  static const warningSoft = paleBlue;
}

abstract final class VaultTheme {
  static ThemeData light() {
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(15)),
    );
    final colors =
        ColorScheme.fromSeed(
          seedColor: VaultPalette.blue,
          surface: Colors.white,
        ).copyWith(
          primary: VaultPalette.deepBlue,
          onPrimary: Colors.white,
          secondary: VaultPalette.blue,
          onSecondary: Colors.white,
          tertiary: VaultPalette.sky,
          surface: Colors.white,
          onSurface: VaultPalette.ink,
          outline: VaultPalette.border,
          error: VaultPalette.error,
          onError: Colors.white,
          errorContainer: VaultPalette.errorSoft,
          onErrorContainer: VaultPalette.error,
        );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: VaultPalette.background,
      useMaterial3: true,
      appBarTheme: const AppBarTheme(
        backgroundColor: VaultPalette.background,
        foregroundColor: VaultPalette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: VaultPalette.ink,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          height: 1.16,
          letterSpacing: -0.8,
        ),
        titleLarge: TextStyle(
          color: VaultPalette.ink,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        bodyLarge: TextStyle(
          color: VaultPalette.muted,
          fontSize: 15,
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          color: VaultPalette.muted,
          fontSize: 14,
          height: 1.45,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: VaultPalette.deepBlue,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: VaultPalette.deepBlue,
          minimumSize: const Size.fromHeight(52),
          side: const BorderSide(color: VaultPalette.border),
          shape: shape,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: VaultPalette.deepBlue),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: VaultPalette.blue,
        linearTrackColor: VaultPalette.paleBlue,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: VaultPalette.field,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        labelStyle: TextStyle(color: VaultPalette.muted),
        prefixIconColor: VaultPalette.muted,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: VaultPalette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: VaultPalette.blue, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: VaultPalette.border),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: VaultPalette.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: VaultPalette.error, width: 1.5),
        ),
      ),
    );
  }
}
