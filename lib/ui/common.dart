import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/mail_api.dart';
import '../l10n.dart';
import '../models/mail_models.dart';
import '../theme.dart';

/// Width breakpoints: phone (single pane), tablet (list + reader), wide tablet
/// (folders + list + reader).
const double kSplitBreakpoint = 720;
const double kWideBreakpoint = 1100;

String folderLabel(MailboxFolder f) => switch (f.kind) {
  FolderKind.inbox => tr('folderInbox'),
  FolderKind.drafts => tr('folderDrafts'),
  FolderKind.sent => tr('folderSent'),
  FolderKind.archive => tr('folderArchive'),
  FolderKind.junk => tr('folderJunk'),
  FolderKind.trash => tr('folderTrash'),
  _ => f.name,
};

IconData folderIcon(MailboxFolder f) => switch (f.kind) {
  FolderKind.inbox => Icons.inbox_outlined,
  FolderKind.smart => Icons.label_outline,
  FolderKind.drafts => Icons.drafts_outlined,
  FolderKind.sent => Icons.send_outlined,
  FolderKind.archive => Icons.archive_outlined,
  FolderKind.junk => Icons.report_gmailerrorred_outlined,
  FolderKind.trash => Icons.delete_outline,
  FolderKind.other => Icons.folder_outlined,
};

/// Icon for an attachment by MIME type, falling back to the file extension.
IconData attachmentIcon(String contentType, String filename) {
  final t = contentType.toLowerCase();
  final n = filename.toLowerCase();
  bool ext(List<String> list) => list.any((e) => n.endsWith('.$e'));
  if (t.startsWith('image/') ||
      ext(['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'svg'])) {
    return Icons.image_outlined;
  }
  if (t.contains('pdf') || ext(['pdf'])) return Icons.picture_as_pdf_outlined;
  if (t.startsWith('audio/') || ext(['mp3', 'm4a', 'wav', 'ogg', 'flac'])) {
    return Icons.audiotrack_outlined;
  }
  if (t.startsWith('video/') || ext(['mp4', 'mov', 'mkv', 'webm'])) {
    return Icons.movie_outlined;
  }
  if (t.contains('zip') ||
      t.contains('compressed') ||
      ext(['zip', 'gz', '7z', 'rar'])) {
    return Icons.folder_zip_outlined;
  }
  if (t.contains('calendar') || ext(['ics'])) return Icons.event_outlined;
  if (t.contains('sheet') ||
      t.contains('excel') ||
      ext(['xlsx', 'xls', 'csv', 'ods'])) {
    return Icons.table_chart_outlined;
  }
  if (t.startsWith('text/') ||
      t.contains('document') ||
      t.contains('word') ||
      ext(['doc', 'docx', 'odt', 'txt', 'md', 'rtf'])) {
    return Icons.description_outlined;
  }
  return Icons.insert_drive_file_outlined;
}

String errorText(Object e) {
  if (e is MailApiException) return e.message;
  final s = e.toString();
  if (s.contains('SocketException') ||
      s.contains('ClientException') ||
      s.contains('Failed host lookup')) {
    return tr('errNetwork');
  }
  return s.replaceFirst('Exception: ', '');
}

String senderLabel(MailMessage m) {
  final s = m.sender;
  if (s == null || s.isEmpty) return tr('unknownSender');
  return s.display;
}

String subjectLabel(MailMessage m) =>
    m.subject.isEmpty ? tr('noSubject') : m.subject;

String formatTime(BuildContext context, DateTime d) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(d),
      alwaysUse24HourFormat:
          MediaQuery.maybeAlwaysUse24HourFormatOf(context) ??
          L10n.language.value == 'de',
    );

/// How far back a list date lies, used to pick its compact label.
enum DayDistance { today, yesterday, thisWeek, thisYear, older }

DayDistance dayDistance(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(day).inHours ~/ 24;
  if (days <= 0) return DayDistance.today;
  if (days == 1) return DayDistance.yesterday;
  if (days < 7) return DayDistance.thisWeek;
  if (d.year == now.year) return DayDistance.thisYear;
  return DayDistance.older;
}

/// Compact date for list rows: time today, "Yesterday", weekday this week,
/// day+month this year, else the full short date.
String formatListDate(BuildContext context, DateTime? d, {DateTime? now}) {
  if (d == null) return '';
  final loc = MaterialLocalizations.of(context);
  final n = now ?? DateTime.now();
  switch (dayDistance(d, n)) {
    case DayDistance.today:
      return formatTime(context, d);
    case DayDistance.yesterday:
      return tr('yesterday');
    case DayDistance.thisWeek:
      return L10n.shortWeekday(d.weekday);
    case DayDistance.thisYear:
      return loc.formatShortMonthDay(d);
    case DayDistance.older:
      return loc.formatCompactDate(d);
  }
}

/// Day heading for grouped lists (calendar): Today, Tomorrow, or a full date.
String formatDayHeading(BuildContext context, DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(n.year, n.month, n.day);
  final diff = day.difference(today).inHours ~/ 24;
  if (diff == 0) return tr('today');
  if (diff == 1) return tr('tomorrow');
  if (diff == -1) return tr('yesterday');
  return MaterialLocalizations.of(context).formatFullDate(d);
}

String formatFullDate(BuildContext context, DateTime? d) {
  if (d == null) return '';
  return '${MaterialLocalizations.of(context).formatMediumDate(d)}, ${formatTime(context, d)}';
}

/// Plain (context-free) date used in reply/forward quotes.
String formatQuoteDate(DateTime? d) {
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  final time = '${two(d.hour)}:${two(d.minute)}';
  return L10n.language.value == 'de'
      ? '${two(d.day)}.${two(d.month)}.${d.year} um $time'
      : '${d.year}-${two(d.month)}-${two(d.day)} at $time';
}

/// Stable 32-bit FNV-1a hash, so a sender keeps its colour across sessions.
int stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.toLowerCase().codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// One or two letters for a monogram: first letters of the first and last
/// word of a name, or the first letter of an address' local part.
String monogram(String label) {
  final cleanLabel = label.contains('@') && !label.contains(' ')
      ? label.split('@').first
      : label;
  final all = cleanLabel
      .split(RegExp(r'[\s._\-]+'))
      .map((w) => w.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), ''))
      .where((w) => w.isNotEmpty)
      .toList();
  final named = all
      .where((w) => RegExp(r'^\p{L}', unicode: true).hasMatch(w))
      .toList();
  final words = named.isEmpty ? all : named;
  if (words.isEmpty) return '?';
  final first = words.first.characters.first.toUpperCase();
  if (words.length == 1 || label.contains('@') && !label.contains(' ')) {
    return first;
  }
  return '$first${words.last.characters.first.toUpperCase()}';
}

