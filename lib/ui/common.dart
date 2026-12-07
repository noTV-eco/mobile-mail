import 'package:material_ui/material_ui.dart';

import '../api/mail_api.dart';
import '../l10n.dart';
import '../models/mail_models.dart';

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

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String formatTime(BuildContext context, DateTime d) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(d),
      alwaysUse24HourFormat:
          MediaQuery.maybeAlwaysUse24HourFormatOf(context) ??
          L10n.language.value == 'de',
    );

/// Compact date for list rows: time today, day+month this year, else the full short date.
String formatListDate(BuildContext context, DateTime? d, {DateTime? now}) {
  if (d == null) return '';
  final loc = MaterialLocalizations.of(context);
  final n = now ?? DateTime.now();
  if (_sameDay(d, n)) return formatTime(context, d);
  if (d.year == n.year) return loc.formatShortMonthDay(d);
  return loc.formatCompactDate(d);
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

class SenderAvatar extends StatelessWidget {
  const SenderAvatar({super.key, required this.label, this.radius = 20});

  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = [
      scheme.primaryContainer,
      scheme.secondaryContainer,
      scheme.tertiaryContainer,
      scheme.surfaceContainerHighest,
    ];
    final onPalette = [
      scheme.onPrimaryContainer,
      scheme.onSecondaryContainer,
      scheme.onTertiaryContainer,
      scheme.onSurface,
    ];
    final clean = label.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final initial = clean.isEmpty ? '?' : clean.characters.first.toUpperCase();
    final i = label.isEmpty
        ? 0
        : label.codeUnits.fold<int>(0, (a, b) => a + b) % palette.length;
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        backgroundColor: palette[i],
        foregroundColor: onPalette[i],
        child: Text(
          initial,
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: radius * 0.8),
        ),
      ),
    );
  }
}

/// Centered empty / error / info state with an optional action button.
class StatusView extends StatelessWidget {
  const StatusView({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.scrollable = false,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Wrap in a scrollable so a surrounding RefreshIndicator still works.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
    if (!scrollable) return Center(child: content);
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

void showSnack(BuildContext context, String message, {SnackBarAction? action}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(message),
      action: action,
      behavior: SnackBarBehavior.floating,
    ),
  );
}
