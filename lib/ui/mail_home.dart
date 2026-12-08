import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

import '../api/mail_api.dart';
import '../auth/mail_auth.dart';
import '../models/mail_models.dart';
import '../services/mail_notifications.dart';
import '../l10n.dart';
import '../theme.dart';
import 'calendar_view.dart';
import 'common.dart';
import 'html_body.dart';
import 'compose_screen.dart';
import 'event_screen.dart';
import 'message_tile.dart';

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
  final _searchFocus = FocusNode();
  Timer? _timer;
  bool _loading = true, _calendarLoading = false, _unread = false;
  bool _calendarLoaded = false, _fabExtended = true;

  /// A follow-up page came back empty: stop auto-loading until a full refresh.
  bool _exhausted = false;

  /// Set after the first successful load; hides the offline banner.
  bool _online = false;

  /// Swipe actions waiting for their undo window to pass, by message key.
  final Map<String, Future<void> Function()> _pending = {};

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
        showSnack(context, tr('sessionExpired'), icon: Icons.lock_clock);
        widget.onSignedOut();
      }
    } else if (mounted) {
      showSnack(context, tr('errAction', {'error': errorText(e)}), error: true);
    }
  }

  MailboxFolder get _folder =>
      _boxes.where((f) => f.path == _box).firstOrNull ??
      MailboxFolder(name: _box, path: _box);

  MailboxFolder? get _archiveFolder => _boxes
      .where((f) => f.kind == FolderKind.archive && !f.virtual)
      .firstOrNull;

  String get _query => _search.text.trim();

  Future<void> _refresh({bool more = false}) async {
    final generation = ++_generation;
    final box = _box, account = _account, query = _query;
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
        final fresh = result.messages
            .where((m) => !_pending.containsKey(m.key))
            .toList();
        _messages = more ? [..._messages, ...fresh] : fresh;
        _exhausted = more && result.messages.isEmpty;
        _online = true;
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
      if (mounted) {
        setState(() {
          _events = events;
          _calendarLoaded = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _calendarError = errorText(e));
      if (e is UnauthorizedException) await _failed(e);
    } finally {
      if (mounted) setState(() => _calendarLoading = false);
    }
  }

  void _selectTab(int tab) {
    if (tab == _tab) return;
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = tab;
      _fabExtended = true;
    });
    if (tab == 1) _calendar();
  }

  void _selectFolder({String? account, required String box}) {
    HapticFeedback.selectionClick();
    setState(() {
      if (account != null) _account = account;
      _box = box;
      _opened = null;
      _messages = [];
      _search.clear();
    });
    _refresh();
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
        fullscreenDialog: true,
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
          appBar: AppBar(),
          body: SafeArea(top: false, child: _reader(m)),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Widget _reader(MailMessage m) => MailReader(
    key: ValueKey(m.key),
    api: widget.api,
    message: m,
    archiveBox: m.box == _archiveFolder?.path ? null : _archiveFolder?.path,
    onError: _failed,
    onMailto: (address) => _compose(address: address),
    onCompose: (full, forward, all) =>
        _compose(message: full, forward: forward, all: all),
    onChanged: (updated, removed) {
      if (!mounted) return;
      setState(() {
        final before = _messages.length;
        _messages = _messages
            .map((x) => x.key == updated.key ? updated : x)
            .where((x) => !removed || x.key != updated.key)
            .toList();
        if (removed) {
          _total = math.max(0, _total - (before - _messages.length));
          _opened = null;
        }
      });
    },
  );

  /// Removes [m] from the list right away and runs [commit] once the undo
  /// window has passed (or immediately when [undoable] is false).
  void _removeWithUndo(
    MailMessage m, {
    required String done,
    required IconData icon,
    required Future<void> Function() commit,
    bool undoable = true,
  }) {
    final index = _messages.indexWhere((x) => x.key == m.key);
    if (index < 0) return;
    final box = _box, account = _account;
    HapticFeedback.mediumImpact();
    setState(() {
      _messages = [..._messages]..removeAt(index);
      _total = math.max(0, _total - 1);
      if (_opened?.key == m.key) _opened = null;
    });
    void restore() {
      if (!mounted || _box != box || _account != account) return;
      if (_messages.any((x) => x.key == m.key)) return;
      setState(() {
        _messages = [..._messages]
          ..insert(math.min(index, _messages.length), m);
        _total++;
      });
    }

    Future<void> run() async {
      final action = _pending.remove(m.key);
      if (action == null) return;
      try {
        await action();
      } catch (e) {
        restore();
        await _failed(e);
      }
    }

    _pending[m.key] = commit;
    if (!undoable) {
      run().then((_) {
        if (mounted) showSnack(context, done, icon: icon);
      });
      return;
    }
    final snack = showSnack(
      context,
      done,
      icon: icon,
      action: SnackBarAction(
        label: tr('undo'),
        onPressed: () {
          if (_pending.remove(m.key) != null) {
            HapticFeedback.selectionClick();
            restore();
          }
        },
      ),
    );
    snack?.closed.then((_) => run());
    // Fallback for when the snackbar stays up (e.g. accessible navigation).
    Timer(const Duration(seconds: 8), run);
  }

  /// Decides whether a swipe dismisses the row; read toggles happen in place.
  Future<bool> _swipe(MailMessage m, SwipeAction action) async {
    switch (action) {
      case SwipeAction.toggleRead:
        HapticFeedback.selectionClick();
        final updated = m.withFlag(kFlagSeen, !m.seen);
        _replace(updated);
        try {
          await widget.api.setSeen(m, !m.seen);
        } catch (e) {
          _replace(m);
          await _failed(e);
        }
        return false;
      case SwipeAction.archive:
        return _archiveFolder != null;
      case SwipeAction.trash:
        return true;
      case SwipeAction.deleteForever:
        return confirmDialog(
          context,
          title: tr('deleteForeverConfirm'),
          message: subjectLabel(m),
          confirmLabel: tr('deleteForever'),
          destructive: true,
          icon: Icons.delete_forever_outlined,
        );
    }
  }

  void _dismissed(MailMessage m, SwipeAction action) {
    switch (action) {
      case SwipeAction.toggleRead:
        return;
      case SwipeAction.archive:
        final target = _archiveFolder!.path;
        _removeWithUndo(
          m,
          done: tr('archived'),
          icon: Icons.archive_outlined,
          commit: () => widget.api.moveMessage(m, target),
        );
      case SwipeAction.trash:
        _removeWithUndo(
          m,
          done: tr('movedToTrash'),
          icon: Icons.delete_outline,
          commit: () => widget.api.deleteMessage(m),
        );
      case SwipeAction.deleteForever:
        _removeWithUndo(
          m,
          done: tr('deletedForever'),
          icon: Icons.delete_forever_outlined,
          commit: () => widget.api.deleteMessage(m),
          undoable: false,
        );
    }
  }

  void _replace(MailMessage updated) {
    if (!mounted) return;
    setState(() {
      _messages = [
        for (final x in _messages) x.key == updated.key ? updated : x,
      ];
    });
  }

  Widget _folderList({required VoidCallback? onPicked, bool header = true}) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.lg),
      children: [
        if (header)
          SectionHeader(
            tr('folders'),
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.sm,
              Space.md,
              Space.sm,
            ),
          ),
        if (_accounts.length > 1) ...[
          SectionHeader(
            tr('mailboxes'),
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.sm,
              Space.md,
              Space.xs,
            ),
          ),
          for (final a in _accounts)
            ListTile(
              leading: SenderAvatar(label: a, radius: 16),
              title: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: a == _account
                  ? Icon(Icons.check, color: theme.colorScheme.primary)
                  : null,
              onTap: () {
                onPicked?.call();
                if (a != _account) _selectFolder(account: a, box: 'INBOX');
              },
            ),
          const Divider(height: Space.lg),
        ],
        if (_boxes.isEmpty && _loading)
          const Padding(
            padding: EdgeInsets.all(Space.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
        for (final f in _boxes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: ListTile(
              leading: Icon(folderIcon(f)),
              title: Text(
                folderLabel(f),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              selected: f.path == _box,
              onTap: () {
                onPicked?.call();
                if (f.path != _box) _selectFolder(box: f.path);
              },
            ),
          ),
      ],
    );
  }

  Future<void> _folders() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(c).height * .75,
        ),
        child: _folderList(onPicked: () => Navigator.pop(c)),
      ),
    );
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.sm),
    child: TextField(
      controller: _search,
      focusNode: _searchFocus,
      textInputAction: TextInputAction.search,
      onTapOutside: (_) => _searchFocus.unfocus(),
      decoration: InputDecoration(
        hintText: tr('searchHint', {'folder': folderLabel(_folder)}),
        prefixIcon: const Icon(Icons.search),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
        ),
        fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        suffixIcon: ValueListenableBuilder(
          valueListenable: _search,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: tr('closeSearch'),
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _search.clear();
                    _searchFocus.unfocus();
                    _refresh();
                  },
                ),
        ),
      ),
      onSubmitted: (_) => _refresh(),
    ),
  );

  Widget _emptyOrError() {
    if (_error != null) {
      return StatusView(
        key: const ValueKey('error'),
        icon: Icons.cloud_off,
        tone: StatusTone.error,
        title: tr('errLoadMessages'),
        message: _error!,
        scrollable: true,
        actionLabel: tr('retry'),
        onAction: _refresh,
      );
    }
    if (_query.isNotEmpty) {
      return StatusView(
        key: const ValueKey('search-empty'),
        icon: Icons.search_off,
        message: tr('searchEmpty', {'query': _query}),
        scrollable: true,
        actionLabel: tr('closeSearch'),
        actionIcon: Icons.close,
        onAction: () {
          _search.clear();
          _refresh();
        },
      );
    }
    if (_unread) {
      return StatusView(
        key: const ValueKey('unread-empty'),
        icon: Icons.mark_email_read_outlined,
        title: tr('allCaughtUp'),
        message: tr('emptyUnread'),
        scrollable: true,
        actionLabel: tr('showAll'),
        actionIcon: Icons.all_inbox_outlined,
        onAction: () {
          setState(() => _unread = false);
          _refresh();
        },
      );
    }
    return StatusView(
      key: const ValueKey('empty'),
      icon: folderIcon(_folder),
      message: tr('emptyFolder', {'folder': folderLabel(_folder)}),
      scrollable: true,
      actionLabel: tr('refresh'),
      onAction: _refresh,
    );
  }

  Widget _list(bool wide) {
    final trash = _folder.kind == FolderKind.trash;
    final archive = _archiveFolder;
    final canArchive =
        archive != null && archive.path != _box && !trash && _query.isEmpty;
    final firstLoad = _loading && _messages.isEmpty && _error == null;
    final Widget body;
    if (firstLoad) {
      body = const SkeletonList(key: ValueKey('skeleton'));
    } else if (_messages.isEmpty) {
      body = _emptyOrError();
    } else {
      final more = _messages.length < _total;
      body = ListView.builder(
        key: const ValueKey('list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: _messages.length + (more ? 1 : 0),
        itemBuilder: (_, i) {
          if (i == _messages.length) {
            // Infinite scroll: fetch the next page when the footer shows.
            if (!_loading && _error == null && !_exhausted) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_loading && _error == null && !_exhausted) {
                  _refresh(more: true);
                }
              });
            }
            return Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Center(
                child: _loading
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : OutlinedButton(
                        onPressed: () => _refresh(more: true),
                        child: Text(tr('loadMore')),
                      ),
              ),
            );
          }
          final m = _messages[i];
          return MessageTile(
            key: ValueKey(m.key),
            message: m,
            selected: wide && _opened?.key == m.key,
            startAction: canArchive
                ? SwipeAction.archive
                : SwipeAction.toggleRead,
            endAction: trash ? SwipeAction.deleteForever : SwipeAction.trash,
            onSwipe: (a) => _swipe(m, a),
            onDismissed: (a) => _dismissed(m, a),
            onTap: () => _open(m, wide),
          );
        },
      );
    }
    return Column(
      children: [
        _searchField(),
        SizedBox(
          height: 2,
          child: _loading && !firstLoad
              ? const LinearProgressIndicator()
              : null,
        ),
        AnimatedSize(
          duration: Motion.medium,
          child: _error != null && _messages.isNotEmpty
              ? InlineErrorBanner(message: _error!, onRetry: _refresh)
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: NotificationListener<UserScrollNotification>(
            onNotification: (n) {
              final extend = n.direction != ScrollDirection.reverse;
              if (n.direction != ScrollDirection.idle &&
                  extend != _fabExtended) {
                setState(() => _fabExtended = extend);
              }
              return false;
            },
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: AnimatedSwitcher(duration: Motion.medium, child: body),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _editEvent([CalendarEventItem? event]) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        fullscreenDialog: event == null,
        builder: (_) => EventScreen(api: widget.api, event: event),
      ),
    );
    if (changed == true && mounted) _calendar();
  }

  Widget _calendarView() {
    final Widget child;
    if (_calendarLoading && !_calendarLoaded) {
      child = const SkeletonList(
        key: ValueKey('skeleton'),
        avatar: false,
        rows: 6,
      );
    } else if (_calendarError != null && _events.isEmpty) {
      child = RefreshIndicator(
        key: const ValueKey('error'),
        onRefresh: _calendar,
        child: StatusView(
          icon: Icons.cloud_off,
          tone: StatusTone.error,
          title: tr('errLoadCalendar'),
          message: _calendarError!,
          scrollable: true,
          actionLabel: tr('retry'),
          onAction: _calendar,
        ),
      );
    } else if (_events.isEmpty) {
      child = RefreshIndicator(
        key: const ValueKey('empty'),
        onRefresh: _calendar,
        child: StatusView(
          icon: Icons.event_available_outlined,
          title: tr('calendarEmptyTitle'),
          message: tr('calendarEmpty'),
          scrollable: true,
          actionLabel: tr('newEvent'),
          actionIcon: Icons.add,
          onAction: _editEvent,
        ),
      );
    } else {
      child = CalendarAgenda(
        key: const ValueKey('agenda'),
        events: _events,
        onOpen: _editEvent,
        onRefresh: _calendar,
      );
    }
    return Column(
      children: [
        SizedBox(
          height: 2,
          child: _calendarLoading && _calendarLoaded
              ? const LinearProgressIndicator()
              : null,
        ),
        if (_calendarError != null && _events.isNotEmpty)
          InlineErrorBanner(message: _calendarError!, onRetry: _calendar),
        Expanded(
          child: AnimatedSwitcher(duration: Motion.medium, child: child),
        ),
      ],
    );
  }

  Future<void> _logout() async {
    final confirmed = await confirmDialog(
      context,
      title: tr('signOut'),
      message: tr('signOutConfirm'),
      confirmLabel: tr('signOut'),
      destructive: true,
      icon: Icons.logout,
    );
    if (!confirmed) return;
    HapticFeedback.mediumImpact();
    await widget.auth.logout();
    await MailNotifications.instance.reset();
    if (mounted) widget.onSignedOut();
  }

  Widget _accountView() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final email = widget.session.email ?? '';
    final name = (widget.session.displayName ?? '').trim();
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(Space.lg),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: Row(
                  children: [
                    SenderAvatar(
                      label: name.isEmpty ? email : name,
                      radius: 28,
                    ),
                    const SizedBox(width: Space.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('signedInAs'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: Space.xxs),
                          if (name.isNotEmpty)
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: name.isEmpty
                                ? theme.textTheme.titleMedium
                                : theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_accounts.length > 1) ...[
              SectionHeader(tr('mailboxes')),
              Card(
                child: Column(
                  children: [
                    for (final a in _accounts)
                      ListTile(
                        leading: const Icon(Icons.inbox_outlined),
                        title: Text(
                          a,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: a == _account
                            ? Icon(Icons.check, color: scheme.primary)
                            : null,
                        onTap: a == _account
                            ? null
                            : () {
                                _selectFolder(account: a, box: 'INBOX');
                                _selectTab(0);
                              },
                      ),
                  ],
                ),
              ),
            ],
            SectionHeader(tr('language')),
            Card(
              child: ListTile(
                leading: const Icon(Icons.translate),
                title: Text(tr('languageName')),
                subtitle: Text(tr('languageHint')),
              ),
            ),
            const SizedBox(height: Space.xl),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: .5)),
              ),
              onPressed: _logout,
              icon: const Icon(Icons.logout),
              label: Text(tr('signOut')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    // Commit swipe actions whose undo window is still open.
    for (final commit in _pending.values) {
      unawaited(commit().then((_) {}, onError: (_) {}));
    }
    _pending.clear();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= kSplitBreakpoint;
    final extraWide = width >= kWideBreakpoint;
    final scheme = Theme.of(context).colorScheme;
    final destinations = [
      (Icons.mail_outline, Icons.mail, 'navMail'),
      (Icons.calendar_today_outlined, Icons.calendar_today, 'navCalendar'),
      (Icons.person_outline, Icons.person, 'navAccount'),
    ];
    final Widget content = switch (_tab) {
      0 when wide => Row(
        children: [
          if (extraWide) ...[
            SizedBox(width: 260, child: _folderList(onPicked: null)),
            const VerticalDivider(width: 1),
          ],
          SizedBox(width: extraWide ? 380 : 340, child: _list(true)),
          const VerticalDivider(width: 1),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: _opened == null
                  ? StatusView(
                      key: const ValueKey('none'),
                      icon: Icons.mark_email_read_outlined,
                      message: tr('selectMessage'),
                    )
                  : HeroMode(
                      // List and reader are on screen together here.
                      key: ValueKey(_opened!.key),
                      enabled: false,
                      child: _reader(_opened!),
                    ),
            ),
          ),
        ],
      ),
      0 => _list(false),
      1 => _calendarView(),
      _ => _accountView(),
    };
    final Widget? fab = switch (_tab) {
      0 => FloatingActionButton.extended(
        heroTag: 'fab-compose',
        tooltip: tr('compose'),
        onPressed: () {
          HapticFeedback.lightImpact();
          _compose();
        },
        isExtended: _fabExtended,
        icon: const Icon(Icons.edit_outlined),
        label: Text(tr('compose')),
      ),
      1 => FloatingActionButton.extended(
        heroTag: 'fab-event',
        tooltip: tr('newEvent'),
        onPressed: () {
          HapticFeedback.lightImpact();
          _editEvent();
        },
        icon: const Icon(Icons.add),
        label: Text(tr('newEvent')),
      ),
      _ => null,
    };
    final title = _tab == 0
        ? (_query.isNotEmpty
              ? tr('searchResults', {'query': _query})
              : folderLabel(_folder))
        : tr(_tab == 1 ? 'calendarTitle' : 'accountTitle');
    final mailbox = _accounts.length > 1 ? _account : null;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (_tab == 0 && mailbox != null)
              Text(
                mailbox,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        leading: _tab == 0 && !extraWide
            ? IconButton(
                tooltip: tr('openFolders'),
                icon: const Icon(Icons.menu),
                onPressed: _folders,
              )
            : null,
        automaticallyImplyLeading: false,
        actions: [
          if (_tab == 0) ...[
            IconButton(
              tooltip: tr('filterUnread'),
              isSelected: _unread,
              icon: const Icon(Icons.mark_email_unread_outlined),
              selectedIcon: const Icon(Icons.mark_email_unread),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _unread = !_unread);
                _refresh();
              },
            ),
            IconButton(
              tooltip: tr('refresh'),
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _refresh,
            ),
          ],
          if (_tab == 1)
            IconButton(
              tooltip: tr('refresh'),
              icon: const Icon(Icons.refresh),
              onPressed: _calendarLoading ? null : _calendar,
            ),
          const SizedBox(width: Space.xs),
        ],
      ),
      floatingActionButton: AnimatedSwitcher(
        duration: Motion.fast,
        transitionBuilder: (child, a) =>
            ScaleTransition(scale: a, child: child),
        child: fab ?? const SizedBox.shrink(key: ValueKey('no-fab')),
      ),
      body: Column(
        children: [
          if (widget.session.offline && !_online)
            MaterialBanner(
              content: Text(tr('offline')),
              leading: const Icon(Icons.cloud_off),
              actions: [
                TextButton(onPressed: _refresh, child: Text(tr('retry'))),
              ],
            ),
          Expanded(
            child: wide
                ? Row(
                    children: [
                      SafeArea(
                        right: false,
                        top: false,
                        child: NavigationRail(
                          selectedIndex: _tab,
                          onDestinationSelected: _selectTab,
                          labelType: NavigationRailLabelType.all,
                          groupAlignment: -1,
                          destinations: [
                            for (final d in destinations)
                              NavigationRailDestination(
                                icon: Icon(d.$1),
                                selectedIcon: Icon(d.$2),
                                label: Text(tr(d.$3)),
                              ),
                          ],
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: SafeArea(
                          left: false,
                          top: false,
                          child: AnimatedSwitcher(
                            duration: Motion.medium,
                            child: KeyedSubtree(
                              key: ValueKey(_tab),
                              child: content,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : SafeArea(
                    top: false,
                    bottom: false,
                    child: AnimatedSwitcher(
                      duration: Motion.medium,
                      child: KeyedSubtree(key: ValueKey(_tab), child: content),
                    ),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _selectTab,
              destinations: [
                for (final d in destinations)
                  NavigationDestination(
                    icon: Icon(d.$1),
                    selectedIcon: Icon(d.$2),
                    label: tr(d.$3),
                  ),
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
    this.onMailto,
    this.archiveBox,
  });
  final MailApi api;
  final MailMessage message;
  final Future<void> Function(Object) onError;
  final void Function(MailMessage, bool) onChanged;
  final void Function(MailMessage, bool, bool) onCompose;
  final void Function(String address)? onMailto;

  /// Archive folder path; when set the reader offers a one-tap archive.
  final String? archiveBox;
  @override
  State<MailReader> createState() => _MailReaderState();
}

class _MailReaderState extends State<MailReader> {
  MailMessage? _mail;
  Object? _error;
  bool _busy = false, _details = false;
  int? _downloading;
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
    String? done,
    IconData? doneIcon,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await action();
      if (!mounted) return;
      final mail = updated ?? _mail!;
      setState(() => _mail = mail);
      widget.onChanged(mail, removed);
      if (done != null && messenger != null) {
        HapticFeedback.mediumImpact();
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                if (doneIcon != null) ...[
                  Icon(
                    doneIcon,
                    size: 20,
                    color: Theme.of(context).colorScheme.onInverseSurface,
                  ),
                  const SizedBox(width: Space.md),
                ],
                Expanded(child: Text(done)),
              ],
            ),
          ),
        );
      }
      if (removed && Navigator.of(context).canPop()) Navigator.pop(context);
    } catch (e) {
      await widget.onError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attachment(MailAttachment a, bool docs) async {
    setState(() => _downloading = a.index);
    try {
      await _action(() async {
        if (docs) {
          await widget.api.archiveAttachmentToDocs(_mail!, a.index);
          if (mounted) {
            showSnack(
              context,
              tr('savedToDocs', {'name': a.filename}),
              icon: Icons.cloud_done_outlined,
            );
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
            showSnack(
              context,
              tr('errOpenFile', {'name': a.filename}),
              error: true,
            );
          }
        }
      });
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  Future<void> _move(MailMessage m) async {
    try {
      final boxes = await widget.api.boxes(account: m.account);
      if (!mounted) return;
      final targets = MailboxFolder.sorted(boxes)
          .where((f) => !f.virtual && f.path != m.box)
          .toList();
      final destination = await showModalBottomSheet<MailboxFolder>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.lg),
            children: [
              SectionHeader(
                tr('moveTo'),
                padding: const EdgeInsets.fromLTRB(
                  Space.md,
                  0,
                  Space.md,
                  Space.sm,
                ),
              ),
              for (final f in targets)
                ListTile(
                  leading: Icon(folderIcon(f)),
                  title: Text(
                    folderLabel(f),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(c, f),
                ),
            ],
          ),
        ),
      );
      if (destination != null && mounted) {
        await _action(
          () => widget.api.moveMessage(m, destination.path),
          removed: true,
          done: tr('movedTo', {'folder': folderLabel(destination)}),
          doneIcon: Icons.drive_file_move_outline,
        );
      }
    } catch (e) {
      await widget.onError(e);
    }
  }

  Future<void> _delete(MailMessage m) async {
    final confirmed = await confirmDialog(
      context,
      title: tr('deleteConfirm'),
      message: subjectLabel(m),
      confirmLabel: tr('delete'),
      destructive: true,
      icon: Icons.delete_outline,
    );
    if (confirmed && mounted) {
      await _action(
        () => widget.api.deleteMessage(m),
        removed: true,
        done: tr('movedToTrash'),
        doneIcon: Icons.delete_outline,
      );
    }
  }

  Widget _skeleton() => Pulse(
    child: Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Semantics(
        label: tr('loading'),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FractionallySizedBox(
              widthFactor: .8,
              child: SkeletonBox(height: 22),
            ),
            SizedBox(height: Space.lg),
            Row(
              children: [
                SkeletonBox(width: 44, height: 44, circle: true),
                SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(
                        widthFactor: .5,
                        child: SkeletonBox(height: 14),
                      ),
                      SizedBox(height: Space.sm),
                      FractionallySizedBox(
                        widthFactor: .35,
                        child: SkeletonBox(height: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: Space.xl),
            SkeletonBox(height: 12),
            SizedBox(height: Space.sm),
            SkeletonBox(height: 12),
            SizedBox(height: Space.sm),
            FractionallySizedBox(
              widthFactor: .7,
              child: SkeletonBox(height: 12),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _header(MailMessage m) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = MailColors.of(context);
    final sender = m.sender;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    Widget addressLine(String label, List<MailAddress> list) => Padding(
      padding: const EdgeInsets.only(top: Space.xxs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: muted?.copyWith(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: MailAddress.joinFormatted(list)),
          ],
        ),
        style: theme.textTheme.bodySmall,
      ),
    );
    final busy = _busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(subjectLabel(m), style: theme.textTheme.titleLarge),
        const SizedBox(height: Space.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: 'avatar-${m.key}',
              child: SenderAvatar(label: senderLabel(m), radius: 22),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    senderLabel(m),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  if (sender != null &&
                      sender.name.isNotEmpty &&
                      sender.address.isNotEmpty)
                    Text(
                      sender.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  Text(formatFullDate(context, m.date), style: muted),
                ],
              ),
            ),
            IconButton(
              tooltip: tr(m.flagged ? 'unstar' : 'star'),
              icon: AnimatedSwitcher(
                duration: Motion.fast,
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Icon(
                  m.flagged ? Icons.star : Icons.star_border,
                  key: ValueKey(m.flagged),
                  color: m.flagged ? colors.star : null,
                ),
              ),
              onPressed: busy
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      _action(
                        () => widget.api.setFlagged(m, !m.flagged),
                        updated: m.withFlag(kFlagFlagged, !m.flagged),
                      );
                    },
            ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => setState(() => _details = !_details),
            icon: AnimatedRotation(
              turns: _details ? .5 : 0,
              duration: Motion.fast,
              child: const Icon(Icons.expand_more, size: 20),
            ),
            label: Text(tr(_details ? 'hideDetails' : 'details')),
          ),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: _details
              ? Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      addressLine(tr('from'), m.from),
                      addressLine(tr('to'), m.to),
                      if (m.cc.isNotEmpty) addressLine(tr('cc'), m.cc),
                      if (m.replyTo.isNotEmpty)
                        addressLine(tr('replyToLabel'), m.replyTo),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonalIcon(
              onPressed: busy ? null : () => widget.onCompose(m, false, false),
              icon: const Icon(Icons.reply),
              label: Text(tr('reply')),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : () => widget.onCompose(m, false, true),
              icon: const Icon(Icons.reply_all),
              label: Text(tr('replyAll')),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : () => widget.onCompose(m, true, false),
              icon: const Icon(Icons.forward),
              label: Text(tr('forward')),
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.xs,
          children: [
            if (widget.archiveBox != null)
              IconButton(
                tooltip: tr('archive'),
                icon: const Icon(Icons.archive_outlined),
                onPressed: busy
                    ? null
                    : () => _action(
                        () => widget.api.moveMessage(m, widget.archiveBox!),
                        removed: true,
                        done: tr('archived'),
                        doneIcon: Icons.archive_outlined,
                      ),
              ),
            IconButton(
              tooltip: tr(m.seen ? 'markUnread' : 'markRead'),
              icon: Icon(
                m.seen
                    ? Icons.mark_email_unread_outlined
                    : Icons.mark_email_read_outlined,
              ),
              onPressed: busy
                  ? null
                  : () => _action(
                      () => widget.api.setSeen(m, !m.seen),
                      updated: m.withFlag(kFlagSeen, !m.seen),
                      done: m.seen ? tr('markedUnread') : null,
                    ),
            ),
            IconButton(
              tooltip: tr('moveTo'),
              icon: const Icon(Icons.drive_file_move_outline),
              onPressed: busy ? null : () => _move(m),
            ),
            IconButton(
              tooltip: tr('delete'),
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : () => _delete(m),
            ),
          ],
        ),
        if (m.visibleAttachments.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Text(
            '${tr('attachments')} · ${m.visibleAttachments.length}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final a in m.visibleAttachments)
                AttachmentChip(
                  attachment: a,
                  loading: _downloading == a.index,
                  enabled: !busy,
                  onOpen: () => _attachment(a, false),
                  onSaveToDocs: a.canArchiveToDocs
                      ? () => _attachment(a, true)
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _mail;
    final Widget child;
    if (_error != null) {
      child = StatusView(
        key: const ValueKey('error'),
        icon: Icons.error_outline,
        tone: StatusTone.error,
        message: tr('errLoadMessage'),
        actionLabel: tr('retry'),
        onAction: _load,
      );
    } else if (m == null) {
      child = KeyedSubtree(key: const ValueKey('loading'), child: _skeleton());
    } else {
      child = Column(
        key: const ValueKey('mail'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: _busy ? const LinearProgressIndicator() : null,
          ),
          Flexible(
            flex: 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .5,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.sm,
                  Space.lg,
                  Space.md,
                ),
                child: _header(m),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: m.html.isNotEmpty
                ? HtmlMailBody(html: m.html, onMailto: widget.onMailto)
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(Space.lg),
                    child: SelectableText(
                      m.text.isEmpty ? tr('emptyBody') : m.text,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        height: 1.5,
                        color: m.text.isEmpty
                            ? Theme.of(context).colorScheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                  ),
          ),
        ],
      );
    }
    return AnimatedSwitcher(duration: Motion.medium, child: child);
  }
}

/// Compact attachment card: type icon, name, size; tap opens, the cloud
/// button saves to Docs.
class AttachmentChip extends StatelessWidget {
  const AttachmentChip({
    super.key,
    required this.attachment,
    required this.onOpen,
    this.onSaveToDocs,
    this.loading = false,
    this.enabled = true,
  });

  final MailAttachment attachment;
  final VoidCallback onOpen;
  final VoidCallback? onSaveToDocs;
  final bool loading, enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final a = attachment;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280, minHeight: 56),
      child: Material(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onOpen : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.sm,
              Space.xs,
              Space.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: loading
                      ? const Padding(
                          padding: EdgeInsets.all(2),
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : Icon(
                          attachmentIcon(a.contentType, a.filename),
                          color: scheme.primary,
                        ),
                ),
                const SizedBox(width: Space.md),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        a.filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        formatBytes(a.size),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onSaveToDocs != null)
                  IconButton(
                    tooltip: tr('saveToDocs'),
                    icon: const Icon(Icons.cloud_upload_outlined, size: 20),
                    onPressed: enabled ? onSaveToDocs : null,
                  )
                else
                  const SizedBox(width: Space.sm),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