/// Rounded-square monogram with a stable per-sender colour.
class SenderAvatar extends StatelessWidget {
  const SenderAvatar({
    super.key,
    required this.label,
    this.seed,
    this.radius = 20,
  });

  /// Display name (or address) the letters come from.
  final String label;

  /// What picks the colour; defaults to [label]. Pass the address so the
  /// same sender keeps its colour whatever name their client sends.
  final String? seed;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final palette = MailColors.of(context).avatars;
    final key = (seed ?? '').trim().isNotEmpty ? seed! : label;
    final (bg, fg) = palette[stableHash(key) % palette.length];
    final letters = monogram(label);
    final size = radius * 2;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(size * .34),
          ),
          child: Center(
            child: MediaQuery.withNoTextScaling(
              child: Text(
                letters,
                maxLines: 1,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  letterSpacing: letters.length > 1 ? -.3 : 0,
                  fontSize: radius * (letters.length > 1 ? .72 : .85),
                  height: 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small caps caption ("eyebrow") used above sections and day groups.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.label, {super.key, this.color});
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    label.toUpperCase(),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// Centered empty / error / info state with an optional action button.
/// The icon sits on a stack of tilted "letter" cards, the app's signature
/// illustration.
class StatusView extends StatelessWidget {
  const StatusView({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.scrollable = false,
    this.tone = StatusTone.neutral,
  });

  final IconData icon;
  final String? title;
  final String message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final StatusTone tone;

  /// Wrap in a scrollable so a surrounding RefreshIndicator still works.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = tone == StatusTone.error;
    final tint = error ? scheme.errorContainer : scheme.primaryContainer;
    final onTint = error ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    Widget card(double angle, Color color, {Widget? child}) => Transform.rotate(
      angle: angle,
      child: Container(
        width: 76,
        height: 76,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(22),
        ),
        child: child,
      ),
    );
    final content = Padding(
      padding: const EdgeInsets.all(Space.xxl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 112,
              height: 104,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 8,
                    top: 18,
                    child: card(-.22, tint.withValues(alpha: .45)),
                  ),
                  Positioned(
                    right: 8,
                    top: 10,
                    child: card(.16, scheme.surfaceContainerHigh),
                  ),
                  card(0, tint, child: Icon(icon, size: 34, color: onTint)),
                ],
              ),
            ),
            const SizedBox(height: Space.xl),
            if (title != null) ...[
              Text(
                title!,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: Space.sm),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style:
                  (title == null
                          ? theme.textTheme.titleMedium
                          : theme.textTheme.bodyMedium)
                      ?.copyWith(
                        color: title == null ? null : scheme.onSurfaceVariant,
                        fontWeight: title == null ? FontWeight.w500 : null,
                      ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: Space.xl),
              error
                  ? FilledButton.icon(
                      onPressed: onAction,
                      icon: Icon(actionIcon ?? Icons.refresh),
                      label: Text(actionLabel!),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: onAction,
                      icon: Icon(actionIcon ?? Icons.refresh),
                      label: Text(actionLabel!),
                    ),
            ],
          ],
        ),
      ),
    );
    if (!scrollable) {
      return Center(child: SingleChildScrollView(child: content));
    }
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: Center(child: content),
        ),
      ),
    );
  }
}

