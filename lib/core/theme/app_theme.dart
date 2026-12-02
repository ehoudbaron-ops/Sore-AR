import 'package:material_ui/material_ui.dart';

/// Thèmes clair et sombre de Sore/AR, pensés pour un overlay caméra lisible.
class AppTheme {
  AppTheme._();

  static const Color accentAmber = Color(0xFFFFB300);
  static const Color accentEmerald = Color(0xFF22C55E);

  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accentAmber,
        brightness: Brightness.light,
      ),
      scaffoldBackgroundColor: const Color(0xFFF5F5F7),
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accentAmber,
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF0C0D10),
    );
  }
}
