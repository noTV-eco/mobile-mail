import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

import '../api/mail_api.dart';
import '../auth/mail_auth.dart';
import '../models/mail_models.dart';
import '../services/mail_notifications.dart';
import '../l10n.dart';
import 'common.dart';
import 'html_body.dart';
import 'compose_screen.dart';
import 'event_screen.dart';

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
  int _tab = 0, _generation = 0, _page = 1, _total = 0;
  String _box = 'INBOX';
  String? _account, _error, _calendarError;
  List<String> _accounts = [];
  List<MailboxFolder> _boxes = [];
  List<MailMessage> _messages = [];
  List<CalendarEventItem> _events = [];
  MailMessage? _opened;
  final _search = TextEditingController();
  Timer? _timer;
  bool _loading = true, _calendarLoading = false, _unread = false;
  @override
  void initState() {
    super.initState();
    _account = widget.session.email;
    _refresh();
    if (widget.enablePolling) {
      _timer = Timer.periodic(const Duration(seconds: 45), (_) => _poll());
    }
  }

  Future<void> _poll() async {
    try {
      await MailNotifications.instance.notifyUnread(
        await widget.api.notifications(),
      );
    } catch (_) {
      /* Optional notifications. */
    }
  }

  Future<void> _failed(Object e) async {
    if (e is UnauthorizedException) {
      await widget.auth.forget();
      if (mounted) {
        widget.onSignedOut();
      }
    } else if (mounted) {
      showSnack(context, tr('errAction', {'error': errorText(e)}));
    }
  }

  Future<void> _refresh({bool more = false}) async {
    final generation = ++_generation;
    final box = _box, account = _account, query = _search.text.trim();
    final page = more ? _page + 1 : 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = query.isNotEmpty
          ? await widget.api.searchPage(
              query,
              box: box,
              account: account,
              page: page,
            )
          : await widget.api.messages(
              box,
              account: account,
              page: page,
              unreadOnly: _unread,
            );
      if (!mounted || generation != _generation) return;
      setState(() {
        _messages = more ? [..._messages, ...result.messages] : result.messages;
        _total = result.total;
        _page = page;
        _loading = false;
      });
      if (!more) {
        final boxes = await widget.api.boxes(account: account);
        final accounts = await widget.api.accounts();
        if (mounted && generation == _generation) {
          setState(() {
            _boxes = MailboxFolder.sorted(boxes);
            _accounts = accounts.accounts;
          });
        }
      }
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = errorText(e);
      });
      if (e is UnauthorizedException) await _failed(e);
    }
  }

  Future<void> _calendar() async {
    setState(() {
      _calendarLoading = true;
      _calendarError = null;
    });
    try {
      final events = await widget.api.calendarEvents();
      events.sort(
        (a, b) =>
            (a.start ?? DateTime(9999)).compareTo(b.start ?? DateTime(9999)),
      );
      if (mounted) setState(() => _events = events);
    } catch (e) {
      if (mounted) setState(() => _calendarError = errorText(e));
      if (e is UnauthorizedException) await _failed(e);
    } finally {
      if (mounted) setState(() => _calendarLoading = false);
    }
  }

  void _selectTab(int tab) {
    setState(() => _tab = tab);
    if (tab == 1) _calendar();
  }

  Future<void> _compose({
    MailMessage? message,
    bool forward = false,
    bool all = false,
    String? address,
  }) async {
    final m = message;
    final recipients = m == null
        ? ''
        : MailAddress.joinFormatted(m.replyTo.isNotEmpty ? m.replyTo : m.from);
    final body = m == null
        ? ''
        : '\n\n${forward ? tr('forwardHeader') : tr('replyQuote', {'date': formatQuoteDate(m.date), 'sender': senderLabel(m)})}\n${m.text.isNotEmpty ? m.text : htmlToPlainText(m.html)}';
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          api: widget.api,
          fromAccount: m?.account ?? _account,
          initialTo:
              address ??
              (forward
                      ? ''
                      : '$recipients${all && m != null ? ', ${MailAddress.joinFormatted([...m.to, ...m.cc].where((a) => a.address.toLowerCase() != (_account ?? '').toLowerCase()))}' : ''}')
                  .replaceAll(RegExp(r',\s*$'), ''),
          initialSubject: m == null
              ? ''
              : '${forward ? 'Fwd: ' : 'Re: '}${m.subject}',
          initialBody: body,
          inReplyTo: forward ? null : m?.messageId,
          references: forward || m == null
              ? null
              : '${m.references} ${m.messageId ?? ''}'.trim(),
        ),
      ),
    );
    if (sent == true && mounted) _refresh();
  }

  Future<void> _open(MailMessage m, bool wide) async {
    if (wide) {
      setState(() => _opened = m);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(subjectLabel(m))),
          body: _reader(m),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Widget _reader(MailMessage m) => MailReader(
    key: ValueKey(m.key),
    api: widget.api,
    message: m,
    onError: _failed,
    onCompose: (full, forward, all) =>
        _compose(message: full, forward: forward, all: all),
    onChanged: (updated, removed) {
      if (!mounted) return;
      setState(() {
        _messages = _messages
            .map((x) => x.key == updated.key ? updated : x)
            .where((x) => !removed || x.key != updated.key)
            .toList();
        if (removed) _opened = null;
      });
    },
  );
  Future<void> _folders() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * .65,
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr('folders'),
                  style: Theme.of(c).textTheme.titleLarge,
                ),
              ),
              if (_accounts.length > 1)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<String>(
                    initialValue: _accounts.contains(_account)
                        ? _account
                        : _accounts.first,
                    decoration: InputDecoration(
                      labelText: tr('mailboxAccount'),
                    ),
                    items: _accounts
                        .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                        .toList(),
                    onChanged: (a) {
                      Navigator.pop(c);
                      setState(() {
                        _account = a;
                        _box = 'INBOX';
                        _opened = null;
                        _messages = [];
                        _search.clear();
                      });
                      _refresh();
                    },
                  ),
                ),
              for (final f in _boxes)
                ListTile(
                  leading: Icon(folderIcon(f)),
                  title: Text(folderLabel(f)),
                  selected: f.path == _box,
                  onTap: () {
                    Navigator.pop(c);
                    setState(() {
                      _box = f.path;
                      _opened = null;
                      _messages = [];
                      _search.clear();
                    });
                    _refresh();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(bool wide) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('searchHint', {'folder': _box}),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: tr('closeSearch'),
              icon: const Icon(Icons.clear),
              onPressed: () {
                _search.clear();
                _refresh();
              },
            ),
          ),
          onSubmitted: (_) => _refresh(),
        ),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null && _messages.isNotEmpty)
        ListTile(
          title: Text(_error!),
          trailing: IconButton(
            tooltip: tr('retry'),
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: _messages.isEmpty
              ? StatusView(
                  icon: _error == null ? Icons.inbox_outlined : Icons.cloud_off,
                  message:
                      _error ??
                      tr(
                        _loading
                            ? 'loading'
                            : (_search.text.trim().isNotEmpty
                                  ? 'searchEmpty'
                                  : 'emptyFolder'),
                        {'folder': _box, 'query': _search.text.trim()},
                      ),
                  scrollable: true,
                  actionLabel: _error == null ? null : tr('retry'),
                  onAction: _refresh,
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount:
                      _messages.length + (_messages.length < _total ? 1 : 0),
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    if (i == _messages.length) {
                      return TextButton(
                        onPressed: _loading ? null : () => _refresh(more: true),
                        child: Text(tr('loadMore')),
                      );
                    }
                    final m = _messages[i];
                    return ListTile(
                      selected: wide && _opened?.key == m.key,
                      leading: SenderAvatar(label: senderLabel(m)),
                      title: Text(
                        subjectLabel(m),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: m.seen
                              ? FontWeight.normal
                              : FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        '${senderLabel(m)}\n${m.preview}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            formatListDate(context, m.date),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          if (m.flagged) const Icon(Icons.star, size: 16),
                          if (m.hasAttachments)
                            const Icon(Icons.attach_file, size: 16),
                        ],
                      ),
                      onTap: () => _open(m, wide),
                    );
                  },
                ),
        ),
      ),
    ],
  );
  Future<void> _editEvent([CalendarEventItem? event]) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EventScreen(api: widget.api, event: event),
      ),
    );
    if (changed == true && mounted) _calendar();
  }

  Widget _calendarView() {
    if (_calendarLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_calendarError != null) {
      return StatusView(
        icon: Icons.cloud_off,
        message: _calendarError!,
        actionLabel: tr('retry'),
        onAction: _calendar,
      );
    }
    if (_events.isEmpty) {
      return StatusView(
        icon: Icons.event,
        message: tr('calendarEmpty'),
        actionLabel: tr('refresh'),
        onAction: _calendar,
      );
    }
    return RefreshIndicator(
      onRefresh: _calendar,
      child: ListView(
        children: [
          for (final e in _events)
            ListTile(
              onTap: () => _editEvent(e),
              leading: const Icon(Icons.event),
              title: Text(e.title),
              subtitle: Text(
                [
                  if (e.start != null)
                    '${formatFullDate(context, e.start)}${e.allDay ? ' · ${tr('allDay')}' : ''}',
                  e.location,
                  e.description,
                ].where((s) => s.isNotEmpty).join('\n'),
              ),
              isThreeLine: true,
            ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('signOut')),
        content: Text(tr('signOutConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('signOut')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.auth.logout();
    await MailNotifications.instance.reset();
    if (mounted) widget.onSignedOut();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= kSplitBreakpoint;
    final destinations = [
      (Icons.mail_outline, 'navMail'),
      (Icons.calendar_today, 'navCalendar'),
      (Icons.person_outline, 'navAccount'),
    ];
    final content = _tab == 0
        ? (wide
              ? Row(
                  children: [
                    SizedBox(width: 340, child: _list(true)),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: _opened == null
                          ? StatusView(
                              icon: Icons.mail_outline,
                              message: tr('selectMessage'),
                            )
                          : _reader(_opened!),
                    ),
                  ],
                )
              : _list(false))
        : _tab == 1
        ? _calendarView()
        : ListView(
            children: [
              ListTile(
                title: Text(tr('signedInAs')),
                subtitle: Text(widget.session.email ?? ''),
              ),
              ListTile(
                title: Text(tr('language')),
                subtitle: Text(tr('languageHint')),
              ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: Text(tr('signOut')),
                onTap: _logout,
              ),
            ],
          );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _tab == 0
              ? folderLabel(
                  _boxes.where((f) => f.path == _box).firstOrNull ??
                      MailboxFolder(name: _box, path: _box),
                )
              : tr(_tab == 1 ? 'calendarTitle' : 'accountTitle'),
        ),
        leading: _tab == 0
            ? IconButton(
                tooltip: tr('openFolders'),
                icon: const Icon(Icons.menu),
                onPressed: _folders,
              )
            : null,
        actions: _tab == 0
            ? [
                IconButton(
                  tooltip: tr('filterUnread'),
                  isSelected: _unread,
                  icon: const Icon(Icons.mark_email_unread_outlined),
                  onPressed: () {
                    setState(() => _unread = !_unread);
                    _refresh();
                  },
                ),
                IconButton(
                  tooltip: tr('refresh'),
                  icon: const Icon(Icons.refresh),
                  onPressed: _refresh,
                ),
              ]
            : null,
      ),
      floatingActionButton: _tab == 1
          ? FloatingActionButton(
              tooltip: tr('newEvent'),
              onPressed: _editEvent,
              child: const Icon(Icons.add),
            )
          : _tab == 0
          ? FloatingActionButton(
              tooltip: tr('compose'),
              onPressed: _compose,
              child: const Icon(Icons.edit),
            )
          : null,
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _tab,
                  onDestinationSelected: _selectTab,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final d in destinations)
                      NavigationRailDestination(
                        icon: Icon(d.$1),
                        label: Text(tr(d.$2)),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: content),
              ],
            )
          : content,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _selectTab,
              destinations: [
                for (final d in destinations)
                  NavigationDestination(icon: Icon(d.$1), label: tr(d.$2)),
              ],
            ),
    );
  }
}

