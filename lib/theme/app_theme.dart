import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Design tokens for both themes. Read them anywhere with `context.tc`.
@immutable
class TracifyColors extends ThemeExtension<TracifyColors> {
  const TracifyColors({
    required this.bg,
    required this.bgGlow,
    required this.card,
    required this.cardHi,
    required this.cardAlt,
    required this.border,
    required this.text,
    required this.muted,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.primarySoft,
    required this.blue,
    required this.green,
    required this.orange,
    required this.red,
    required this.shadow,
  });

  final Color bg;
  final Color bgGlow; // faint tint the page fades from at the top
  final Color card;
  final Color cardHi; // faint highlight at a card's top-left corner
  final Color cardAlt;
  final Color border;
  final Color text;
  final Color muted;
  final Color primary; // filled buttons, rings, bars
  final Color onPrimary; // text / icons placed on filled colors
  final Color accent; // accent text / icons on surfaces
  final Color primarySoft; // tinted backgrounds
  final Color blue;
  final Color green;
  final Color orange;
  final Color red;
  final List<BoxShadow> shadow;

  static const TracifyColors dark = TracifyColors(
    // Black first, blue second: near-black surfaces with a faint cool
    // undertone; the only blue is a muted, pastel accent.
    bg: Color(0xFF06080E),
    bgGlow: Color(0xFF0C1426),
    card: Color(0xFF0C111B),
    cardHi: Color(0xFF111A2E),
    cardAlt: Color(0xFF141C2D),
    border: Color(0xFF1E2840),
    text: Color(0xFFEEF2FA),
    muted: Color(0xFF8B99B5),
    primary: Color(0xFF86AEF5),
    onPrimary: Color(0xFF06080E),
    accent: Color(0xFFAFCBFF),
    primarySoft: Color(0xFF15233F),
    blue: Color(0xFF7CC4F0),
    green: Color(0xFF6FD6A5),
    orange: Color(0xFFF2B070),
    red: Color(0xFFEF7F8E),
    shadow: <BoxShadow>[],
  );

  static const TracifyColors light = TracifyColors(
    bg: Color(0xFFF5F3FF),
    bgGlow: Color(0xFFF5F3FF),
    card: Color(0xFFFFFFFF),
    cardHi: Color(0xFFFFFFFF),
    cardAlt: Color(0xFFF1EDFF),
    border: Color(0xFFE3DDFA),
    text: Color(0xFF1A1433),
    muted: Color(0xFF6B6690),
    primary: Color(0xFF7C3AED),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF6D28D9),
    primarySoft: Color(0xFFEDE6FF),
    blue: Color(0xFF2563EB),
    green: Color(0xFF16A34A),
    orange: Color(0xFFEA580C),
    red: Color(0xFFE11D48),
    shadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x146D28D9),
        blurRadius: 18,
        offset: Offset(0, 6),
      ),
    ],
  );

  @override
  TracifyColors copyWith({Color? primary, Color? bg}) {
    return TracifyColors(
      bg: bg ?? this.bg,
      bgGlow: bgGlow,
      card: card,
      cardHi: cardHi,
      cardAlt: cardAlt,
      border: border,
      text: text,
      muted: muted,
      primary: primary ?? this.primary,
      onPrimary: onPrimary,
      accent: accent,
      primarySoft: primarySoft,
      blue: blue,
      green: green,
      orange: orange,
      red: red,
      shadow: shadow,
    );
  }

  @override
  TracifyColors lerp(ThemeExtension<TracifyColors>? other, double t) {
    if (other is! TracifyColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return TracifyColors(
      bg: l(bg, other.bg),
      bgGlow: l(bgGlow, other.bgGlow),
      card: l(card, other.card),
      cardHi: l(cardHi, other.cardHi),
      cardAlt: l(cardAlt, other.cardAlt),
      border: l(border, other.border),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      accent: l(accent, other.accent),
      primarySoft: l(primarySoft, other.primarySoft),
      blue: l(blue, other.blue),
      green: l(green, other.green),
      orange: l(orange, other.orange),
      red: l(red, other.red),
      shadow: t < 0.5 ? shadow : other.shadow,
    );
  }
}

extension TracifyContext on BuildContext {
  TracifyColors get tc => Theme.of(this).extension<TracifyColors>()!;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(TracifyColors.light, Brightness.light);
  static ThemeData dark() => _build(TracifyColors.dark, Brightness.dark);

  static ThemeData _build(TracifyColors c, Brightness b) {
    final scheme = ColorScheme.fromSeed(
      seedColor: c.primary,
      brightness: b,
    ).copyWith(
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primarySoft,
      onPrimaryContainer: c.accent,
      secondary: c.blue,
      onSecondary: c.onPrimary,
      secondaryContainer: c.primarySoft,
      onSecondaryContainer: c.accent,
      error: c.red,
      onError: c.onPrimary,
      surfaceTint: Colors.transparent,
      surface: c.card,
      onSurface: c.text,
      onSurfaceVariant: c.muted,
      outline: c.muted,
      outlineVariant: c.border,
      surfaceContainerLowest: c.bg,
      surfaceContainerLow: c.card,
      surfaceContainer: c.card,
      surfaceContainerHigh: c.card,
      surfaceContainerHighest: c.cardAlt,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      fontFamily: 'Poppins',
      extensions: <ThemeExtension<dynamic>>[c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: c.text,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.primarySoft,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Poppins',
            fontSize: 11,
            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
            color: sel ? c.accent : c.muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return IconThemeData(size: 24, color: sel ? c.accent : c.muted);
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.cardAlt,
        contentTextStyle: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: c.text,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accent,
          minimumSize: const Size(64, 48),
          textStyle: const TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    );
  }
}

/// Holds the user's theme choice and persists it locally.
class ThemeController extends ChangeNotifier {
  ThemeController._();
  static final ThemeController instance = ThemeController._();
  static const String _key = 'theme_mode';

  ThemeMode _mode = ThemeMode.dark;
  ThemeMode get mode => _mode;

  static ThemeMode parse(String? v) {
    switch (v) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _mode = parse(prefs.getString(_key));
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }
}