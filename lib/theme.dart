import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Spacing scale (4 dp grid). Use these instead of one-off paddings.
abstract final class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Corner radii. Mail uses soft rounded squares: monograms and tiles are
/// squircle-like, sheets and the dock are generously rounded.
abstract final class Radii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 28;

  /// Sender monograms (rounded square, not a circle).
  static const double avatar = 14;

  /// Pills: search field, chips, buttons, dock items.
  static const double pill = 999;
}

/// Durations for implicit animations.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Curve emphasized = Curves.easeOutCubic;
}

/// noTV Mail palette: calm and editorial, light-first with an ink-blue accent.
/// Cool paper whites in light mode, deep "night ink" navy in dark mode.
abstract final class MailPalette {
  // Ink-blue accent.
  static const Color ink = Color(0xFF2547C9);
  static const Color inkSoft = Color(0xFFDFE6FF);
  static const Color inkDeep = Color(0xFF0C1D66);
  static const Color inkNight = Color(0xFF9DB2FF);

  // Light surfaces.
  static const Color paper = Color(0xFFF6F7FB);
  static const Color sheet = Color(0xFFFFFFFF);
  static const Color hairline = Color(0xFFE2E6EE);
  static const Color text = Color(0xFF141B2D);
  static const Color textMuted = Color(0xFF5A6377);

  // Dark surfaces.
  static const Color night = Color(0xFF0B1020);
  static const Color nightSheet = Color(0xFF121829);
  static const Color nightHairline = Color(0xFF252D44);
  static const Color nightText = Color(0xFFE5E9F4);
  static const Color nightTextMuted = Color(0xFF9AA3B8);

  /// Monogram colours (background, foreground) for light mode.
  static const List<(Color, Color)> avatarsLight = [
    (Color(0xFFDCE5FF), Color(0xFF1E3A9E)),
    (Color(0xFFD3F0EC), Color(0xFF0F5E57)),
    (Color(0xFFDDF0D8), Color(0xFF2D6A27)),
    (Color(0xFFF7EACB), Color(0xFF7A5300)),
    (Color(0xFFFBE0D8), Color(0xFF9A3412)),
    (Color(0xFFF8DCE6), Color(0xFF9D1E4E)),
    (Color(0xFFE8E0FA), Color(0xFF5B33B5)),
    (Color(0xFFD6EEF8), Color(0xFF0B5A7A)),
  ];

  /// Monogram colours (background, foreground) for dark mode.
  static const List<(Color, Color)> avatarsDark = [
    (Color(0xFF23315E), Color(0xFFB9C8FF)),
    (Color(0xFF183F3C), Color(0xFF9BE2D8)),
    (Color(0xFF22402A), Color(0xFFAEDCA5)),
    (Color(0xFF45391A), Color(0xFFF2D38A)),
    (Color(0xFF4A2B22), Color(0xFFF7B9A2)),
    (Color(0xFF4A2234), Color(0xFFF5B3CA)),
    (Color(0xFF34285A), Color(0xFFD2C2FF)),
    (Color(0xFF173A4A), Color(0xFFA6DDF2)),
  ];
}

/// Extra semantic colours not covered by [ColorScheme].
@immutable
class MailColors extends ThemeExtension<MailColors> {
  const MailColors({
    required this.archive,
    required this.onArchive,
    required this.star,
    required this.skeleton,
    required this.skeletonHighlight,
    required this.dock,
    required this.avatars,
  });

  final Color archive;
  final Color onArchive;
  final Color star;
  final Color skeleton;

  /// Moving highlight of the loading shimmer.
  final Color skeletonHighlight;

  /// Background of the floating navigation dock.
  final Color dock;

  /// Monogram palette, picked by a stable hash of the sender.
  final List<(Color, Color)> avatars;

  static MailColors of(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return theme.extension<MailColors>() ??
        MailColors(
          archive: theme.colorScheme.tertiaryContainer,
          onArchive: theme.colorScheme.onTertiaryContainer,
          star: const Color(0xFFE0A000),
          skeleton: theme.colorScheme.surfaceContainerHighest,
          skeletonHighlight: theme.colorScheme.surfaceContainerLow,
          dock: theme.colorScheme.surfaceContainerHigh,
          avatars: dark ? MailPalette.avatarsDark : MailPalette.avatarsLight,
        );
  }

