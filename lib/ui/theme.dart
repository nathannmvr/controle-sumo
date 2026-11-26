import 'package:flutter/material.dart';

/// Paleta da Vulkaris Robotics Team (tokens do site vulkaris.vercel.app).
class VulkarisColors {
  VulkarisColors._();

  // Tema escuro (padrão do site).
  static const Color bgPrimary = Color(0xFF0F1117);
  static const Color bgSecondary = Color(0xFF151A24);
  static const Color bgCard = Color(0xFF1A2030);
  static const Color surface = Color(0xFF1E2532);
  static const Color primary = Color(0xFF4FC3F7); // azul elétrico
  static const Color primaryDark = Color(0xFF0288D1);
  static const Color primaryLight = Color(0xFF81D4FA);
  static const Color accent = Color(0xFFFF6B1A); // laranja forja
  static const Color accentDim = Color(0xFFCC5510);
  static const Color accentLight = Color(0xFFFF8C4A);
  static const Color steel = Color(0xFF8C9BAD);
  static const Color steelDark = Color(0xFF5A6878);
  static const Color textPrimary = Color(0xFFF0F4F8);
  static const Color textSecondary = Color(0xFFA8B8CC);
  static const Color onPrimary = Color(0xFF0A0E15);

  // Tema claro do site.
  static const Color lightBg = Color(0xFFF2F9FD);
  static const Color lightBgSecondary = Color(0xFFE6F2F9);
  static const Color lightPrimary = Color(0xFF0288D1);
  static const Color lightPrimaryDark = Color(0xFF01579B);
  static const Color lightAccent = Color(0xFFE65100);
  static const Color lightAccentDim = Color(0xFFB23C00);
  static const Color lightText = Color(0xFF0F1117);
  static const Color lightTextSecondary = Color(0xFF334155);
  static const Color lightMuted = Color(0xFF64748B);

  /// Gradiente do título "VULKARIS" (branco → azul), como no site.
  static const LinearGradient titleGradient = LinearGradient(
    colors: [Colors.white, primary],
  );
}

/// Fontes do site: Orbitron para títulos, Inter para texto.
class VulkarisFonts {
  VulkarisFonts._();
  static const String display = 'Orbitron';
  static const String body = 'Inter';

  /// Orbitron desenha o til (ã, õ) como um traço que parece crase.
  /// Textos com til usam Inter para não confundir a leitura.
  static String forText(String text) =>
      RegExp('[ãõÃÕñÑ]').hasMatch(text) ? body : display;
}

/// Cores fixas de segurança e do LED RGB do robô (não seguem o tema: o app
/// espelha o LED físico e o PARAR precisa ser vermelho em qualquer tema).
class SumoColors {
  SumoColors._();

  static const Color stop = Color(0xFFD50000);
  static const Color onStop = Colors.white;
  static const Color ledRed = Color(0xFFFF1744);
  static const Color ledBlue = Color(0xFF2979FF);
  static const Color ledYellow = Color(0xFFFFD600);
  static const Color ledGreen = Color(0xFF00E676);
  static const Color ledCyan = Color(0xFF00E5FF);
  static const Color ledMagenta = Color(0xFFE040FB);
  static const Color ledOff = Color(0xFF616161);
  static const Color warning = Color(0xFFFFAB00);

  static const Color sharpLeft = VulkarisColors.primary;
  static const Color sharpCenter = VulkarisColors.accentLight;
  static const Color sharpRight = Color(0xFF9E9EFF);
}

/// Cor de texto legível sobre [background].
Color onColor(Color background) =>
    ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : Colors.black;