enum StatusTone { neutral, error }

/// Rounded inline error card with a retry action (used when stale data is shown).
class InlineErrorBanner extends StatelessWidget {
  const InlineErrorBanner({
    super.key,
    required this.message,
    required this.onRetry,
    this.icon = Icons.cloud_off_outlined,
  });

  final String message;
  final VoidCallback onRetry;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.md,
        Space.xs,
        Space.md,
        Space.sm,
      ),
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(Radii.lg),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.xs,
              Space.xs,
              Space.xs,
            ),
            child: Row(
              children: [
                Icon(icon, size: 18, color: scheme.onErrorContainer),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onErrorContainer),
                  ),
                ),
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onErrorContainer,
                  ),
                  child: Text(tr('retry')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Inline form error (sign-in, composer, event editor).
class FormErrorCard extends StatelessWidget {
  const FormErrorCard({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(Radii.md + 2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 20, color: scheme.onErrorContainer),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder block used by the skeletons; painted by the [Shimmer] above it.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = Radii.sm,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;

  /// Rounded square like the monograms (kept for API compatibility).
  final bool circle;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: MailColors.of(context).skeleton,
      borderRadius: BorderRadius.circular(
        circle ? (width ?? height) * .34 : radius,
      ),
    ),
  );
}

/// A soft highlight sweeping across its child; respects "reduce motion".
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MailColors.of(context);
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value * 2.4 - .7;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              colors.skeleton,
              colors.skeletonHighlight,
              colors.skeleton,
            ],
            stops: [
              (t - .25).clamp(0.0, 1.0),
              t.clamp(0.0, 1.0),
              (t + .25).clamp(0.0, 1.0),
            ],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

/// Kept for callers that still want a gentle pulse; now a shimmer.
class Pulse extends StatelessWidget {
  const Pulse({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Shimmer(child: child);
}

/// Placeholder list shown while rows load for the first time.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 8, this.avatar = true});

  final int rows;
  final bool avatar;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('loading'),
    liveRegion: true,
    child: ExcludeSemantics(
      child: Shimmer(
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: Space.sm),
          itemCount: rows,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg + Space.xs,
              Space.md,
              Space.lg + Space.xs,
              Space.md + 2,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (avatar) ...[
                  const SkeletonBox(width: 44, height: 44, circle: true),
                  const SizedBox(width: Space.md + 2),
                ] else ...[
                  const SkeletonBox(width: 44, height: 52, radius: Radii.md),
                  const SizedBox(width: Space.md + 2),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: i.isEven ? .5 : .38,
                              child: const SkeletonBox(height: 13),
                            ),
                          ),
                          const SizedBox(width: Space.lg),
                          const SkeletonBox(width: 34, height: 10),
                        ],
                      ),
                      const SizedBox(height: Space.sm + 2),
                      FractionallySizedBox(
                        widthFactor: i % 3 == 0 ? .85 : .7,
                        child: const SkeletonBox(height: 11),
                      ),
                      const SizedBox(height: Space.sm - 1),
                      FractionallySizedBox(
                        widthFactor: i % 3 == 1 ? .55 : .78,
                        child: const SkeletonBox(height: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Fades and lifts its child in once; later items start a little later so a
/// freshly loaded list cascades. Skipped when animations are disabled.
class Entrance extends StatefulWidget {
  const Entrance({
    super.key,
    required this.child,
    this.index = 0,
    this.enabled = true,
  });
  final Widget child;
  final int index;
  final bool enabled;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final int _step = widget.index.clamp(0, 8);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 220 + _step * 30),
  );
  late final Animation<double> _a = CurvedAnimation(
    parent: _c,
    curve: Interval(
      _step * 30 / (220 + _step * 30),
      1,
      curve: Motion.emphasized,
    ),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _a,
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, .12),
        end: Offset.zero,
      ).animate(_a),
      child: widget.child,
    ),
  );
}

