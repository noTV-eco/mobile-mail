import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/mail_api.dart';
import '../models/mail_models.dart';
import '../l10n.dart';
import '../theme.dart';
import 'common.dart';

class EventScreen extends StatefulWidget {
  const EventScreen({super.key, required this.api, this.event});
  final MailApi api;
  final CalendarEventItem? event;
  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  late final _title = TextEditingController(text: widget.event?.title);
  late final _location = TextEditingController(text: widget.event?.location);
  late final _description = TextEditingController(
    text: widget.event?.description,
  );
  late DateTime _start = widget.event?.start ?? DateTime.now();
  late DateTime _end =
      widget.event?.end ?? _start.add(const Duration(hours: 1));
  late bool _allDay = widget.event?.allDay ?? false;
  bool _busy = false;
  String? _error;
  Future<void> _date(bool start) async {
    final old = start ? _start : _end;
    final day = await showDatePicker(
      context: context,
      initialDate: old,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (day == null || !mounted) return;
    TimeOfDay? time;
    if (!_allDay) {
      time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(old),
      );
    }
    if (!mounted || (!_allDay && time == null)) return;
    setState(() {
      final value = DateTime(
        day.year,
        day.month,
        day.day,
        time?.hour ?? 0,
        time?.minute ?? 0,
      );
      if (start) {
        final duration = _end.difference(_start);
        _start = value;
        _end = value.add(duration);
      } else {
        _end = value;
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_title.text.trim().isEmpty || !_end.isAfter(_start)) {
      HapticFeedback.heavyImpact();
      setState(() => _error = tr('eventInvalid'));
      return;
    }
    await _perform(
      () => widget.api.saveEvent(
        id: widget.event?.id,
        title: _title.text,
        start: _start,
        end: _end,
        allDay: _allDay,
        location: _location.text,
        description: _description.text,
      ),
    );
  }

  Future<void> _perform(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final yes = await confirmDialog(
      context,
      title: tr('deleteEventConfirm'),
      message: widget.event?.title,
      confirmLabel: tr('delete'),
      destructive: true,
      icon: Icons.event_busy_outlined,
    );
    if (yes && mounted) {
      await _perform(() => widget.api.deleteEvent(widget.event!.id));
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  String _when(DateTime d) => _allDay
      ? MaterialLocalizations.of(context).formatMediumDate(d)
      : formatFullDate(context, d);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final invalidRange = !_end.isAfter(_start);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr(widget.event == null ? 'newEvent' : 'editEvent')),
          actions: [
            if (widget.event != null)
              IconButton(
                tooltip: tr('delete'),
                onPressed: _busy ? null : _delete,
                icon: const Icon(Icons.delete_outline),
              ),
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  minimumSize: const Size(48, 40),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: _busy ? null : _save,
                child: Text(tr('save')),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child: SizedBox(
              height: 2,
              child: _busy ? const LinearProgressIndicator() : null,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: AbsorbPointer(
            absorbing: _busy,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.all(Space.lg),
                  children: [
                    AnimatedSize(
                      duration: Motion.medium,
                      alignment: Alignment.topCenter,
                      child: _error == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(bottom: Space.lg),
                              child: FormErrorCard(message: _error!),
                            ),
                    ),
                    // The title is set like a headline, not boxed in.
                    TextField(
                      controller: _title,
                      autofocus: widget.event == null,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.sentences,
                      style: theme.textTheme.headlineSmall,
                      maxLines: null,
                      decoration: InputDecoration(
                        hintText: tr('eventTitle'),
                        labelText: null,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Space.xs,
                          vertical: Space.md,
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    Card(
                      child: Column(
                        children: [
                          SwitchListTile(
                            secondary: const Icon(Icons.wb_sunny_outlined),
                            title: Text(tr('allDay')),
                            value: _allDay,
                            onChanged: (v) => setState(() {
                              HapticFeedback.selectionClick();
                              _allDay = v;
                              if (v) {
                                _start = DateTime(
                                  _start.year,
                                  _start.month,
                                  _start.day,
                                );
                                _end = DateTime(
                                  _end.year,
                                  _end.month,
                                  _end.day,
                                );
                                if (!_end.isAfter(_start)) {
                                  _end = _start.add(const Duration(days: 1));
                                }
                              }
                            }),
                          ),
                          const Divider(indent: Space.lg, endIndent: Space.lg),
                          _WhenRow(
                            label: tr('start'),
                            value: _when(_start),
                            icon: Icons.play_circle_outline_rounded,
                            onTap: () => _date(true),
                          ),
                          _WhenRow(
                            label: tr('end'),
                            value: _when(_end),
                            icon: Icons.stop_circle_outlined,
                            error: invalidRange,
                            onTap: () => _date(false),
                          ),
                          const SizedBox(height: Space.xs),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    TextField(
                      controller: _location,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: tr('location'),
                        prefixIcon: const Icon(Icons.place_outlined),
                        fillColor: scheme.surface,
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    TextField(
                      controller: _description,
                      minLines: 4,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: tr('details'),
                        alignLabelWithHint: true,
                        fillColor: scheme.surface,
                        prefixIcon: const Padding(
                          padding: EdgeInsets.only(bottom: 64),
                          child: Icon(Icons.notes_rounded),
                        ),
                      ),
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

/// Start/end row: small caption above a large date, tap to pick.
class _WhenRow extends StatelessWidget {
  const _WhenRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.error = false,
  });
  final String label, value;
  final IconData icon;
  final VoidCallback onTap;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.md,
          Space.lg,
          Space.md,
        ),
        child: Row(
          children: [
            Icon(icon, color: scheme.onSurfaceVariant),
            const SizedBox(width: Space.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow(label),
                  const SizedBox(height: Space.xxs),
                  Text(
                    value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: error ? scheme.error : null,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.edit_calendar_outlined, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}
