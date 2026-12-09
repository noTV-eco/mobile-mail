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

/// Agenda: a two-week strip on top, then day groups with a large date column
/// and event cards. Past events are folded away behind a toggle.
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

  /// Room below the last group (the floating dock on phones).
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
        duration: Motion.slow,
        curve: Motion.emphasized,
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
                icon: Icons.event_available_outlined,
                title: tr('calendarEmptyTitle'),
                message: tr('calendarEmpty'),
              ),
            ),
          for (final (day, events) in groups)
            SliverToBoxAdapter(
              child: _DayGroup(
                key: _keyFor(day),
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

/// Fourteen days from today; today is inked, days with events get a dot.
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
      child: SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.xs,
            Space.lg,
            Space.sm,
          ),
          itemCount: 14,
          separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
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
                color: isToday
                    ? scheme.primary
                    : (isSelected ? scheme.primaryContainer : scheme.surface),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.lg),
                  side: isToday || isSelected
                      ? BorderSide.none
                      : BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onPick(d),
                  child: SizedBox(
                    width: 50,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          L10n.shortWeekday(d.weekday).toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            letterSpacing: .6,
                            color: isToday
                                ? scheme.onPrimary.withValues(alpha: .8)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: Space.xxs),
                        Text(
                          '${d.day}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: Space.xs),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: busy
                                ? (isToday ? scheme.onPrimary : scheme.primary)
                                : Colors.transparent,
                          ),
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

/// One day: big day number and weekday on the left, events on the right.
class _DayGroup extends StatelessWidget {
  const _DayGroup({
    super.key,
    required this.day,
    required this.today,
    required this.now,
    required this.events,
    required this.onOpen,
  });
  final DateTime day, today, now;
  final List<CalendarEventItem> events;
  final void Function(CalendarEventItem) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isToday = day == today;
    final dateColor = isToday ? scheme.primary : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.md, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Column(
                children: [
                  Text(
                    '${day.day}',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: dateColor,
                      height: 1.05,
                    ),
                  ),
                  Text(
                    L10n.shortWeekday(day.weekday).toUpperCase(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isToday ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: Space.xs,
                      bottom: Space.sm,
                    ),
                    child: Eyebrow(
                      formatDayHeading(context, day, now: now),
                      color: isToday ? scheme.primary : null,
                    ),
                  ),
                ),
                for (final e in events)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: EventCard(
                      event: e,
                      past: !e.isCurrentOrUpcoming(now),
                      onTap: () => onOpen(e),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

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
    final dark = theme.brightness == Brightness.dark;
    final e = event;
    final accent = parseEventColor(e.color) ?? scheme.primary;
    final time = e.allDay
        ? tr('allDay')
        : [
            if (e.start != null) formatTime(context, e.start!),
            if (e.end != null) formatTime(context, e.end!),
          ].join(' – ');
    return Opacity(
      opacity: past ? .55 : 1,
      child: PressScale(
        child: Material(
          color: Color.alphaBlend(
            accent.withValues(alpha: dark ? .14 : .07),
            scheme.surface,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 4,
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
                            time,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: Space.xxs),
                          Text(
                            e.title.isEmpty ? tr('noSubject') : e.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          if (e.location.trim().isNotEmpty)
                            _Meta(
                              icon: Icons.place_outlined,
                              text: e.location.trim(),
                            ),
                          if (e.description.trim().isNotEmpty) ...[
                            const SizedBox(height: Space.xs),
                            Text(
                              e.description.trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Row(
        children: [
          Icon(icon, size: 16, color: muted),
          const SizedBox(width: Space.xs + 2),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }
}
