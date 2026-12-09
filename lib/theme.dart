import 'package:flutter/foundation.dart' show defaultTargetPlatform;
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

  /// Left margin of text columns; the unread marker hangs inside it.
  static const double margin = 24;
}

/// One radius family for buttons, inputs, sheets and dialogs. Lists are flat.
abstract final class Radii {
  static const double base = 10;
}

/// Durations for implicit animations.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 220);
  static const Curve standard = Curves.easeOutCubic;
}

/// noTV Mail palette: neutral paper, charcoal ink as the accent, a little
/// postal red for what needs attention. Flat colours only.
abstract final class MailPalette {
  static const Color paper = Color(0xFFFFFFFF);
  static const Color paperDark = Color(0xFF1C1C1E);

  /// Quiet surface: selected rows, inline notices, panes.
  static const Color pane = Color(0xFFF4F4F5);
  static const Color paneDark = Color(0xFF2C2C2E);

  /// Text and the accent: primary buttons, selection.
  static const Color charcoal = Color(0xFF1F2023);
  static const Color charcoalDark = Color(0xFFECECEE);

  /// Secondary text and icons.
  static const Color graphite = Color(0xFF626469);
  static const Color graphiteDark = Color(0xFFA1A1A6);

  /// Unread marker, destructive actions, errors.
  static const Color postalRed = Color(0xFFC8232B);
  static const Color postalRedDark = Color(0xFFFF6B63);

  /// Blue of the air-mail stripe on the compose sheet (nowhere else).
  static const Color airmailBlue = Color(0xFF1A4C9E);
  static const Color airmailBlueDark = Color(0xFF6E9BEA);

  static const Color rule = Color(0xFFE4E4E7);
  static const Color ruleDark = Color(0xFF3A3A3C);
}

/// Semantic colours not covered by [ColorScheme].
@immutable
class MailColors extends ThemeExtension<MailColors> {
  const MailColors({
    required this.unread,
    required this.stripeRed,
    required this.stripeBlue,
    required this.skeleton,
  });

  /// The small unread marker in the list margin.
  final Color unread;

  /// The air-mail stripe on the compose sheet.
  final Color stripeRed, stripeBlue;

  /// Static placeholder lines while content loads.
  final Color skeleton;

