import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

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

/// Corner radius for cards, inputs and menus (M3E large).
abstract final class Radii {
  static const double base = M3eShape.large;
}

/// Durations for implicit animations.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 220);
  static const Curve standard = M3eMotion.emphasized;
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
  /// App accent: the seed until the account has a theme.
  static const Color accentSeed = MailPalette.postalRed;

  static AccountTheme get _fallback => AccountTheme.fallback.copyWith(seed: accentSeed);
  static final Map<ThemeData, ThemeData> _withColors = Map.identity();

  /// Material 3 Expressive themes for the account theme (fallback: the postal red accent).
  static ThemeData light([AccountTheme? t]) => _build(t ?? _fallback, Brightness.light);
  static ThemeData dark([AccountTheme? t]) => _build(t ?? _fallback, Brightness.dark);

  /// The colour scheme for a brightness (account theme or fallback).
  static ColorScheme scheme(Brightness b, [AccountTheme? t]) => NoemtM3e.scheme(t ?? _fallback, b);

  static ThemeData _build(AccountTheme t, Brightness b) {
    final base = NoemtM3e.theme(t, b);
    final hit = _withColors[base];
    if (hit != null) return hit;
    if (_withColors.length > 16) _withColors.clear();
    final cs = base.colorScheme;
    return _withColors[base] = base.copyWith(
      extensions: [
        MailColors(
          unread: cs.primary,
          stripeRed: cs.error,
          stripeBlue: cs.tertiary,
          skeleton: cs.surfaceContainerHigh,
        ),
      ],
    );
  }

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
}
