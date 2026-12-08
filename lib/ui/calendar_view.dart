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

/// Agenda list: day headers and event cards. Past events are folded away
/// behind a toggle.
class CalendarAgenda extends StatefulWidget {
  const CalendarAgenda({
    super.key,
    required this.events,
    required this.onOpen,
    required this.onRefresh,
    this.now,
  });

  final List<CalendarEventItem> events;
  final void Function(CalendarEventItem) onOpen;
  final Future<void> Function() onRefresh;
  final DateTime? now;

  @override
  State<CalendarAgenda> createState() => _CalendarAgendaState();
}

class _CalendarAgendaState extends State<CalendarAgenda> {
  bool _showPast = false;

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final past = widget.events
        .where((e) => e.start != null && !e.isCurrentOrUpcoming(now))
        .toList();
    final upcoming = widget.events
        .where((e) => e.start != null && e.isCurrentOrUpcoming(now))
        .toList();
    final visible = _showPast ? [...past, ...upcoming] : upcoming;
    final groups = groupEventsByDay(visible);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (past.isNotEmpty)
            SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.sm,
                    Space.sm,
                    Space.sm,
                    0,
                  ),
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showPast = !_showPast),
                    icon: Icon(_showPast ? Icons.expand_less : Icons.history),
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
          for (final (day, events) in groups) ...[
            SliverToBoxAdapter(
              child: SectionHeader(formatDayHeading(context, day, now: now)),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.md),
              sliver: SliverList.separated(
                itemCount: events.length,
                separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
                itemBuilder: (_, i) => EventCard(
                  event: events[i],
                  past: !events[i].isCurrentOrUpcoming(now),
                  onTap: () => widget.onOpen(events[i]),
                ),
              ),
            ),
          ],
          // Room for the floating action button.
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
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
    final e = event;
    final accent = parseEventColor(e.color) ?? scheme.primary;
    final time = e.allDay
        ? tr('allDay')
        : [
            if (e.start != null) formatTime(context, e.start!),
            if (e.end != null) formatTime(context, e.end!),
          ].join(' – ');
    return Opacity(
      opacity: past ? .6 : 1,
      child: Card(
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accent),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.title.isEmpty ? tr('noSubject') : e.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: Space.xs),
                        _Meta(icon: Icons.schedule, text: time),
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
                ),
                Padding(
                  padding: const EdgeInsets.only(right: Space.sm),
                  child: Icon(
                    Icons.chevron_right,
                    color: scheme.onSurfaceVariant,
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

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xxs),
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
