import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import 'between_the_sides.dart';
import 'compact.dart';
import 'expressive.dart';
import 'opened_from.dart';
import 'second_touch.dart' show ArrowBack;
import 'wheel.dart';

/// Semantic hospitality colors that adapt between light and dark themes and harmonize with each Material 3
/// Expressive palette seed.
@immutable
class PosColors extends ThemeExtension<PosColors> {
  const PosColors({
    required this.checkPaper,
    required this.checkHeader,
    required this.checkFooter,
    required this.floorCanvas,
    required this.floorGridDot,
    required this.roomFill,
    required this.roomBorder,
    required this.freeTable,
    required this.freeTableBorder,
    required this.freeTableText,
    required this.seated,
    required this.seatedBorder,
    required this.seatedText,
    required this.waiting,
    required this.waitingBorder,
    required this.waitingText,
    required this.fired,
    required this.firedBorder,
    required this.firedText,
    required this.timerWarn,
    required this.timerWarnText,
    required this.timerLate,
    required this.timerLateText,
    required this.highlightFlash,
  });

  final Color checkPaper;
  final Color checkHeader;
  final Color checkFooter;
  final Color floorCanvas;
  final Color floorGridDot;
  final Color roomFill;
  final Color roomBorder;
  final Color freeTable;
  final Color freeTableBorder;
  final Color freeTableText;
  final Color seated;
  final Color seatedBorder;
  final Color seatedText;
  final Color waiting;
  final Color waitingBorder;
  final Color waitingText;
  final Color fired;
  final Color firedBorder;
  final Color firedText;

  /// A table's countdown ring and badge: running out (amber), and time up (red). Neither is a table colour,
  /// so a ring that turned is never mistaken for a stage.
  final Color timerWarn;
  final Color timerWarnText;
  final Color timerLate;
  final Color timerLateText;
  final Color highlightFlash;

  static const light = PosColors(
    checkPaper: Color(0xFFFCFCFF),
    checkHeader: Color(0xFFECEFFA),
    checkFooter: Color(0xFFF0F2FC),
    floorCanvas: Color(0xFFEEF1FA),
    floorGridDot: Color(0xFFCBD1E6),
    roomFill: Color(0xC6FFFFFF),
    roomBorder: Color(0xFFC5CCE2),
    freeTable: Color(0xFFFFFFFF),
    freeTableBorder: Color(0xFFB8C0DA),
    freeTableText: Color(0xFF1C2033),
    seated: Color(0xFFDBEAFE),
    seatedBorder: Color(0xFF3B82F6),
    seatedText: Color(0xFF1E3A8A),
    waiting: Color(0xFFFEF3C7),
    waitingBorder: Color(0xFFD97706),
    waitingText: Color(0xFF78350F),
    fired: Color(0xFFDCFCE7),
    firedBorder: Color(0xFF16A34A),
    firedText: Color(0xFF14532D),
    timerWarn: Color(0xFFF59E0B),
    timerWarnText: Color(0xFF451A03),
    timerLate: Color(0xFFDC2626),
    timerLateText: Color(0xFFFFFFFF),
    highlightFlash: Color(0x334B44E0),
  );

  static const dark = PosColors(
    checkPaper: Color(0xFF171924),
    checkHeader: Color(0xFF212434),
    checkFooter: Color(0xFF1D202F),
    floorCanvas: Color(0xFF0E1018),
    floorGridDot: Color(0xFF282C3E),
    roomFill: Color(0x88181B28),
    roomBorder: Color(0xFF33384E),
    freeTable: Color(0xFF222636),
    freeTableBorder: Color(0xFF404660),
    freeTableText: Color(0xFFE4E7F5),
    seated: Color(0xFF1E3A5F),
    seatedBorder: Color(0xFF60A5FA),
    seatedText: Color(0xFFDBEAFE),
    waiting: Color(0xFF452C0C),
    waitingBorder: Color(0xFFFBBF24),
    waitingText: Color(0xFFFEF3C7),
    fired: Color(0xFF143D27),
    firedBorder: Color(0xFF4ADE80),
    firedText: Color(0xFFDCFCE7),
    timerWarn: Color(0xFFFBBF24),
    timerWarnText: Color(0xFF451A03),
    timerLate: Color(0xFFF87171),
    timerLateText: Color(0xFF450A0A),
    highlightFlash: Color(0x448A84FF),
  );