/// Scales its child down slightly while pressed (press feedback for cards).
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child});
  final Widget child;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => setState(() => _down = true),
    onPointerUp: (_) => setState(() => _down = false),
    onPointerCancel: (_) => setState(() => _down = false),
    child: AnimatedScale(
      scale: _down ? .97 : 1,
      duration: Motion.fast,
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// The brand glyph (assets/brand/app_icon.png).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) => Hero(
    tag: 'app-logo',
    child: Image.asset(
      'assets/brand/app_icon.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      semanticLabel: tr('appTitle'),
      errorBuilder: (_, _, _) => Icon(
        Icons.mail_outline,
        size: size * .7,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

/// Product wordmark: "noTV" in ink plus the app name.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = tr('appTitle');
    final brand = title.startsWith('noTV') ? 'noTV' : '';
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: brand,
            style: TextStyle(color: scheme.primary),
          ),
          TextSpan(text: title.substring(brand.length)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        letterSpacing: -size * .03,
        color: scheme.onSurface,
      ),
    );
  }
}

/// Soft ink wash used behind the sign-in and splash screens.
class InkWash extends StatelessWidget {
  const InkWash({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-.9, -1.05),
          radius: 1.25,
          colors: [
            scheme.primary.withValues(alpha: dark ? .22 : .13),
            scheme.primary.withValues(alpha: 0),
          ],
        ),
      ),
      child: child,
    );
  }
}

/// Shown while the stored session is checked at start-up.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: InkWash(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLogo(size: 88),
            const SizedBox(height: Space.lg),
            const Wordmark(size: 24),
            const SizedBox(height: Space.xl),
            SizedBox(
              width: 96,
              child: LinearProgressIndicator(
                minHeight: 3,
                borderRadius: BorderRadius.circular(Radii.sm),
                backgroundColor: Theme.of(context).colorScheme.primary
                    .withValues(alpha: .12),
                semanticsLabel: tr('loading'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Section caption used above grouped lists.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {super.key, this.padding, this.trailing});
  final String label;
  final EdgeInsetsGeometry? padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding:
          padding ??
          const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.sm),
      child: Row(
        children: [
          Expanded(child: Eyebrow(label)),
          ?trailing,
        ],
      ),
    ),
  );
}

/// Yes/no confirmation. [destructive] paints the confirm button in the error colour.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  IconData? icon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (c) {
      final scheme = Theme.of(c).colorScheme;
      return AlertDialog(
        icon: icon == null ? null : Icon(icon),
        title: Text(title),
        content: message == null
            ? null
            : Text(message, maxLines: 6, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(cancelLabel ?? tr('cancel')),
          ),
          destructive
              ? FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  ),
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(confirmLabel),
                )
              : FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(confirmLabel),
                ),
        ],
      );
    },
  );
  return result == true;
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showSnack(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  IconData? icon,
  bool error = false,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  final scheme = Theme.of(context).colorScheme;
  if (error) HapticFeedback.heavyImpact();
  messenger.hideCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          if (icon != null || error) ...[
            Icon(
              icon ?? Icons.error_outline,
              size: 20,
              color: error ? scheme.errorContainer : scheme.onInverseSurface,
            ),
            const SizedBox(width: Space.md),
          ],
          Expanded(child: Text(message)),
        ],
      ),
      action: action,
      duration: duration ?? const Duration(seconds: 4),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
