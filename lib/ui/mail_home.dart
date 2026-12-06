import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/mail_api.dart';
import '../auth/mail_auth.dart';
import '../models/mail_models.dart';
import '../services/mail_notifications.dart';
import 'compose_screen.dart';

class MailHomeScreen extends StatefulWidget {
  const MailHomeScreen({
    super.key,
    required this.api,
    required this.auth,
    required this.session,
    required this.onSignedOut,
    this.enablePolling = true,
  });

  final MailApi api;
  final MailAuthClient auth;
  final MailSession session;
  final VoidCallback onSignedOut;
  final bool enablePolling;

  @override
  State<MailHomeScreen> createState() => _MailHomeScreenState();
}

class _MailHomeScreenState extends State<MailHomeScreen> {
  int _tab = 0;
  String _box = 'INBOX';
  List<MailboxFolder> _boxes = const [];
  List<MailMessage> _messages = const [];
  List<MailMessage> _searchResults = const [];
  List<CalendarEventItem> _events = const [];
  MailMessage? _opened;
  final _searchCtrl = TextEditingController();
  Timer? _notifTimer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
    if (widget.enablePolling) {
      _notifTimer = Timer.periodic(const Duration(seconds: 45), (_) => _pollNotifications());
    }
  }

  Future<void> _pollNotifications() async {
    try {
      final unread = await widget.api.unreadNotifications();
      await MailNotifications.instance.notifyUnread(unread);
    } catch (_) {}
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.api.boxes().catchError((_) => <MailboxFolder>[]),
        widget.api.messages(_box),
      ]);
      if (mounted) {
        setState(() {
          _boxes = results[0] as List<MailboxFolder>;
          _messages = results[1] as List<MailMessage>;
          _loading = false;
        });
      }
      await _pollNotifications();
    } on UnauthorizedException {
      await widget.auth.logout();
      widget.onSignedOut();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMessage(MailMessage msg, bool isWide) async {
    try {
      final full = await widget.api.readMessage(msg.mailbox, msg.uid);
      if (!msg.seen) {
        await widget.api.setFlags(msg.mailbox, msg.uid, seen: true);
      }
      if (!mounted) return;
      if (isWide) {
        setState(() => _opened = full);
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(full.subject, maxLines: 1, overflow: TextOverflow.ellipsis)),
              body: _readerPane(full),
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Widget _readerPane(MailMessage? msg) {
    if (msg == null) {
      return const Center(child: Text('Select a message to read'));
    }
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text(msg.subject, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('From: ${msg.from}', style: Theme.of(context).textTheme.bodyMedium),
        if (msg.date.isNotEmpty) Text(msg.date, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.reply, size: 18),
              label: const Text('Reply'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ComposeScreen(
                    api: widget.api,
                    initialTo: msg.from,
                    initialSubject: msg.subject.startsWith('Re:') ? msg.subject : 'Re: ${msg.subject}',
                  ),
                ),
              ),
            ),
            ActionChip(
              avatar: Icon(msg.flagged ? Icons.star : Icons.star_border, size: 18),
              label: const Text('Flag'),
              onPressed: () => widget.api.setFlags(msg.mailbox, msg.uid, flagged: !msg.flagged),
            ),
            ActionChip(
              avatar: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Delete'),
              onPressed: () async {
                await widget.api.deleteMessage(msg.mailbox, msg.uid);
                setState(() => _opened = null);
                _refresh();
              },
            ),
          ],
        ),
        if (msg.attachments.isNotEmpty) ...[
          const Divider(height: 24),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: msg.attachments
                .map((att) => ActionChip(
                      avatar: const Icon(Icons.archive_outlined, size: 16),
                      label: Text('${att.filename} → Docs'),
                      onPressed: () async {
                        await widget.api.archiveAttachmentToDocs(msg.mailbox, msg.uid, att.index);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Archived ${att.filename} to Docs')));
                        }
                      },
                    ))
                .toList(),
          ),
        ],
        const Divider(height: 24),
        SelectableText(msg.text.isNotEmpty ? msg.text : msg.preview),
      ],
    );
  }

  Widget _messageList(List<MailMessage> items, bool isWide) {
    if (_loading && items.isEmpty) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final m = items[i];
          return ListTile(
            selected: isWide && _opened?.uid == m.uid,
            leading: CircleAvatar(
              child: Text((m.from.isNotEmpty ? m.from[0] : '?').toUpperCase()),
            ),
            title: Text(
              m.subject,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: m.seen ? FontWeight.w400 : FontWeight.w700),
            ),
            subtitle: Text('${m.from}\n${m.preview}', maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: m.flagged ? const Icon(Icons.star, size: 18) : null,
            onTap: () => _openMessage(m, isWide),
          );
        },
      ),
    );
  }

  Widget _body(bool isWide) {
    switch (_tab) {
      case 0:
        if (isWide) {
          return Row(
            children: [
              SizedBox(width: 380, child: _messageList(_messages, true)),
              const VerticalDivider(width: 1),
              Expanded(child: _readerPane(_opened)),
            ],
          );
        }
        return _messageList(_messages, false);
      case 1:
        return ListView(
          children: _boxes
              .map((b) => ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(b.name),
                    trailing: b.unseen > 0 ? Badge(label: Text('${b.unseen}')) : null,
                    selected: b.path == _box,
                    onTap: () {
                      setState(() {
                        _box = b.path;
                        _tab = 0;
                      });
                      _refresh();
                    },
                  ))
              .toList(),
        );
      case 2:
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(hintText: 'Search mail…', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
                onSubmitted: (q) async {
                  final res = await widget.api.search(q);
                  if (mounted) setState(() => _searchResults = res);
                },
              ),
            ),
            Expanded(child: _messageList(_searchResults, isWide)),
          ],
        );
      case 3:
        return ListView(
          children: _events
              .map((ev) => ListTile(
                    leading: const Icon(Icons.event),
                    title: Text(ev.title),
                    subtitle: Text([ev.start, ev.location].where((s) => s.isNotEmpty).join(' · ')),
                  ))
              .toList(),
        );
      default:
        return ListView(
          children: [
            ListTile(leading: const Icon(Icons.person), title: Text(widget.session.email ?? 'Signed in')),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              onTap: () async {
                await widget.auth.logout();
                widget.onSignedOut();
              },
            ),
          ],
        );
    }
  }

  @override
  void dispose() {
    _notifTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 740;
    const navItems = [
      (Icons.inbox_outlined, Icons.inbox, 'Inbox'),
      (Icons.folder_outlined, Icons.folder, 'Folders'),
      (Icons.search, Icons.search, 'Search'),
      (Icons.calendar_today_outlined, Icons.calendar_today, 'Calendar'),
      (Icons.settings_outlined, Icons.settings, 'Account'),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(_box)),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final sent = await Navigator.of(context).push<bool>(
            MaterialPageRoute(builder: (_) => ComposeScreen(api: widget.api)),
          );
          if (sent == true) _refresh();
        },
        child: const Icon(Icons.edit),
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _tab,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (i) async {
                    setState(() => _tab = i);
                    if (i == 3) {
                      final ev = await widget.api.calendarEvents().catchError((_) => <CalendarEventItem>[]);
                      if (mounted) setState(() => _events = ev);
                    }
                  },
                  destinations: [
                    for (final item in navItems)
                      NavigationRailDestination(icon: Icon(item.$1), selectedIcon: Icon(item.$2), label: Text(item.$3)),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _body(true)),
              ],
            )
          : _body(false),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) async {
                setState(() => _tab = i);
                if (i == 3) {
                  final ev = await widget.api.calendarEvents().catchError((_) => <CalendarEventItem>[]);
                  if (mounted) setState(() => _events = ev);
                }
              },
              destinations: [
                for (final item in navItems)
                  NavigationDestination(icon: Icon(item.$1), selectedIcon: Icon(item.$2), label: item.$3),
              ],
            ),
    );
  }
}