  static PosColors of(BuildContext context) =>
      Theme.of(context).extension<PosColors>() ?? (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  PosColors copyWith({
    Color? checkPaper,
    Color? checkHeader,
    Color? checkFooter,
    Color? floorCanvas,
    Color? floorGridDot,
    Color? roomFill,
    Color? roomBorder,
    Color? freeTable,
    Color? freeTableBorder,
    Color? freeTableText,
    Color? seated,
    Color? seatedBorder,
    Color? seatedText,
    Color? waiting,
    Color? waitingBorder,
    Color? waitingText,
    Color? fired,
    Color? firedBorder,
    Color? firedText,
    Color? timerWarn,
    Color? timerWarnText,
    Color? timerLate,
    Color? timerLateText,
    Color? highlightFlash,
  }) => PosColors(
    checkPaper: checkPaper ?? this.checkPaper,
    checkHeader: checkHeader ?? this.checkHeader,
    checkFooter: checkFooter ?? this.checkFooter,
    floorCanvas: floorCanvas ?? this.floorCanvas,
    floorGridDot: floorGridDot ?? this.floorGridDot,
    roomFill: roomFill ?? this.roomFill,
    roomBorder: roomBorder ?? this.roomBorder,
    freeTable: freeTable ?? this.freeTable,
    freeTableBorder: freeTableBorder ?? this.freeTableBorder,
    freeTableText: freeTableText ?? this.freeTableText,
    seated: seated ?? this.seated,
    seatedBorder: seatedBorder ?? this.seatedBorder,
    seatedText: seatedText ?? this.seatedText,
    waiting: waiting ?? this.waiting,
    waitingBorder: waitingBorder ?? this.waitingBorder,
    waitingText: waitingText ?? this.waitingText,
    fired: fired ?? this.fired,
    firedBorder: firedBorder ?? this.firedBorder,
    firedText: firedText ?? this.firedText,
    timerWarn: timerWarn ?? this.timerWarn,
    timerWarnText: timerWarnText ?? this.timerWarnText,
    timerLate: timerLate ?? this.timerLate,
    timerLateText: timerLateText ?? this.timerLateText,
    highlightFlash: highlightFlash ?? this.highlightFlash,
  );

  @override
  PosColors lerp(ThemeExtension<PosColors>? other, double t) {
    if (other is! PosColors) return this;
    return PosColors(
      checkPaper: Color.lerp(checkPaper, other.checkPaper, t)!,
      checkHeader: Color.lerp(checkHeader, other.checkHeader, t)!,
      checkFooter: Color.lerp(checkFooter, other.checkFooter, t)!,
      floorCanvas: Color.lerp(floorCanvas, other.floorCanvas, t)!,
      floorGridDot: Color.lerp(floorGridDot, other.floorGridDot, t)!,
      roomFill: Color.lerp(roomFill, other.roomFill, t)!,
      roomBorder: Color.lerp(roomBorder, other.roomBorder, t)!,
      freeTable: Color.lerp(freeTable, other.freeTable, t)!,
      freeTableBorder: Color.lerp(freeTableBorder, other.freeTableBorder, t)!,
      freeTableText: Color.lerp(freeTableText, other.freeTableText, t)!,
      seated: Color.lerp(seated, other.seated, t)!,
      seatedBorder: Color.lerp(seatedBorder, other.seatedBorder, t)!,
      seatedText: Color.lerp(seatedText, other.seatedText, t)!,
      waiting: Color.lerp(waiting, other.waiting, t)!,
      waitingBorder: Color.lerp(waitingBorder, other.waitingBorder, t)!,
      waitingText: Color.lerp(waitingText, other.waitingText, t)!,
      fired: Color.lerp(fired, other.fired, t)!,
      firedBorder: Color.lerp(firedBorder, other.firedBorder, t)!,
      firedText: Color.lerp(firedText, other.firedText, t)!,
      timerWarn: Color.lerp(timerWarn, other.timerWarn, t)!,
      timerWarnText: Color.lerp(timerWarnText, other.timerWarnText, t)!,
      timerLate: Color.lerp(timerLate, other.timerLate, t)!,
      timerLateText: Color.lerp(timerLateText, other.timerLateText, t)!,
      highlightFlash: Color.lerp(highlightFlash, other.highlightFlash, t)!,
    );
  }
}

/// Material 3 Expressive palette specification (`expressiveLightColorScheme` with tone-30 `on*Container` inks).
@immutable
class _PaletteSpec {
  const _PaletteSpec({
    required this.seed,
    required this.lightPrimary,
    required this.lightPrimaryContainer,
    required this.lightOnPrimaryContainer,
    required this.lightSecondary,
    required this.lightSecondaryContainer,
    required this.lightOnSecondaryContainer,
    required this.lightTertiary,
    required this.lightTertiaryContainer,
    required this.lightOnTertiaryContainer,
    required this.lightSurfaces,
    required this.darkPrimary,
    required this.darkSecondary,
    required this.darkTertiary,
    required this.darkSurfaces,
    required this.lightPos,
    required this.darkPos,
  });

  final Color seed;
  final Color lightPrimary;
  final Color lightPrimaryContainer;
  final Color lightOnPrimaryContainer;
  final Color lightSecondary;
  final Color lightSecondaryContainer;
  final Color lightOnSecondaryContainer;
  final Color lightTertiary;
  final Color lightTertiaryContainer;
  final Color lightOnTertiaryContainer;
  final (Color surface, Color lowest, Color low, Color mid, Color high, Color highest) lightSurfaces;

