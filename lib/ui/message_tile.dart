import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/mail_models.dart';
import '../theme.dart';
import 'common.dart';

/// What a horizontal swipe on a message row does.
enum SwipeAction { archive, trash, deleteForever, toggleRead }

/// One row in the message list: avatar, sender + date, subject, preview, and
/// unread/star/attachment markers. Swipes are wired by the caller via
/// [startAction] (left-to-right) and [endAction] (right-to-left).
class MessageTile extends StatelessWidget {
  const MessageTile({
    super.key,
    required this.message,
    required this.onTap,
    this.selected = false,
    this.startAction,
    this.endAction,
    this.onSwipe,
    this.onDismissed,
    this.now,
  });

  final MailMessage message;
  final VoidCallback onTap;
  final bool selected;
  final SwipeAction? startAction;
  final SwipeAction? endAction;

  /// Returns whether the row should be dismissed (removed) after the swipe.
  final Future<bool> Function(SwipeAction action)? onSwipe;

  /// Called once the row has slid away; the caller must remove it from the list.
  final void Function(SwipeAction action)? onDismissed;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = MailColors.of(context);
    final m = message;
    final unread = !m.seen;
    final sender = senderLabel(m);
    final date = formatListDate(context, m.date, now: now);
    final strong = unread ? FontWeight.w700 : FontWeight.w400;
    final muted = scheme.onSurfaceVariant;

    final row = Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.sm,
              Space.md,
              Space.lg,
              Space.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Unread dot sits in the gutter so text stays aligned.
                SizedBox(
                  width: Space.sm + 2,
                  height: 40,
                  child: Center(
                    child: AnimatedScale(
                      scale: unread ? 1 : 0,
                      duration: Motion.fast,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
                Hero(
                  tag: 'avatar-${m.key}',
                  child: SenderAvatar(label: sender),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              sender,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: unread
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Text(
                            date,
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: unread ? scheme.primary : muted,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.xxs),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              subjectLabel(m),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: strong,
                                color: unread ? scheme.onSurface : null,
                              ),
                            ),
                          ),
                          if (m.hasAttachments) ...[
                            const SizedBox(width: Space.xs),
                            Icon(Icons.attach_file, size: 16, color: muted),
                          ],
                          if (m.flagged) ...[
                            const SizedBox(width: Space.xs),
                            Icon(Icons.star, size: 16, color: colors.star),
                          ],
                        ],
                      ),
                      if (m.preview.trim().isNotEmpty) ...[
                        const SizedBox(height: Space.xxs),
                        Text(
                          m.preview.trim().replaceAll(RegExp(r'\s+'), ' '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final semantic = MergeSemantics(
      child: Semantics(
        selected: selected,
        label: [
          if (unread) tr('unread'),
          if (m.flagged) tr('starred'),
          if (m.hasAttachments) tr('attachmentIndicator'),
        ].join(', '),
        child: row,
      ),
    );

    if (onSwipe == null || (startAction == null && endAction == null)) {
      return semantic;
    }
    return Dismissible(
      key: ValueKey('swipe-${m.key}'),
      direction: startAction != null && endAction != null
          ? DismissDirection.horizontal
          : (startAction != null
                ? DismissDirection.startToEnd
                : DismissDirection.endToStart),
      dismissThresholds: const {
        DismissDirection.startToEnd: .3,
        DismissDirection.endToStart: .3,
      },
      background: _SwipeBackground(action: startAction, start: true),
      secondaryBackground: _SwipeBackground(action: endAction, start: false),
      confirmDismiss: (dir) => onSwipe!(
        dir == DismissDirection.startToEnd ? startAction! : endAction!,
      ),
      onDismissed: (dir) => onDismissed?.call(
        dir == DismissDirection.startToEnd ? startAction! : endAction!,
      ),
      child: semantic,
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({required this.action, required this.start});
  final SwipeAction? action;
  final bool start;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = MailColors.of(context);
    final a = action;
    if (a == null) return const SizedBox.shrink();
    final (Color bg, Color fg, IconData icon, String label) = switch (a) {
      SwipeAction.archive => (
        colors.archive,
        colors.onArchive,
        Icons.archive_outlined,
        tr('archive'),
      ),
      SwipeAction.trash => (
        scheme.error,
        scheme.onError,
        Icons.delete_outline,
        tr('delete'),
      ),
      SwipeAction.deleteForever => (
        scheme.error,
        scheme.onError,
        Icons.delete_forever_outlined,
        tr('deleteForever'),
      ),
      SwipeAction.toggleRead => (
        scheme.primary,
        scheme.onPrimary,
        Icons.mark_email_unread_outlined,
        tr('swipeToggleRead'),
      ),
    };
    final children = [
      Icon(icon, color: fg),
      const SizedBox(width: Space.sm),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg),
        ),
      ),
    ];
    return ColoredBox(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        child: Row(
          mainAxisAlignment: start
              ? MainAxisAlignment.start
              : MainAxisAlignment.end,
          children: start ? children : children.reversed.toList(),
        ),
      ),
    );
  }
}