ColorScheme _scheme(Brightness brightness) {
  if (brightness == Brightness.dark) {
    return const ColorScheme(
      brightness: Brightness.dark,
      primary: VulkarisColors.primary,
      onPrimary: VulkarisColors.onPrimary,
      primaryContainer: Color(0xFF0B3A55),
      onPrimaryContainer: VulkarisColors.primaryLight,
      secondary: VulkarisColors.accent,
      onSecondary: VulkarisColors.onPrimary,
      secondaryContainer: Color(0xFF4A2410),
      onSecondaryContainer: VulkarisColors.accentLight,
      tertiary: VulkarisColors.primaryLight,
      onTertiary: VulkarisColors.onPrimary,
      error: Color(0xFFFF5252),
      onError: Colors.black,
      surface: VulkarisColors.bgPrimary,
      onSurface: VulkarisColors.textPrimary,
      onSurfaceVariant: VulkarisColors.textSecondary,
      surfaceContainerLowest: Color(0xFF0A0E15),
      surfaceContainerLow: VulkarisColors.bgSecondary,
      surfaceContainer: VulkarisColors.bgCard,
      surfaceContainerHigh: VulkarisColors.surface,
      surfaceContainerHighest: Color(0xFF263044),
      outline: VulkarisColors.steel,
      outlineVariant: Color(0xFF23384A), // borda azulada dos cards do site
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: VulkarisColors.textPrimary,
      onInverseSurface: VulkarisColors.bgPrimary,
      inversePrimary: VulkarisColors.primaryDark,
    );
  }
  return const ColorScheme(
    brightness: Brightness.light,
    primary: VulkarisColors.lightPrimary,
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFD3ECFA),
    onPrimaryContainer: VulkarisColors.lightPrimaryDark,
    secondary: VulkarisColors.lightAccent,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFFFE1CF),
    onSecondaryContainer: VulkarisColors.lightAccentDim,
    tertiary: VulkarisColors.lightPrimaryDark,
    onTertiary: Colors.white,
    error: Color(0xFFC62828),
    onError: Colors.white,
    surface: VulkarisColors.lightBg,
    onSurface: VulkarisColors.lightText,
    onSurfaceVariant: VulkarisColors.lightTextSecondary,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Color(0xFFF7FBFE),
    surfaceContainer: Colors.white,
    surfaceContainerHigh: VulkarisColors.lightBgSecondary,
    surfaceContainerHighest: Color(0xFFDAE9F3),
    outline: VulkarisColors.lightMuted,
    outlineVariant: Color(0xFFC3D9E8),
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: VulkarisColors.bgPrimary,
    onInverseSurface: VulkarisColors.textPrimary,
    inversePrimary: VulkarisColors.primary,
  );
}

/// Tema Vulkaris: alto contraste e botões grandes (uso em competição).
ThemeData buildTheme(Brightness brightness) {
  final scheme = _scheme(brightness);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    fontFamily: VulkarisFonts.body,
    scaffoldBackgroundColor: scheme.surface,
  );

  TextStyle? display(TextStyle? s, {FontWeight weight = FontWeight.w700}) =>
      s?.copyWith(fontFamily: VulkarisFonts.display, fontWeight: weight);
  final t = base.textTheme;
  final textTheme = t.copyWith(
    displayLarge: display(t.displayLarge, weight: FontWeight.w900),
    displayMedium: display(t.displayMedium, weight: FontWeight.w900),
    displaySmall: display(t.displaySmall, weight: FontWeight.w900),
    headlineLarge: display(t.headlineLarge),
    headlineMedium: display(t.headlineMedium),
    headlineSmall: display(t.headlineSmall),
    titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    titleSmall: display(t.titleSmall, weight: FontWeight.w700),
  );

  const big = Size(64, 56);
  const pill = StadiumBorder();
  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surfaceContainerLow,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      titleTextStyle: TextStyle(
        fontFamily: VulkarisFonts.body,
        fontWeight: FontWeight.w800,
        fontSize: 21,
        letterSpacing: 0.3,
        color: scheme.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primary.withValues(alpha: 0.22),
      surfaceTintColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          )),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: big,
        shape: pill,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: big,
        shape: pill,
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.primary, width: 2),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: scheme.primary),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 56)),
        textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.primary, width: 1.5)),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? scheme.primary : null),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return states.contains(WidgetState.selected)
                ? scheme.onPrimary.withValues(alpha: 0.7)
                : scheme.onSurface.withValues(alpha: 0.4);
          }
          return states.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurface;
        }),
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant, width: 1.5),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      side: BorderSide(color: scheme.outlineVariant),
      shape: const StadiumBorder(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: VulkarisFonts.body,
        fontWeight: FontWeight.w800,
        fontSize: 20,
        color: scheme.onSurface,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: const StadiumBorder(),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.secondary,
      linearTrackColor: scheme.surfaceContainerHighest,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      thumbColor: scheme.secondary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? scheme.onPrimary : null),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? scheme.primary : null),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.surfaceContainerHighest,
      contentTextStyle: TextStyle(color: scheme.onSurface, fontSize: 16),
    ),
  );
}