  final Color darkPrimary;
  final Color darkSecondary;
  final Color darkTertiary;
  final (Color surface, Color lowest, Color low, Color mid, Color high, Color highest) darkSurfaces;

  final PosColors lightPos;
  final PosColors darkPos;
}

const _palettes = <String, _PaletteSpec>{
  'indigo': _PaletteSpec(
    seed: Color(0xFF4B44E0),
    lightPrimary: Color(0xFF4B44E0),
    lightPrimaryContainer: Color(0xFFE2DFFF),
    lightOnPrimaryContainer: Color(0xFF2D23B0),
    lightSecondary: Color(0xFF565882),
    lightSecondaryContainer: Color(0xFFE0E0FF),
    lightOnSecondaryContainer: Color(0xFF3D3F67),
    lightTertiary: Color(0xFFA82558),
    lightTertiaryContainer: Color(0xFFFFD9E2),
    lightOnTertiaryContainer: Color(0xFF7D093D),
    lightSurfaces: (
      Color(0xFFF7F8FE),
      Color(0xFFFFFFFF),
      Color(0xFFEFF1FC),
      Color(0xFFE9ECF9),
      Color(0xFFE3E6F5),
      Color(0xFFDDE1F0),
    ),
    darkPrimary: Color(0xFFC3C0FF),
    darkSecondary: Color(0xFFC2C3EB),
    darkTertiary: Color(0xFFFFB1C8),
    darkSurfaces: (
      Color(0xFF11131C),
      Color(0xFF0B0D14),
      Color(0xFF181A25),
      Color(0xFF1D202D),
      Color(0xFF272A38),
      Color(0xFF323545),
    ),
    lightPos: PosColors.light,
    darkPos: PosColors.dark,
  ),
  'terracotta': _PaletteSpec(
    seed: Color(0xFFB43628),
    lightPrimary: Color(0xFFB43628),
    lightPrimaryContainer: Color(0xFFFFDAD5),
    lightOnPrimaryContainer: Color(0xFF872015),
    lightSecondary: Color(0xFF775650),
    lightSecondaryContainer: Color(0xFFFFDAD4),
    lightOnSecondaryContainer: Color(0xFF5C3F3A),
    lightTertiary: Color(0xFF23664E),
    lightTertiaryContainer: Color(0xFFACF0D2),
    lightOnTertiaryContainer: Color(0xFF054E37),
    lightSurfaces: (
      Color(0xFFFCF8F6),
      Color(0xFFFFFFFF),
      Color(0xFFF6F1EE),
      Color(0xFFF0EAE6),
      Color(0xFFEAE3DF),
      Color(0xFFE4DDD8),
    ),
    darkPrimary: Color(0xFFFFB4AA),
    darkSecondary: Color(0xFFE7BDB5),
    darkTertiary: Color(0xFF90D4B7),
    darkSurfaces: (
      Color(0xFF181413),
      Color(0xFF120E0D),
      Color(0xFF201B19),
      Color(0xFF251F1D),
      Color(0xFF302927),
      Color(0xFF3B3431),
    ),
    lightPos: PosColors(
      checkPaper: Color(0xFFFFFDF9),
      checkHeader: Color(0xFFF3ECE1),
      checkFooter: Color(0xFFF6F0E6),
      floorCanvas: Color(0xFFF4EFE6),
      floorGridDot: Color(0xFFD8CFC2),
      roomFill: Color(0xC2FFFFFF),
      roomBorder: Color(0xFFD5CBBF),
      freeTable: Color(0xFFFFFFFF),
      freeTableBorder: Color(0xFFC8BEB0),
      freeTableText: Color(0xFF2D2621),
      seated: Color(0xFFDBEAFE),
      seatedBorder: Color(0xFF3B82F6),
      seatedText: Color(0xFF1E3A8A),
      waiting: Color(0xFFFEF3C7),
      waitingBorder: Color(0xFFD97706),
      waitingText: Color(0xFF78350F),
      fired: Color(0xFFDCFCE7),
      firedBorder: Color(0xFF16A34A),
      firedText: Color(0xFF14532D),
      timerWarn: Color(0xFFF59E0B),
      timerWarnText: Color(0xFF451A03),
      timerLate: Color(0xFFDC2626),
      timerLateText: Color(0xFFFFFFFF),
      highlightFlash: Color(0x33B43628),
    ),
    darkPos: PosColors(
      checkPaper: Color(0xFF1F1C19),
      checkHeader: Color(0xFF2B2622),
      checkFooter: Color(0xFF27221E),
      floorCanvas: Color(0xFF141210),
      floorGridDot: Color(0xFF2E2A26),
      roomFill: Color(0x881E1B18),
      roomBorder: Color(0xFF3D3731),
      freeTable: Color(0xFF2A2622),
      freeTableBorder: Color(0xFF4A433C),
      freeTableText: Color(0xFFEDE6DF),
      seated: Color(0xFF1E3A5F),
      seatedBorder: Color(0xFF60A5FA),
      seatedText: Color(0xFFDBEAFE),
      waiting: Color(0xFF452C0C),
      waitingBorder: Color(0xFFFBBF24),
      waitingText: Color(0xFFFEF3C7),
      fired: Color(0xFF143D27),
      firedBorder: Color(0xFF4ADE80),
      firedText: Color(0xFFDCFCE7),
      timerWarn: Color(0xFFFBBF24),
      timerWarnText: Color(0xFF451A03),
      timerLate: Color(0xFFF87171),
      timerLateText: Color(0xFF450A0A),
      highlightFlash: Color(0x44FF8A7A),
    ),
  ),
  'emerald': _PaletteSpec(
    seed: Color(0xFF136C4B),
    lightPrimary: Color(0xFF136C4B),
    lightPrimaryContainer: Color(0xFFB6F3D3),
    lightOnPrimaryContainer: Color(0xFF005136),
    lightSecondary: Color(0xFF4C6357),
    lightSecondaryContainer: Color(0xFFCEE9DA),
    lightOnSecondaryContainer: Color(0xFF354B40),
    lightTertiary: Color(0xFF3B6472),
    lightTertiaryContainer: Color(0xFFBFE9F9),
    lightOnTertiaryContainer: Color(0xFF214C59),
    lightSurfaces: (
      Color(0xFFF5FBF7),
      Color(0xFFFFFFFF),
      Color(0xFFEFF5F1),
      Color(0xFFE9F0EB),
      Color(0xFFE3EAE5),
      Color(0xFFDDE5DF),
    ),
    darkPrimary: Color(0xFF9BD6B8),
    darkSecondary: Color(0xFFB3CCBE),
    darkTertiary: Color(0xFFA3CDDD),
    darkSurfaces: (
      Color(0xFF0F1512),
      Color(0xFF0A0F0D),
      Color(0xFF171D1A),
      Color(0xFF1B211E),
      Color(0xFF252B28),
      Color(0xFF303633),
    ),
    lightPos: PosColors.light,
    darkPos: PosColors.dark,
  ),
  'ocean': _PaletteSpec(
    seed: Color(0xFF006492),
    lightPrimary: Color(0xFF006492),
    lightPrimaryContainer: Color(0xFFCAE6FF),
    lightOnPrimaryContainer: Color(0xFF004B6F),
    lightSecondary: Color(0xFF4F606E),
    lightSecondaryContainer: Color(0xFFD3E5F5),
    lightOnSecondaryContainer: Color(0xFF384956),
    lightTertiary: Color(0xFF64558F),
    lightTertiaryContainer: Color(0xFFE8DDFF),
    lightOnTertiaryContainer: Color(0xFF4C3E76),
    lightSurfaces: (
      Color(0xFFF6FAFE),
      Color(0xFFFFFFFF),
      Color(0xFFEFF4F9),
      Color(0xFFE9EEF4),
      Color(0xFFE3E8EF),
      Color(0xFFDDE3EA),
    ),
    darkPrimary: Color(0xFF8ECDFF),
    darkSecondary: Color(0xFFB7C9D8),
    darkTertiary: Color(0xFFCFBCFF),
    darkSurfaces: (
      Color(0xFF0F1418),
      Color(0xFF0A0E12),
      Color(0xFF171C20),
      Color(0xFF1B2025),
      Color(0xFF252B30),
      Color(0xFF30353B),
    ),
    lightPos: PosColors.light,
    darkPos: PosColors.dark,
  ),
  'rose': _PaletteSpec(
    seed: Color(0xFF9E2A5B),
    lightPrimary: Color(0xFF9E2A5B),
    lightPrimaryContainer: Color(0xFFFFD9E3),
    lightOnPrimaryContainer: Color(0xFF7D0E43),
    lightSecondary: Color(0xFF74565E),
    lightSecondaryContainer: Color(0xFFFFD9E2),
    lightOnSecondaryContainer: Color(0xFF5A3F47),
    lightTertiary: Color(0xFF7B5733),
    lightTertiaryContainer: Color(0xFFFFDCC0),
    lightOnTertiaryContainer: Color(0xFF60401E),
    lightSurfaces: (
      Color(0xFFFFF8F9),
      Color(0xFFFFFFFF),
      Color(0xFFF9F1F3),
      Color(0xFFF3EBED),
      Color(0xFFEDE5E7),
      Color(0xFFE7DFE1),
    ),
    darkPrimary: Color(0xFFFFB0C9),
    darkSecondary: Color(0xFFE2BDC6),
    darkTertiary: Color(0xFFEEBD92),
    darkSurfaces: (
      Color(0xFF181114),
      Color(0xFF120C0E),
      Color(0xFF21191C),
      Color(0xFF251D20),
      Color(0xFF30272A),
      Color(0xFF3B3235),
    ),
    lightPos: PosColors.light,
    darkPos: PosColors.dark,
  ),
};

/// Material 3 Expressive themes for the POS terminal (`m3.material.io`).
abstract final class PosTheme {
  static const tabular = [FontFeature.tabularFigures()];

