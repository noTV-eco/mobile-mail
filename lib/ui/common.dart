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

enum StatusTone { neutral, error }

/// Empty / error / info state: a short block of text set at the reading
/// margin, one action below it. Errors carry a red rule above the title.
class StatusView extends StatelessWidget {
  const StatusView({
    super.key,
    required this.message,
    this.title,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.scrollable = false,
    this.tone = StatusTone.neutral,
  });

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
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.margin,
        Space.xxl,
        Space.margin,
        Space.xxl,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Semantics(
          liveRegion: error,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error) ...[
                Container(width: 24, height: 3, color: scheme.error),
                const SizedBox(height: Space.md),
              ],
              if (title != null) ...[
                Text(title!, style: theme.textTheme.titleLarge),
                const SizedBox(height: Space.sm),
              ],
              Text(
                message,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: title == null
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: Space.xl),
                actionIcon == null
                    ? FilledButton(
                        onPressed: onAction,
                        child: Text(actionLabel!),
                      )
                    : FilledButton.icon(
                        onPressed: onAction,
                        icon: Icon(actionIcon, size: 20),
                        label: Text(actionLabel!),
                      ),
              ],
            ],
          ),
        ),
      ),
    );
    final placed = Align(alignment: const Alignment(-1, -.35), child: content);
    if (!scrollable) return SingleChildScrollView(child: placed);
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: placed,
        ),
      ),
    );
  }
}

/// Inline error strip with a retry action (shown above stale data).
class InlineErrorBanner extends StatelessWidget {
  const InlineErrorBanner({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          border: Border(left: BorderSide(color: scheme.error, width: 3)),
        ),
        padding: const EdgeInsets.fromLTRB(
          Space.margin - 3,
          Space.xs,
          Space.sm,
          Space.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            TextButton(onPressed: onRetry, child: Text(tr('retry'))),
          ],
        ),
      ),
    );
  }
}

/// Inline form error (sign-in, composer, event editor): red rule, plain text.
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
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, 0, Space.sm),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: scheme.error, width: 3)),
        ),
        child: Text(
          message,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Static placeholder line used while content loads (no shimmer).
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: MailColors.of(context).skeleton,
      borderRadius: BorderRadius.circular(height / 2),
    ),
  );
}

/// Placeholder rows shaped like the list (sender, subject, preview lines).
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 8});

  final int rows;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('loading'),
    liveRegion: true,
    child: ExcludeSemantics(
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: Space.lg),
        itemCount: rows,
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.margin,
            Space.md,
            Space.margin,
            Space.md + Space.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: i.isEven ? .42 : .3,
                      child: const SkeletonBox(height: 12),
                    ),
                  ),
                  const SkeletonBox(width: 36, height: 10),
                ],
              ),
              const SizedBox(height: Space.sm + 2),
              FractionallySizedBox(
                widthFactor: i % 3 == 0 ? .8 : .64,
                child: const SkeletonBox(height: 10),
              ),
              const SizedBox(height: Space.sm),
              FractionallySizedBox(
                widthFactor: i % 3 == 1 ? .5 : .9,
                child: const SkeletonBox(height: 8),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The brand glyph (assets/brand/app_icon.png).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/brand/app_icon.png',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    semanticLabel: tr('appTitle'),
    errorBuilder: (_, _, _) => Icon(
      Icons.mail_outline,
      size: size * .7,
      color: Theme.of(context).colorScheme.onSurface,
    ),
  );
}

/// Shown while the stored session is checked at start-up.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLogo(size: 72),
            const SizedBox(height: Space.lg),
            Text(tr('appTitle'), style: theme.textTheme.titleMedium),
            const SizedBox(height: Space.xl),
            SizedBox(
              width: 72,
              child: LinearProgressIndicator(
                minHeight: 2,
                semanticsLabel: tr('loading'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Plain headline over a group (folders sheet, account page).
class GroupTitle extends StatelessWidget {
  const GroupTitle(this.label, {super.key, this.padding});
  final String label;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding:
          padding ??
          const EdgeInsets.fromLTRB(
            Space.margin,
            Space.xl,
            Space.margin,
            Space.sm,
          ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ),
  );
}

/// Yes/no confirmation. [destructive] paints the confirm button red.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (c) {
      final scheme = Theme.of(c).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: message == null
            ? null
            : Text(message, maxLines: 6, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
            onPressed: () => Navigator.pop(c, false),
            child: Text(cancelLabel ?? tr('cancel')),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Plain one-line notice at the bottom; errors get a red rule.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showSnack(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  bool error = false,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  if (error) HapticFeedback.heavyImpact();
  messenger.hideCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      content: error
          ? Row(
              children: [
                Container(
                  width: 3,
                  height: 18,
                  // Red that reads on the inverted snackbar ground.
                  color: Theme.of(context).brightness == Brightness.dark
                      ? MailPalette.postalRed
                      : MailPalette.postalRedDark,
                ),
                const SizedBox(width: Space.md),
                Expanded(child: Text(message)),
              ],
            )
          : Text(message),
      action: action,
      duration: duration ?? const Duration(seconds: 4),
    ),
  );
}
