import 'package:material_ui/material_ui.dart';

const tongoInk = Color(0xFF092F38);
const tongoGreen = Color(0xFF087F68);
const tongoMint = Color(0xFF6EE7B7);

abstract final class AppTheme {
  static const background = Color(0xFFF5F9F8);
  static const text = Color(0xFF102923);
  static const secondary = Color(0xFF64748B);
  static const border = Color(0xFFE2E8E5);
  static const success = Color(0xFF15803D);
  static const pending = Color(0xFFB45309);
  static const failure = Color(0xFFDC2626);
  static const info = Color(0xFF0284C7);
  static const tint = Color(0xFFE8F7F0);
  static const pagePadding = EdgeInsets.all(16);
  static const cardRadius = BorderRadius.all(Radius.circular(16));
  static const buttonRadius = BorderRadius.all(Radius.circular(12));

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(seedColor: tongoGreen).copyWith(
      primary: tongoGreen,
      onPrimary: Colors.white,
      secondary: tongoInk,
      secondaryContainer: tongoMint,
      onSecondaryContainer: tongoInk,
      surface: Colors.white,
      onSurface: text,
      onSurfaceVariant: secondary,
      outlineVariant: border,
      error: failure,
    );
    const semibold = FontWeight.w600;
    const medium = FontWeight.w500;
    final base = ThemeData(colorScheme: scheme, fontFamily: 'Inter');
    return base.copyWith(
      scaffoldBackgroundColor: background,
      textTheme: base.textTheme
          .copyWith(
            headlineLarge: const TextStyle(
              fontSize: 32,
              height: 1.25,
              fontWeight: semibold,
            ),
            headlineSmall: const TextStyle(
              fontSize: 24,
              height: 1.25,
              fontWeight: semibold,
            ),
            titleLarge: const TextStyle(
              fontSize: 18,
              height: 1.33,
              fontWeight: semibold,
            ),
            titleMedium: const TextStyle(
              fontSize: 16,
              height: 1.375,
              fontWeight: semibold,
            ),
            bodyLarge: const TextStyle(fontSize: 16, height: 1.375),
            bodyMedium: const TextStyle(fontSize: 14, height: 1.57),
            labelMedium: const TextStyle(
              fontSize: 12,
              height: 1.5,
              fontWeight: medium,
            ),
            labelLarge: const TextStyle(
              fontSize: 14,
              height: 1.29,
              fontWeight: semibold,
            ),
          )
          .apply(bodyColor: text, displayColor: text),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: tongoInk,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: 'Inter',
          color: tongoInk,
          fontSize: 24,
          height: 1.25,
          fontWeight: semibold,
        ),
      ),
      cardTheme: const CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: const DividerThemeData(color: border, space: 1),
      inputDecorationTheme: const InputDecorationThemeData(
        filled: true,
        fillColor: Colors.white,
        helperMaxLines: 4,
        errorMaxLines: 4,
        enabledBorder: OutlineInputBorder(
          borderRadius: buttonRadius,
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: buttonRadius,
          borderSide: BorderSide(color: tongoGreen, width: 2),
        ),
        border: OutlineInputBorder(borderRadius: buttonRadius),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: const RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: const RoundedRectangleBorder(borderRadius: buttonRadius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      chipTheme: base.chipTheme.copyWith(selectedColor: tongoMint),
      navigationBarTheme: const NavigationBarThemeData(
        height: 68,
        backgroundColor: Colors.white,
        indicatorColor: tongoMint,
        elevation: 0,
      ),
    );
  }
}