  /// Swatch color for each palette key in `Settings.paletteChoices`.
  static Color swatchOf(String palette) => (_palettes[palette] ?? _palettes['indigo']!).seed;

  /// [highContrast] is a staff member's own setting: black-on-white text, darker outlines and thicker
  /// borders, for a bright room or tired eyes. [palette] selects the Material 3 Expressive color seed.
  static ThemeData light({bool highContrast = false, String palette = 'indigo'}) =>
      _kept(Brightness.light, highContrast: highContrast, palette: palette);

  static ThemeData dark({bool highContrast = false, String palette = 'indigo'}) =>
      _kept(Brightness.dark, highContrast: highContrast, palette: palette);

  /// Each look, built once. The app is built again whenever somebody signs in, signs out or locks the
  /// screen, and a look built again is never equal to the one before (it holds functions), so the whole app
  /// spent 200 ms animating from the look it had to the same look (audit of 2026-12-24, part 4). There are
  /// five palettes, two brightnesses and two contrasts: at most twenty, and a terminal uses two or four.
  static final _looks = <(Brightness, bool, String, TargetPlatform), ThemeData>{};

  /// Lets go of the looks kept, so the next one asked for is built by the code as it is now: for a
  /// developer's hot reload ([State.reassemble] of the app), which keeps what a program has in memory.
  static void forget() => _looks.clear();