class MailReader extends StatefulWidget {
  const MailReader({
    super.key,
    required this.api,
    required this.message,
    required this.onError,
    required this.onChanged,
    required this.onCompose,
  });
  final MailApi api;
  final MailMessage message;
  final Future<void> Function(Object) onError;
  final void Function(MailMessage, bool) onChanged;
  final void Function(MailMessage, bool, bool) onCompose;
  @override
  State<MailReader> createState() => _MailReaderState();
}

class _MailReaderState extends State<MailReader> {
  MailMessage? _mail;
  Object? _error;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _mail = null;
      _error = null;
    });
    try {
      var mail = await widget.api.readMessage(widget.message);
      if (!mail.seen) {
        await widget.api.setSeen(mail, true);
        mail = mail.withFlag(kFlagSeen, true);
      }
      if (mounted) {
        setState(() => _mail = mail);
        widget.onChanged(mail, false);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
      if (e is UnauthorizedException) await widget.onError(e);
    }
  }

  Future<void> _action(
    Future<void> Function() action, {
    MailMessage? updated,
    bool removed = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      final mail = updated ?? _mail!;
      setState(() => _mail = mail);
      widget.onChanged(mail, removed);
      if (removed && Navigator.of(context).canPop()) Navigator.pop(context);
    } catch (e) {
      await widget.onError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attachment(MailAttachment a, bool docs) async {
    await _action(() async {
      if (docs) {
        await widget.api.archiveAttachmentToDocs(_mail!, a.index);
        if (mounted) {
          showSnack(context, tr('savedToDocs', {'name': a.filename}));
        }
      } else {
        final bytes = await widget.api.downloadAttachment(_mail!, a.index);
        final directory = await getTemporaryDirectory();
        final safe = a.filename
            .replaceAll(RegExp(r'[^\w.\- ]'), '_')
            .replaceAll(RegExp(r'^\.+'), '_');
        final file = File(
          '${directory.path}/mail-${_mail!.uid}-${a.index}-${safe.isEmpty ? 'attachment' : safe}',
        );
        await file.writeAsBytes(bytes);
        final result = await OpenFilex.open(file.path);
        if (result.type != ResultType.done && mounted) {
          showSnack(context, tr('errOpenFile', {'name': a.filename}));
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = _mail;
    if (_error != null) {
      return StatusView(
        icon: Icons.error_outline,
        message: tr('errLoadMessage'),
        actionLabel: tr('retry'),
        onAction: _load,
      );
    }
    if (m == null) return const Center(child: CircularProgressIndicator());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(),
        Flexible(
          flex: 0,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .45,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    subjectLabel(m),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text('${tr('from')}: ${MailAddress.joinFormatted(m.from)}'),
                  Text('${tr('to')}: ${MailAddress.joinFormatted(m.to)}'),
                  if (m.cc.isNotEmpty)
                    Text('${tr('cc')}: ${MailAddress.joinFormatted(m.cc)}'),
                  Text(formatFullDate(context, m.date)),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        label: Text(tr('reply')),
                        onPressed: _busy
                            ? null
                            : () => widget.onCompose(m, false, false),
                      ),
                      ActionChip(
                        label: Text(tr('replyAll')),
                        onPressed: _busy
                            ? null
                            : () => widget.onCompose(m, false, true),
                      ),
                      ActionChip(
                        label: Text(tr('forward')),
                        onPressed: _busy
                            ? null
                            : () => widget.onCompose(m, true, false),
                      ),
                      IconButton(
                        tooltip: tr(m.flagged ? 'unstar' : 'star'),
                        icon: Icon(m.flagged ? Icons.star : Icons.star_border),
                        onPressed: _busy
                            ? null
                            : () => _action(
                                () => widget.api.setFlagged(m, !m.flagged),
                                updated: m.withFlag(kFlagFlagged, !m.flagged),
                              ),
                      ),
                      IconButton(
                        tooltip: tr(m.seen ? 'markUnread' : 'markRead'),
                        icon: const Icon(Icons.mark_email_unread_outlined),
                        onPressed: _busy
                            ? null
                            : () => _action(
                                () => widget.api.setSeen(m, !m.seen),
                                updated: m.withFlag(kFlagSeen, !m.seen),
                              ),
                      ),
                      IconButton(
                        tooltip: tr('moveTo'),
                        icon: const Icon(Icons.drive_file_move_outline),
                        onPressed: _busy
                            ? null
                            : () async {
                                try {
                                  final boxes = await widget.api.boxes(
                                    account: m.account,
                                  );
                                  if (!context.mounted) return;
                                  final destination = await showDialog<String>(
                                    context: context,
                                    builder: (c) => SimpleDialog(
                                      title: Text(tr('moveTo')),
                                      children: [
                                        for (final f
                                            in MailboxFolder.sorted(
                                              boxes,
                                            ).where(
                                              (f) =>
                                                  !f.virtual && f.path != m.box,
                                            ))
                                          SimpleDialogOption(
                                            onPressed: () =>
                                                Navigator.pop(c, f.path),
                                            child: Text(folderLabel(f)),
                                          ),
                                      ],
                                    ),
                                  );
                                  if (destination != null && mounted) {
                                    await _action(
                                      () => widget.api.moveMessage(
                                        m,
                                        destination,
                                      ),
                                      removed: true,
                                    );
                                  }
                                } catch (e) {
                                  await widget.onError(e);
                                }
                              },
                      ),
                      IconButton(
                        tooltip: tr('delete'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _busy
                            ? null
                            : () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: Text(tr('delete')),
                                    content: Text(subjectLabel(m)),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: Text(tr('cancel')),
                                      ),
                                      TextButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: Text(tr('delete')),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true && mounted) {
                                  await _action(
                                    () => widget.api.deleteMessage(m),
                                    removed: true,
                                  );
                                }
                              },
                      ),
                    ],
                  ),
                  for (final a in m.visibleAttachments)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(a.filename),
                      subtitle: Text(formatBytes(a.size)),
                      onTap: _busy ? null : () => _attachment(a, false),
                      trailing: a.canArchiveToDocs
                          ? IconButton(
                              tooltip: tr('saveToDocs'),
                              icon: const Icon(Icons.archive_outlined),
                              onPressed: _busy
                                  ? null
                                  : () => _attachment(a, true),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: m.html.isNotEmpty
              ? HtmlMailBody(html: m.html)
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    m.text.isEmpty ? tr('emptyBody') : m.text,
                  ),
                ),
        ),
      ],
    );
  }
}
