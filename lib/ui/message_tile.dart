import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/mail_models.dart';
import '../theme.dart';
import 'common.dart';

/// What a horizontal swipe on a message row does.
enum SwipeAction { archive, trash, deleteForever, toggleRead }

/// One row in the message list: monogram, sender + date, subject, preview,
/// and unread/star/attachment markers. Rows float as rounded cards inside the
/// list gutter. Swipes are wired by the caller via [startAction]
/// (left-to-right) and [endAction] (right-to-left).
class MessageTile extends StatefulWidget {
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
  State<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<MessageTile> {
  /// Whether the current swipe has passed the threshold (drives the icon pop).
  bool _reached = false;

  static const _gutter = EdgeInsets.symmetric(
    horizontal: Space.sm,
    vertical: 1,
  );
  static final _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Radii.lg + 2),
  );

  Widget _row(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = MailColors.of(context);
    final m = widget.message;
    final unread = !m.seen;
    final sender = senderLabel(m);
    final date = formatListDate(context, m.date, now: widget.now);
    final muted = scheme.onSurfaceVariant;
    final preview = m.preview.trim().replaceAll(RegExp(r'\s+'), ' ');

    return Padding(
      padding: _gutter,
      child: Material(
        color: widget.selected
            ? scheme.primaryContainer.withValues(
                alpha: theme.brightness == Brightness.dark ? .55 : .8,
              )
            : Colors.transparent,
        shape: _shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                Space.md + 2,
                Space.md,
                Space.md + 2,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Hero(
                    tag: 'avatar-${m.key}',
                    child: SenderAvatar(
                      label: sender,
                      seed: m.sender?.address,
                      radius: 22,
                    ),
                  ),
                  const SizedBox(width: Space.md + 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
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
                                  color: unread
                                      ? scheme.onSurface
                                      : scheme.onSurface.withValues(alpha: .82),
                                ),
                              ),
                            ),
                            const SizedBox(width: Space.sm),
                            AnimatedSwitcher(
                              duration: Motion.fast,
                              transitionBuilder: (c, a) =>
                                  ScaleTransition(scale: a, child: c),
                              child: unread
                                  ? Container(
                                      key: const ValueKey('dot'),
                                      width: 8,
                                      height: 8,
                                      margin: const EdgeInsets.only(
                                        right: Space.xs + 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  : const SizedBox.shrink(key: ValueKey('no')),
                            ),
                            Text(
                              date,
                              maxLines: 1,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: unread ? scheme.primary : muted,
                                fontWeight: unread
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                letterSpacing: 0,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.xxs),
                        Text(
                          subjectLabel(m),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: unread
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: unread
                                ? scheme.onSurface
                                : scheme.onSurface.withValues(alpha: .78),
                            height: 1.3,
                          ),
                        ),
                        if (preview.isNotEmpty ||
                            m.hasAttachments ||
                            m.flagged) ...[
                          const SizedBox(height: Space.xxs),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  preview,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: muted,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                              if (m.hasAttachments) ...[
                                const SizedBox(width: Space.sm),
                                Icon(
                                  Icons.attach_file_rounded,
                                  size: 16,
                                  color: muted,
                                ),
                              ],
                              if (m.flagged) ...[
                                const SizedBox(width: Space.xs),
                                Icon(
                                  Icons.star_rounded,
                                  size: 18,
                                  color: colors.star,
                                ),
                              ],
                            ],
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final semantic = MergeSemantics(
      child: Semantics(
        selected: widget.selected,
        label: [
          if (!m.seen) tr('unread'),
          if (m.flagged) tr('starred'),
          if (m.hasAttachments) tr('attachmentIndicator'),
        ].join(', '),
        child: _row(context),
      ),
    );

    final start = widget.startAction, end = widget.endAction;
    if (widget.onSwipe == null || (start == null && end == null)) {
      return semantic;
    }
    return Dismissible(
      key: ValueKey('swipe-${m.key}'),
      direction: start != null && end != null
          ? DismissDirection.horizontal
          : (start != null
                ? DismissDirection.startToEnd
                : DismissDirection.endToStart),
      dismissThresholds: const {
        DismissDirection.startToEnd: .3,
        DismissDirection.endToStart: .3,
      },
      onUpdate: (d) {
        if (d.reached != _reached) {
          if (d.reached) HapticFeedback.selectionClick();
          setState(() => _reached = d.reached);
        }
      },
      background: _SwipeBackground(
        action: start,
        start: true,
        reached: _reached,
      ),
      secondaryBackground: _SwipeBackground(
        action: end,
        start: false,
        reached: _reached,
      ),
      confirmDismiss: (dir) async {
        final ok = await widget.onSwipe!(
          dir == DismissDirection.startToEnd ? start! : end!,
        );
        if (mounted && !ok) setState(() => _reached = false);
        return ok;
      },
      onDismissed: (dir) => widget.onDismissed?.call(
        dir == DismissDirection.startToEnd ? start! : end!,
      ),
      child: semantic,
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.action,
    required this.start,
    required this.reached,
  });
  final SwipeAction? action;
  final bool start, reached;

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
        Icons.delete_outline_rounded,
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
      AnimatedScale(
        scale: reached ? 1.2 : .9,
        duration: Motion.fast,
        curve: Curves.easeOutBack,
        child: Icon(icon, color: fg),
      ),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 1),
      child: AnimatedContainer(
        duration: Motion.fast,
        decoration: BoxDecoration(
          color: reached ? bg : Color.lerp(bg, scheme.surface, .25),
          borderRadius: BorderRadius.circular(Radii.lg + 2),
        ),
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