  static ThemeData _kept(Brightness brightness, {required bool highContrast, required String palette}) =>
      // (a look takes the system it is built on with it, which a test changes between two looks)
      _looks[(brightness, highContrast, _palettes.containsKey(palette) ? palette : 'indigo', defaultTargetPlatform)] ??=
          _build(brightness, highContrast: highContrast, palette: palette);

  static ThemeData _build(Brightness brightness, {bool highContrast = false, String palette = 'indigo'}) {
    final isDark = brightness == Brightness.dark;
    final spec = _palettes[palette] ?? _palettes['indigo']!;
    final strongLine = isDark ? const Color(0xFFA0A4B8) : const Color(0xFF505468);
    final surfaces = isDark ? spec.darkSurfaces : spec.lightSurfaces;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: spec.seed,
      brightness: brightness,
      primary: isDark ? spec.darkPrimary : spec.lightPrimary,
      primaryContainer: isDark ? null : spec.lightPrimaryContainer,
      onPrimaryContainer: isDark ? null : spec.lightOnPrimaryContainer,
      secondary: isDark ? spec.darkSecondary : spec.lightSecondary,
      secondaryContainer: isDark ? null : spec.lightSecondaryContainer,
      onSecondaryContainer: isDark ? null : spec.lightOnSecondaryContainer,
      tertiary: isDark ? spec.darkTertiary : spec.lightTertiary,
      tertiaryContainer: isDark ? null : spec.lightTertiaryContainer,
      onTertiaryContainer: isDark ? null : spec.lightOnTertiaryContainer,
      errorContainer: isDark ? null : const Color(0xFFFFDAD6),
      onErrorContainer: isDark ? null : const Color(0xFF8C1D18),
      surface: surfaces.$1,
      onSurface: highContrast ? (isDark ? Colors.white : Colors.black) : null,
      onSurfaceVariant: highContrast ? (isDark ? const Color(0xFFF0F2FA) : const Color(0xFF181A24)) : null,
      outline: highContrast ? strongLine : null,
      surfaceContainerLowest: surfaces.$2,
      surfaceContainerLow: surfaces.$3,
      surfaceContainer: surfaces.$4,
      surfaceContainerHigh: surfaces.$5,
      surfaceContainerHighest: surfaces.$6,
    );
    final posColors = (isDark ? spec.darkPos : spec.lightPos).copyWith(
      floorCanvas: isDark ? surfaces.$1 : surfaces.$3,
      checkPaper: isDark ? surfaces.$3 : surfaces.$2,
      checkHeader: isDark ? surfaces.$5 : surfaces.$4,
      checkFooter: isDark ? surfaces.$4 : surfaces.$3,
      highlightFlash: baseScheme.primary.withValues(alpha: isDark ? 0.28 : 0.20),
    );
    final lineWidth = highContrast ? 1.8 : 1.0;
    final textTheme = Typography.material2021().black.apply(
      bodyColor: baseScheme.onSurface,
      displayColor: baseScheme.onSurface,
    );