  @override
  MailColors copyWith({
    Color? archive,
    Color? onArchive,
    Color? star,
    Color? skeleton,
    Color? skeletonHighlight,
    Color? dock,
    List<(Color, Color)>? avatars,
  }) => MailColors(
    archive: archive ?? this.archive,
    onArchive: onArchive ?? this.onArchive,
    star: star ?? this.star,
    skeleton: skeleton ?? this.skeleton,
    skeletonHighlight: skeletonHighlight ?? this.skeletonHighlight,
    dock: dock ?? this.dock,
    avatars: avatars ?? this.avatars,
  );

  @override
  MailColors lerp(ThemeExtension<MailColors>? other, double t) {
    if (other is! MailColors) return this;
    return MailColors(
      archive: Color.lerp(archive, other.archive, t)!,
      onArchive: Color.lerp(onArchive, other.onArchive, t)!,
      star: Color.lerp(star, other.star, t)!,
      skeleton: Color.lerp(skeleton, other.skeleton, t)!,
      skeletonHighlight: Color.lerp(
        skeletonHighlight,
        other.skeletonHighlight,
        t,
      )!,
      dock: Color.lerp(dock, other.dock, t)!,
      avatars: t < .5 ? avatars : other.avatars,
    );
  }
}

class NoemtTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  /// Status/navigation bar style for edge-to-edge drawing.
  static SystemUiOverlayStyle overlayStyle(Brightness b) {
    final dark = b == Brightness.dark;
    return (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
        );
  }

  static ColorScheme scheme(Brightness b) {
    final dark = b == Brightness.dark;
    return ColorScheme.fromSeed(
      seedColor: MailPalette.ink,
      brightness: b,
    ).copyWith(
      primary: dark ? MailPalette.inkNight : MailPalette.ink,
      onPrimary: dark ? const Color(0xFF0B1A5C) : Colors.white,
      primaryContainer: dark ? const Color(0xFF22337A) : MailPalette.inkSoft,
      onPrimaryContainer: dark ? const Color(0xFFDDE4FF) : MailPalette.inkDeep,
      secondary: dark ? const Color(0xFFB4BEDA) : const Color(0xFF4A5675),
      secondaryContainer: dark
          ? const Color(0xFF1F2A4A)
          : const Color(0xFFE6EBF7),
      onSecondaryContainer: dark
          ? const Color(0xFFD5DDF7)
          : const Color(0xFF1B2A55),
      tertiary: dark ? const Color(0xFF7FD6CB) : const Color(0xFF0F766E),
      tertiaryContainer: dark
          ? const Color(0xFF16423E)
          : const Color(0xFFD3F0EC),
      onTertiaryContainer: dark
          ? const Color(0xFFB8EEE6)
          : const Color(0xFF0A4A44),
      surface: dark ? MailPalette.nightSheet : MailPalette.sheet,
      onSurface: dark ? MailPalette.nightText : MailPalette.text,
      onSurfaceVariant: dark
          ? MailPalette.nightTextMuted
          : MailPalette.textMuted,
      outline: dark ? const Color(0xFF4A5470) : const Color(0xFFB7BECC),
      outlineVariant: dark ? MailPalette.nightHairline : MailPalette.hairline,
      surfaceContainerLowest: dark ? MailPalette.night : Colors.white,
      surfaceContainerLow: dark
          ? const Color(0xFF151C2F)
          : const Color(0xFFF1F3F8),
      surfaceContainer: dark
          ? const Color(0xFF1A2136)
          : const Color(0xFFECEFF5),
      surfaceContainerHigh: dark
          ? const Color(0xFF20283F)
          : const Color(0xFFE5E9F1),
      surfaceContainerHighest: dark
          ? const Color(0xFF283149)
          : const Color(0xFFDDE2EC),
      inverseSurface: dark ? MailPalette.nightText : const Color(0xFF1C2438),
      onInverseSurface: dark ? MailPalette.text : const Color(0xFFEEF1F8),
      inversePrimary: dark ? MailPalette.ink : const Color(0xFFAFC0FF),
      shadow: dark ? Colors.black : const Color(0xFF1C2A55),
      surfaceTint: Colors.transparent,
    );
  }

  /// Editorial type scale: tight, heavy headlines and roomy body text.
  static TextTheme _text(ColorScheme scheme, Brightness b) {
    final typography = Typography.material2021();
    final base = (b == Brightness.dark ? typography.white : typography.black)
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    return base.copyWith(
      displaySmall: base.displaySmall?.copyWith(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.1,
        height: 1.1,
      ),
      headlineMedium: base.headlineMedium?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -.8,
        height: 1.15,
      ),
      headlineSmall: base.headlineSmall?.copyWith(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -.5,
        height: 1.25,
      ),
      titleLarge: base.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -.3,
      ),
      titleMedium: base.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -.1,
      ),
      titleSmall: base.titleSmall?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -.05,
      ),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.5, letterSpacing: .1),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.4, letterSpacing: .1),
      bodySmall: base.bodySmall?.copyWith(height: 1.4, letterSpacing: .15),
      labelLarge: base.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: .1,
      ),
      labelMedium: base.labelMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: .2,
      ),
      // Eyebrow captions (section headers, day groups) are set in caps.
      labelSmall: base.labelSmall?.copyWith(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    );
  }

  static ThemeData _build(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = NoemtTheme.scheme(b);
    final bg = dark ? MailPalette.night : MailPalette.paper;
    final panel = scheme.surface;
    final line = scheme.outlineVariant;
    final textTheme = _text(scheme, b);
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.md),
    );
    final pill = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.pill),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.md + 2),
      borderSide: BorderSide.none,
    );
    const buttonPadding = EdgeInsets.symmetric(
      horizontal: Space.xl,
      vertical: Space.md,
    );
    const minButton = Size(64, 48);

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      textTheme: textTheme,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      dividerColor: line,
      extensions: [
        MailColors(
          archive: dark ? const Color(0xFF1C6B5F) : const Color(0xFF0F766E),
          onArchive: Colors.white,
          star: dark ? const Color(0xFFFFC94D) : const Color(0xFFD08A00),
          skeleton: dark ? const Color(0xFF1C2338) : const Color(0xFFE7EAF1),
          skeletonHighlight: dark
              ? const Color(0xFF2A3350)
              : const Color(0xFFF6F7FB),
          dock: dark ? const Color(0xFF182035) : Colors.white,
          avatars: dark ? MailPalette.avatarsDark : MailPalette.avatarsLight,
        ),
      ],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
        systemOverlayStyle: overlayStyle(b),
      ),
      cardTheme: CardThemeData(
        color: panel,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg + 4),
          side: dark ? BorderSide(color: line) : BorderSide.none,
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: rounded,
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
        selectedColor: scheme.onPrimaryContainer,
        selectedTileColor: scheme.primaryContainer.withValues(
          alpha: dark ? .7 : 1,
        ),
        iconColor: scheme.onSurfaceVariant,
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        disabledBorder: inputBorder,
        floatingLabelStyle: TextStyle(color: scheme.primary),
        prefixIconColor: scheme.onSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.lg + 2,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: minButton,
          padding: buttonPadding,
          shape: pill,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: minButton,
          padding: buttonPadding,
          shape: pill,
          side: BorderSide(color: line),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: pill,
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        highlightElevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg + 2),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: pill,
        side: BorderSide(color: line),
        backgroundColor: panel,
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
        labelStyle: textTheme.labelLarge,
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.primary : null,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: bg,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onSurface,
        ),
        unselectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        labelType: NavigationRailLabelType.all,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
        ),
        titleTextStyle: textTheme.titleLarge,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        actionTextColor: scheme.inversePrimary,
        elevation: dark ? 0 : 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: Colors.transparent,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: scheme.onInverseSurface,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
        ),
      ),
    );
  }
}