  static MailColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<MailColors>() ??
        MailColors(
          unread: theme.colorScheme.error,
          stripeRed: theme.colorScheme.error,
          stripeBlue: MailPalette.airmailBlue,
          skeleton: theme.colorScheme.surfaceContainerHigh,
        );
  }

  @override
  MailColors copyWith({
    Color? unread,
    Color? stripeRed,
    Color? stripeBlue,
    Color? skeleton,
  }) => MailColors(
    unread: unread ?? this.unread,
    stripeRed: stripeRed ?? this.stripeRed,
    stripeBlue: stripeBlue ?? this.stripeBlue,
    skeleton: skeleton ?? this.skeleton,
  );

  @override
  MailColors lerp(ThemeExtension<MailColors>? other, double t) {
    if (other is! MailColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return MailColors(
      unread: l(unread, other.unread),
      stripeRed: l(stripeRed, other.stripeRed),
      stripeBlue: l(stripeBlue, other.stripeBlue),
      skeleton: l(skeleton, other.skeleton),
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

  /// The whole scheme is set by hand; nothing comes from a seed.
  static ColorScheme scheme(Brightness b) {
    final dark = b == Brightness.dark;
    final ground = dark ? MailPalette.paperDark : MailPalette.paper;
    final ink = dark ? MailPalette.charcoalDark : MailPalette.charcoal;
    final muted = dark ? MailPalette.graphiteDark : MailPalette.graphite;
    final pane = dark ? MailPalette.paneDark : MailPalette.pane;
    final red = dark ? MailPalette.postalRedDark : MailPalette.postalRed;
    final rule = dark ? MailPalette.ruleDark : MailPalette.rule;
    return ColorScheme(
      brightness: b,
      primary: ink,
      onPrimary: ground,
      primaryContainer: pane,
      onPrimaryContainer: ink,
      secondary: muted,
      onSecondary: ground,
      secondaryContainer: pane,
      onSecondaryContainer: ink,
      tertiary: muted,
      onTertiary: ground,
      tertiaryContainer: pane,
      onTertiaryContainer: ink,
      error: red,
      onError: ground,
      errorContainer: pane,
      onErrorContainer: ink,
      surface: ground,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerLowest: ground,
      surfaceContainerLow: dark
          ? const Color(0xFF242426)
          : const Color(0xFFF9F9FA),
      surfaceContainer: pane,
      surfaceContainerHigh: dark
          ? const Color(0xFF363638)
          : const Color(0xFFEDEDEF),
      surfaceContainerHighest: dark
          ? const Color(0xFF414143)
          : const Color(0xFFE4E4E7),
      outline: muted,
      outlineVariant: rule,
      inverseSurface: ink,
      onInverseSurface: ground,
      inversePrimary: ground,
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );
  }

  /// One system family (Roboto on Android, SF on iOS, from the platform's
  /// typography); a modest scale (12/14/16/20/28) at 400/500/600.
  static TextTheme _text(ColorScheme scheme) {
    final typography = Typography.material2021(platform: defaultTargetPlatform);
    final base = scheme.brightness == Brightness.dark
        ? typography.white
        : typography.black;
    TextStyle s(double size, FontWeight weight, {double height = 1.35}) =>
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: 0,
          color: scheme.onSurface,
        );
    return base.merge(
      TextTheme(
        displaySmall: s(28, FontWeight.w600, height: 1.2),
        headlineMedium: s(28, FontWeight.w600, height: 1.2),
        headlineSmall: s(20, FontWeight.w600, height: 1.3),
        titleLarge: s(20, FontWeight.w600, height: 1.3),
        titleMedium: s(16, FontWeight.w600),
        titleSmall: s(15, FontWeight.w500),
        bodyLarge: s(16, FontWeight.w400, height: 1.5),
        bodyMedium: s(14, FontWeight.w400, height: 1.45),
        bodySmall: s(12, FontWeight.w400, height: 1.4),
        labelLarge: s(15, FontWeight.w500, height: 1.2),
        labelMedium: s(13, FontWeight.w500, height: 1.2),
        labelSmall: s(12, FontWeight.w500, height: 1.2),
      ),
    );
  }

  static ThemeData _build(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = NoemtTheme.scheme(b);
    final text = _text(scheme);
    final bg = scheme.surface;
    final line = scheme.outlineVariant;
    final pane = scheme.surfaceContainer;
    const square = RoundedRectangleBorder();
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.base),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.base),
      borderSide: BorderSide(color: line),
    );
    const buttonPadding = EdgeInsets.symmetric(
      horizontal: Space.lg + 2,
      vertical: Space.md,
    );
    const minButton = Size(64, 48);

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      textTheme: text,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      dividerColor: line,
      highlightColor: scheme.onSurface.withValues(alpha: .05),
      splashColor: scheme.onSurface.withValues(alpha: .07),
      extensions: [
        MailColors(
          unread: scheme.error,
          stripeRed: scheme.error,
          stripeBlue: dark
              ? MailPalette.airmailBlueDark
              : MailPalette.airmailBlue,
          skeleton: dark ? const Color(0xFF2E2E30) : const Color(0xFFEDEDEF),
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
        titleTextStyle: text.titleMedium,
        systemOverlayStyle: overlayStyle(b),
      ),
      cardTheme: CardThemeData(
        color: bg,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: square,
      ),
      listTileTheme: ListTileThemeData(
        shape: square,
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.margin),
        horizontalTitleGap: Space.lg,
        minVerticalPadding: Space.md,
        selectedColor: scheme.onSurface,
        selectedTileColor: pane,
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.onSurface, width: 1.5),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        disabledBorder: inputBorder,
        labelStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        floatingLabelStyle: text.bodyMedium?.copyWith(color: scheme.onSurface),
        hintStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        prefixIconColor: scheme.onSurfaceVariant,
        suffixIconColor: scheme.onSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.lg,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: minButton,
          padding: buttonPadding,
          shape: rounded,
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.onSurface.withValues(alpha: .1),
          disabledForegroundColor: scheme.onSurface.withValues(alpha: .4),
          textStyle: text.labelLarge,
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: minButton,
          padding: buttonPadding,
          shape: rounded,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: line),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: Space.md),
          shape: rounded,
          foregroundColor: scheme.onSurface,
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: scheme.onSurface,
        ),
      ),
      iconTheme: IconThemeData(color: scheme.onSurface, size: 22),
      chipTheme: ChipThemeData(
        shape: rounded,
        side: BorderSide(color: line),
        backgroundColor: bg,
        deleteIconColor: scheme.onSurfaceVariant,
        labelStyle: text.labelMedium?.copyWith(color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.primary : pane,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.primary : line,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withValues(alpha: dark ? .5 : .3),
        elevation: 0,
        showDragHandle: true,
        dragHandleColor: line,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.base)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.base),
          side: dark ? BorderSide(color: line) : BorderSide.none,
        ),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.fixed,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        actionTextColor: scheme.onInverseSurface,
        elevation: 0,
        shape: square,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: Colors.transparent,
        circularTrackColor: Colors.transparent,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(Radii.base - 4),
        ),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: bg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.base),
          side: BorderSide(color: line),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: rounded,
        headerBackgroundColor: bg,
        headerForegroundColor: scheme.onSurface,
        dividerColor: line,
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: bg,
        elevation: 0,
        shape: rounded,
      ),
    );
  }
}