    // M3 Expressive button shape morphing: full stadium pill at rest (`28dp`), morphing smoothly into a
    // crisp `10dp` rounded square while pressed (`m3.material.io/styles/shape/shape-morph`).
    OutlinedBorder morphingButtonShape(Set<WidgetState> states, {BorderSide side = BorderSide.none}) {
      final radius = states.contains(WidgetState.pressed) ? 10.0 : 28.0;
      return RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: side);
    }

    return ThemeData(
      useMaterial3: true,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: baseScheme.surface,
      textTheme: textTheme.copyWith(
        headlineMedium: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
        headlineSmall: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        titleLarge: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.1),
        titleSmall: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.1),
      ),
      extensions: [
        highContrast
            ? posColors.copyWith(
                freeTableBorder: strongLine,
                roomBorder: strongLine,
                freeTableText: baseScheme.onSurface,
                floorGridDot: baseScheme.outlineVariant,
              )
            : posColors,
      ],
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 2,
        surfaceTintColor: baseScheme.surfaceTint,
        centerTitle: false,
        backgroundColor: baseScheme.surface,
        foregroundColor: baseScheme.onSurface,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: baseScheme.onSurface,
          fontWeight: FontWeight.w800,
          fontSize: 20,
          letterSpacing: -0.3,
        ),
        shape: Border(bottom: BorderSide(color: baseScheme.outlineVariant.withValues(alpha: 0.6), width: 1)),
      ),
      // (tapped twice, the arrow back is one step back)
      actionIconTheme: const ActionIconThemeData(backButtonIconBuilder: ArrowBack.sign),
      cardTheme: CardThemeData(
        elevation: 0,
        color: baseScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          // M3 Expressive largeIncreased (20dp) default container radius
          borderRadius: BorderRadius.circular(20),
          side: highContrast ? BorderSide(color: strongLine, width: lineWidth) : BorderSide.none,
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        iconColor: baseScheme.onSurfaceVariant,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: highContrast ? strongLine : baseScheme.outlineVariant, width: lineWidth),
        selectedColor: baseScheme.primaryContainer,
        backgroundColor: baseScheme.surfaceContainerLow,
        labelStyle: textTheme.labelLarge?.copyWith(color: baseScheme.onSurface),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          color: baseScheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
        ),
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: baseScheme.primaryContainer,
          selectedForegroundColor: baseScheme.onPrimaryContainer,
          foregroundColor: baseScheme.onSurfaceVariant,
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          side: BorderSide(color: highContrast ? strongLine : baseScheme.outlineVariant, width: lineWidth),
          shape: const StadiumBorder(),
        ),
      ),
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(baseScheme.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        constraints: const BoxConstraints(minHeight: 44, maxHeight: 48),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
        shape: WidgetStatePropertyAll(
          StadiumBorder(
            side: highContrast ? BorderSide(color: strongLine, width: lineWidth) : BorderSide.none,
          ),
        ),
        hintStyle: WidgetStatePropertyAll(textTheme.bodyMedium?.copyWith(color: baseScheme.onSurfaceVariant)),
        textStyle: WidgetStatePropertyAll(textTheme.bodyMedium?.copyWith(color: baseScheme.onSurface)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: baseScheme.surfaceContainerLow,
        indicatorColor: baseScheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: baseScheme.onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: baseScheme.onSurfaceVariant),
        selectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: baseScheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: textTheme.labelMedium?.copyWith(color: baseScheme.onSurfaceVariant),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 22, vertical: 12)),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
          shape: WidgetStateProperty.resolveWith(morphingButtonShape),
          animationDuration: PosMotion.fastDuration,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
          shape: WidgetStateProperty.resolveWith(
            (states) => morphingButtonShape(
              states,
              side: BorderSide(
                color: states.contains(WidgetState.pressed)
                    ? baseScheme.primary
                    : (highContrast ? strongLine : baseScheme.outlineVariant),
                width: lineWidth,
              ),
            ),
          ),
          animationDuration: PosMotion.fastDuration,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 44)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
          shape: WidgetStateProperty.resolveWith(morphingButtonShape),
          animationDuration: PosMotion.fastDuration,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 3,
        highlightElevation: 6,
        backgroundColor: baseScheme.primary,
        foregroundColor: baseScheme.onPrimary,
        // M3 Expressive largeIncreased (22dp) hero container radius
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: baseScheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        // The help under a field, and what is wrong with what is typed in it, are read to their end, on the
        // narrowest box in the largest type: by itself a field gives them one line and three dots
        // (docs/how-much-fits.md, "Help is never cut").
        helperMaxLines: 8,
        errorMaxLines: 8,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: baseScheme.outlineVariant, width: lineWidth),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: baseScheme.outlineVariant, width: lineWidth),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: baseScheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: baseScheme.primary, width: 2.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: baseScheme.error, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: baseScheme.error, width: 2.0),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: baseScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        // How far a box stays from the edge of the screen and how wide it is at the most, said once for all of
        // them (docs/one-look.md, "A box has one shape"). A phone's box has the phone's width; on a tablet and a
        // Mac a question is read in short lines, however long the name of the dish in its title.
        insetPadding: const EdgeInsets.all(16),
        constraints: const BoxConstraints(minWidth: 280, maxWidth: boxWidth + 48),
        // M3 Expressive extraLargeIncreased (32dp) dialog shape
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(32),
          side: highContrast ? BorderSide(color: strongLine, width: lineWidth) : BorderSide.none,
        ),
        titleTextStyle: textTheme.headlineSmall?.copyWith(
          color: baseScheme.onSurface,
          fontWeight: FontWeight.w800,
          fontSize: 21,
          letterSpacing: -0.3,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: baseScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(color: baseScheme.outlineVariant, thickness: lineWidth, space: 1),
    );
  }
}

