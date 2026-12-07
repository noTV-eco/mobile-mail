import 'package:material_ui/material_ui.dart';

import '../api/mail_api.dart';
import '../models/mail_models.dart';
import '../l10n.dart';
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
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('deleteEventConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('delete')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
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

  @override
  Widget build(BuildContext context) => PopScope(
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
          TextButton(onPressed: _busy ? null : _save, child: Text(tr('save'))),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            TextField(
              controller: _title,
              decoration: InputDecoration(labelText: tr('eventTitle')),
            ),
            SwitchListTile(
              title: Text(tr('allDay')),
              value: _allDay,
              onChanged: (v) => setState(() {
                _allDay = v;
                if (v) {
                  _start = DateTime(_start.year, _start.month, _start.day);
                  _end = DateTime(_end.year, _end.month, _end.day);
                  if (!_end.isAfter(_start)) {
                    _end = _start.add(const Duration(days: 1));
                  }
                }
              }),
            ),
            ListTile(
              title: Text(tr('start')),
              subtitle: Text(
                _allDay
                    ? MaterialLocalizations.of(context).formatMediumDate(_start)
                    : formatFullDate(context, _start),
              ),
              onTap: () => _date(true),
            ),
            ListTile(
              title: Text(tr('end')),
              subtitle: Text(
                _allDay
                    ? MaterialLocalizations.of(context).formatMediumDate(_end)
                    : formatFullDate(context, _end),
              ),
              onTap: () => _date(false),
            ),
            TextField(
              controller: _location,
              decoration: InputDecoration(labelText: tr('location')),
            ),
            TextField(
              controller: _description,
              minLines: 3,
              maxLines: null,
              decoration: InputDecoration(labelText: tr('details')),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
