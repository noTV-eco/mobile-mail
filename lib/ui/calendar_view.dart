import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/mail_models.dart';
import '../theme.dart';
import 'common.dart';

/// Parses `#rgb`, `#rrggbb` or `#aarrggbb`; null for anything else.
Color? parseEventColor(String? raw) {
  var s = (raw ?? '').trim().replaceFirst('#', '');
  if (s.length == 3) s = s.split('').map((c) => '$c$c').join();
  if (s.length == 6) s = 'FF$s';
  if (s.length != 8) return null;
  final v = int.tryParse(s, radix: 16);
  return v == null ? null : Color(v);
}

/// Events grouped by start day, in the given (already sorted) order.
List<(DateTime day, List<CalendarEventItem> events)> groupEventsByDay(
  Iterable<CalendarEventItem> events,
) {
  final out = <(DateTime, List<CalendarEventItem>)>[];
  for (final e in events) {
    final s = e.start;
    if (s == null) continue;
    final day = DateTime(s.year, s.month, s.day);
    if (out.isNotEmpty && out.last.$1 == day) {
      out.last.$2.add(e);
    } else {
      out.add((day, [e]));
    }
  }
  return out;
}

/// Agenda: a two-week strip on top, then day groups with plain headings and
/// event rows. Past events are folded away behind a toggle.
class CalendarAgenda extends StatefulWidget {
  const CalendarAgenda({
    super.key,
    required this.events,
    required this.onOpen,
    required this.onRefresh,
    this.now,
    this.bottomPadding = 96,
  });

  final List<CalendarEventItem> events;
  final void Function(CalendarEventItem) onOpen;
  final Future<void> Function() onRefresh;
  final DateTime? now;

  /// Room below the last group.
  final double bottomPadding;

  @override
  State<CalendarAgenda> createState() => _CalendarAgendaState();
}

class _CalendarAgendaState extends State<CalendarAgenda> {
  bool _showPast = false;
  DateTime? _picked;
  final Map<DateTime, GlobalKey> _groupKeys = {};

  GlobalKey _keyFor(DateTime day) =>
      _groupKeys.putIfAbsent(day, () => GlobalKey(debugLabel: '$day'));

  void _jumpTo(DateTime day, List<DateTime> days) {
    HapticFeedback.selectionClick();
    setState(() => _picked = day);
    final target = days.where((d) => !d.isBefore(day)).firstOrNull;
    final ctx = target == null ? null : _groupKeys[target]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: Motion.medium,
        curve: Motion.standard,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final past = widget.events
        .where((e) => e.start != null && !e.isCurrentOrUpcoming(now))
        .toList();
    final upcoming = widget.events
        .where((e) => e.start != null && e.isCurrentOrUpcoming(now))
        .toList();
    final visible = _showPast ? [...past, ...upcoming] : upcoming;
    final groups = groupEventsByDay(visible);
    final busyDays = groupEventsByDay(upcoming).map((g) => g.$1).toSet();

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: _WeekStrip(
              today: today,
              selected: _picked ?? today,
              busyDays: busyDays,
              onPick: (d) => _jumpTo(d, groups.map((g) => g.$1).toList()),
            ),
          ),
          if (past.isNotEmpty)
            SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.sm,
                    Space.xs,
                    Space.sm,
                    0,
                  ),
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showPast = !_showPast),
                    icon: Icon(
                      _showPast
                          ? Icons.expand_less_rounded
                          : Icons.history_rounded,
                    ),
                    label: Text(tr(_showPast ? 'hidePast' : 'showPast')),
                  ),
                ),
              ),
            ),
          if (groups.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: StatusView(
                title: tr('calendarEmptyTitle'),
                message: tr('calendarEmpty'),
              ),
            ),
          for (final (i, (day, events)) in groups.indexed)
            SliverToBoxAdapter(
              child: _DayGroup(
                key: _keyFor(day),
                first: i == 0,
                day: day,
                today: today,
                now: now,
                events: events,
                onOpen: widget.onOpen,
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
        ],
      ),
    );
  }
}

/// Fourteen days from today as plain text; today sits in an ink box, the
/// picked day is outlined, days with events get a short line underneath.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.today,
    required this.selected,
    required this.busyDays,
    required this.onPick,
  });
  final DateTime today, selected;
  final Set<DateTime> busyDays;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loc = MaterialLocalizations.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        height: 80,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.xs,
            Space.lg,
            Space.sm,
          ),
          itemCount: 14,
          separatorBuilder: (_, _) => const SizedBox(width: Space.xs),
          itemBuilder: (context, i) {
            final d = DateTime(today.year, today.month, today.day + i);
            final isToday = i == 0;
            final isSelected = d == selected;
            final busy = busyDays.contains(d);
            final fg = isToday ? scheme.onPrimary : scheme.onSurface;
            return Semantics(
              button: true,
              selected: isSelected,
              label: loc.formatFullDate(d),
              excludeSemantics: true,
              child: Material(
                color: isToday ? scheme.primary : scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.base),
                  side: isSelected && !isToday
                      ? BorderSide(color: scheme.onSurface)
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onPick(d),
                  child: SizedBox(
                    width: 46,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          L10n.shortWeekday(d.weekday),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w400,
                            color: isToday
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: Space.xxs),
                        Text(
                          '${d.day}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: fg,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: Space.xs),
                        Container(
                          width: 12,
                          height: 2,
                          color: busy ? fg : Colors.transparent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One day: a plain heading, then its events as rows. Groups are separated
/// by a rule.
class _DayGroup extends StatelessWidget {
  const _DayGroup({
    super.key,
    required this.day,
    required this.today,
    required this.now,
    required this.events,
    required this.onOpen,
    this.first = false,
  });
  final DateTime day, today, now;
  final List<CalendarEventItem> events;
  final void Function(CalendarEventItem) onOpen;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: EdgeInsets.only(top: first ? Space.sm : Space.md),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
      padding: const EdgeInsets.only(top: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.margin,
                0,
                Space.margin,
                Space.xs,
              ),
              child: Text(
                formatDayHeading(context, day, now: now),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          for (final e in events)
            EventCard(
              event: e,
              past: !e.isCurrentOrUpcoming(now),
              onTap: () => onOpen(e),
            ),
        ],
      ),
    );
  }
}

/// One event as a flat row: its own colour as a thin bar, time, title, place.
class EventCard extends StatelessWidget {
  const EventCard({
    super.key,
    required this.event,
    required this.onTap,
    this.past = false,
  });

  final CalendarEventItem event;
  final VoidCallback onTap;
  final bool past;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final e = event;
    final accent = parseEventColor(e.color) ?? scheme.onSurfaceVariant;
    final time = e.allDay
        ? tr('allDay')
        : [
            if (e.start != null) formatTime(context, e.start!),
            if (e.end != null) formatTime(context, e.end!),
          ].join(' – ');
    final muted = scheme.onSurfaceVariant;
    return Opacity(
      opacity: past ? .55 : 1,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.margin,
            Space.sm,
            Space.margin,
            Space.sm,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.title.isEmpty ? tr('noSubject') : e.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: Space.xxs),
                      Text(
                        time,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (e.location.trim().isNotEmpty)
                        Text(
                          e.location.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      if (e.description.trim().isNotEmpty) ...[
                        const SizedBox(height: Space.xs),
                        Text(
                          e.description.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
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
  }
}