/// What the device's calendar for some days is built in (`showDateRangePicker`): its months have the whole window,
/// as a picture has ([pictureBox]).
Widget wholeWindow(BuildContext context, Widget? child) {
  final theme = Theme.of(context);
  return Theme(
    data: theme.copyWith(dialogTheme: theme.dialogTheme.copyWith(constraints: pictureBox)),
    child: child!,
  );
}

/// The colours of a category tile: the hue the menu gives the category (`#RRGGBB`), or one from a vibrant
/// Material 3 Expressive palette by its position, set light or dark for the theme so the name stays readable.
({Color fill, Color border, Color text}) categoryTint(ColorScheme scheme, {String? hex, required int index}) {
  const hues = [248.0, 14.0, 162.0, 336.0, 38.0, 198.0, 282.0, 96.0, 312.0, 222.0];
  final given = parseHexColor(hex);
  final hue = given == null ? hues[index % hues.length] : HSLColor.fromColor(given).hue;
  final saturation = given == null ? 0.56 : HSLColor.fromColor(given).saturation.clamp(0.32, 0.75);
  final dark = scheme.brightness == Brightness.dark;
  return (
    fill: HSLColor.fromAHSL(1, hue, saturation, dark ? 0.22 : 0.90).toColor(),
    border: HSLColor.fromAHSL(1, hue, saturation, dark ? 0.48 : 0.62).toColor(),
    text: HSLColor.fromAHSL(1, hue, dark ? 0.42 : 0.58, dark ? 0.92 : 0.22).toColor(),
  );
}

/// `#RRGGBB` or `RRGGBB` as a colour; null for anything else.
Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  final digits = hex.trim().replaceFirst('#', '');
  if (digits.length != 6) return null;
  final value = int.tryParse(digits, radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

/// Tactile Material 3 Expressive press-scale feedback using a passive [Listener] and [PosMotion.fastSpatial]
/// spring physics so it never competes with child gestures ([InkWell], long-press, or scroll drags). On a
/// device set to reduce motion what is pressed keeps its size: the ink under the finger says it was touched.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = 0.95,
    this.duration = PosMotion.fastDuration,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;
  final Duration duration;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;

  void _set(bool down) {
    if (!widget.enabled || _down == down || !mounted) return;
    setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !MediaQuery.disableAnimationsOf(context) ? widget.pressedScale : 1.0,
        duration: widget.duration,
        curve: _down ? PosMotion.effects : PosMotion.fastSpatial,
        child: widget.child,
      ),
    );
  }
}

/// The ink of good news on the page's own ground, for a tick or for words: the green of a dish that is with the
/// kitchen, dark on a light page and light on a dark one. It is the same green in every palette, as the amber
/// of [markedInk] and the red of trouble are the same everywhere; a palette's third colour says nothing
/// (docs/one-look.md, "What a colour says").
Color goodInk(BuildContext context) {
  final colors = PosColors.of(context);
  return Theme.of(context).brightness == Brightness.dark ? colors.firedBorder : colors.firedText;
}

/// The ink of words a manager is to look at, on the page's own ground: the amber of a table that waits,
/// dark on a light page and light on a dark one. The words say what is wrong themselves (a food cost over
/// the one aimed for); the ink only helps the eye find them.
Color markedInk(BuildContext context) {
  final colors = PosColors.of(context);
  return Theme.of(context).brightness == Brightness.dark ? colors.waitingBorder : colors.waitingText;
}

/// On a phone the name of a page stands right beside the arrow back, 56 from the edge, as Material draws it, and
/// may go on to the first button. A bar leaves 16 more on both sides by itself: on the smallest phone that is all
/// the room that four buttons leave the name (docs/how-much-fits.md, "A top bar on a phone").
class _NameByTheArrow extends StatelessWidget {
  const _NameByTheArrow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // (a page nothing is under has no arrow: its name keeps off the edge. The page stands in a Theme either way,
    // so that it stays what it is when its window gets narrower)
    final close = compact(context) && (ModalRoute.canPopOf(context) ?? false);
    return Theme(
      data: close ? theme.copyWith(appBarTheme: theme.appBarTheme.copyWith(titleSpacing: 0)) : theme,
      child: child,
    );
  }
}

