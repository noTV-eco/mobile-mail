import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/mail_models.dart';
import '../theme.dart';
import 'common.dart';

/// What a horizontal swipe on a message row does.
enum SwipeAction { archive, trash, deleteForever, toggleRead }

/// One row in the message list: a plain typographic block. Sender and time
/// on the first line, subject, then two lines of preview. Unread rows are set
/// heavier and carry a small red square hung in the left margin. Swipes are
/// wired by the caller via [startAction] (left-to-right) and [endAction]
/// (right-to-left).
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

  Widget _row(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = widget.message;
    final unread = !m.seen;
    final date = formatListDate(context, m.date, now: widget.now);
    final muted = scheme.onSurfaceVariant;
    final preview = m.preview.trim().replaceAll(RegExp(r'\s+'), ' ');
    final figures = const [FontFeature.tabularFigures()];

    return Material(
      color: widget.selected ? scheme.surfaceContainer : scheme.surface,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.margin,
            Space.md,
            Space.margin - Space.xs,
            Space.md + Space.xs,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Hanging unread marker, inside the left margin.
              PositionedDirectional(
                start: -Space.margin + 9,
                top: 7,
                child: AnimatedScale(
                  scale: unread ? 1 : 0,
                  duration: Motion.fast,
                  child: Container(
                    width: 7,
                    height: 7,
                    color: MailColors.of(context).unread,
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          senderLabel(m),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: unread
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Text(
                        date,
                        maxLines: 1,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: unread ? scheme.onSurface : muted,
                          fontWeight: unread
                              ? FontWeight.w600
                              : FontWeight.w400,
                          fontFeatures: figures,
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
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: unread
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (m.hasAttachments) ...[
                        const SizedBox(width: Space.sm),
                        Icon(Icons.attach_file_rounded, size: 16, color: muted),
                      ],
                      if (m.flagged) ...[
                        const SizedBox(width: Space.xs),
                        Icon(
                          Icons.star_rounded,
                          size: 18,
                          color: scheme.onSurface,
                        ),
                      ],
                    ],
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: Space.xxs),
                    Text(
                      preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ],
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
    final a = action;
    if (a == null) return const SizedBox.shrink();
    // Blue moves mail somewhere, red destroys it, ink just marks it.
    final (Color bg, Color fg, IconData icon, String label) = switch (a) {
      SwipeAction.archive => (
        scheme.primary,
        scheme.onPrimary,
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
        scheme.onSurface,
        scheme.surface,
        Icons.mark_email_unread_outlined,
        tr('swipeToggleRead'),
      ),
    };
    final children = [
      AnimatedScale(
        scale: reached ? 1.15 : .9,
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
    return AnimatedContainer(
      duration: Motion.fast,
      color: reached ? bg : Color.lerp(bg, scheme.surface, .3),
      padding: const EdgeInsets.symmetric(horizontal: Space.margin),
      child: Row(
        mainAxisAlignment: start
            ? MainAxisAlignment.start
            : MainAxisAlignment.end,
        children: start ? children : children.reversed.toList(),
      ),
    );
  }
}