/// The way a screen comes in and leaves (docs/one-look.md, docs/motion.md): every screen the app pushes is
/// pushed with this, so a screen opened from a report arrives as one opened from the home screen does.
///
/// It comes out of what was touched to open it, a row, a table or a button ([OpenedFrom]): its edges go from
/// that thing's to the screen's, and it fades in on the way. Going back it goes into the same thing again,
/// wherever that stands by then, which says where to find it the next time. A screen nothing was touched for,
/// or whose opener is gone by the time it leaves (a check that was paid is off its list), rises a little and
/// fades in, and sinks and fades out. Nothing under it moves either way.
///
/// A device set to reduce motion gets the screen at once, with nothing moving (docs/nothing-shifts.md,
/// "Motion").
class PosPageRoute<T> extends PageRouteBuilder<T> {
  PosPageRoute({required WidgetBuilder builder, super.settings, super.fullscreenDialog})
    : super(
        transitionDuration: PosMotion.defaultDuration,
        reverseTransitionDuration: const Duration(milliseconds: 240),
        // (a wheel turned beside the screen's list moves it, and a phone's camera cuts nothing off it:
        // docs/window-size.md)
        pageBuilder: (context, _, _) => BetweenTheSides(
          child: WheelBesideAList(child: _NameByTheArrow(child: builder(context))),
        ),
      );

  RenderBox? _opener; // what was touched to open this screen, while it is on the screen under it
  Rect? _from; // where that stood when it was last looked for, in the navigator's own measure

  /// Where the opener stands now; where it stood last while it cannot be measured (it is under a screen that
  /// covers it, and laid out again in the first frame it shows).
  Rect? _where() {
    final opener = _opener;
    final room = navigator?.context.findRenderObject();
    if (opener == null || !opener.attached || !opener.hasSize || room is! RenderBox || !room.hasSize) return _from;
    final drawn = MatrixUtils.transformRect(opener.getTransformTo(null), Offset.zero & opener.size);
    final rect = room.globalToLocal(drawn.topLeft) & drawn.size;
    if (!rect.isFinite || rect.isEmpty || !(Offset.zero & room.size).overlaps(rect)) return _from;
    return _from = rect;
  }

  @override
  TickerFuture didPush() {
    _opener = OpenedFrom.take();
    if (_where() == null) _opener = null;
    return super.didPush();
  }

  @override
  bool didPop(T? result) {
    // What opened it is gone: there is nothing to go back into, and it leaves as a screen nothing opened.
    if (_opener?.attached != true) {
      _opener = null;
      _from = null;
    }
    return super.didPop(result);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final fade = CurvedAnimation(parent: animation, curve: PosMotion.effects);
    final move = CurvedAnimation(parent: animation, curve: PosMotion.defaultSpatial, reverseCurve: Curves.easeInCubic);
    final faded = FadeTransition(opacity: fade, child: child);
    final ground = Theme.of(context).scaffoldBackgroundColor;
    if (_from == null) {
      return SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.045), end: Offset.zero).animate(move),
        child: faded,
      );
    }
    return AnimatedBuilder(
      animation: move,
      builder: (context, page) {
        final from = _where();
        if (from == null) return page!;
        // (the spring runs a touch past its end: the screen stops at its own edges instead)
        final t = move.value.clamp(0.0, 1.0);
        final round = BorderRadius.circular(16 * (1 - t));
        final shade = Colors.black.withValues(alpha: 0.24 * (1 - t));
        final under = ground.withValues(alpha: (animation.value * 8).clamp(0.0, 1.0));
        // The screen's own edges are the room it is given now, read as it is laid out, never a size kept
        // from when it opened: a window made larger or smaller afterwards takes the screen with it
        // (docs/window-size.md).
        return LayoutBuilder(
          builder: (context, room) {
            final all = Offset.zero & room.biggest;
            final now = Rect.lerp(from, all, t)!;
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: now,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: round,
                        boxShadow: [BoxShadow(color: shade, blurRadius: 28, offset: const Offset(0, 8))],
                      ),
                    ),
                  ),
                ),
                // The screen is laid out once, at its own size, and drawn smaller: its top left corner on
                // the opener's, as wide as the edges are apart, and cut off where they are. It stands on a
                // ground of its own that is there almost at once, so that what is under it never shows
                // through its words while they fade in.
                Positioned.fromRect(
                  rect: now,
                  child: ClipRRect(
                    borderRadius: round,
                    child: ColoredBox(
                      color: under,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: all.width,
                        maxWidth: all.width,
                        minHeight: all.height,
                        maxHeight: all.height,
                        child: Transform.scale(
                          scale: all.width > 0 ? now.width / all.width : 1,
                          alignment: Alignment.topLeft,
                          child: page,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
      child: faded,
    );
  }
}
