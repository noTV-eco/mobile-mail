import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';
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
import 'toolbar.dart';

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
  bool _calendarLoaded = false, _searching = false;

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
        showSnack(context, tr('sessionExpired'));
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
    setState(() => _tab = tab);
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
        builder: (c) => Scaffold(
          backgroundColor: Theme.of(c).colorScheme.surface,
          body: SafeArea(
            bottom: false,
            child: _reader(m, onBack: () => Navigator.maybePop(c)),
          ),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Widget _reader(MailMessage m, {VoidCallback? onBack}) => MailReader(
    key: ValueKey(m.key),
    api: widget.api,
    message: m,
    onBack: onBack,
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
        if (mounted) showSnack(context, done);
      });
      return;
    }
    final snack = showSnack(
      context,
      done,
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
          commit: () => widget.api.moveMessage(m, target),
        );
      case SwipeAction.trash:
        _removeWithUndo(
          m,
          done: tr('movedToTrash'),
          commit: () => widget.api.deleteMessage(m),
        );
      case SwipeAction.deleteForever:
        _removeWithUndo(
          m,
          done: tr('deletedForever'),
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
    final scheme = theme.colorScheme;
    Widget check(bool on) => on
        ? Icon(Icons.check_rounded, color: scheme.onSurface)
        : const SizedBox(width: 24);
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.lg),
      children: [
        if (_accounts.length > 1) ...[
          GroupTitle(
            tr('mailboxes'),
            padding: const EdgeInsets.fromLTRB(
              Space.margin,
              Space.sm,
              Space.margin,
              Space.xs,
            ),
          ),
          for (final a in _accounts)
            ListTile(
              title: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis),
              selected: a == _account,
              trailing: check(a == _account),
              onTap: () {
                onPicked?.call();
                if (a != _account) _selectFolder(account: a, box: 'INBOX');
              },
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Space.sm),
            child: Divider(),
          ),
        ],
        if (header || _accounts.length > 1)
          GroupTitle(
            tr('folders'),
            padding: const EdgeInsets.fromLTRB(
              Space.margin,
              Space.md,
              Space.margin,
              Space.xs,
            ),
          ),
        if (_boxes.isEmpty && _loading)
          const Padding(
            padding: EdgeInsets.all(Space.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
        for (final f in _boxes)
          ListTile(
            leading: Icon(folderIcon(f)),
            title: Text(
              folderLabel(f),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: f.path == _box
                  ? theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
            selected: f.path == _box,
            onTap: () {
              onPicked?.call();
              if (f.path != _box) _selectFolder(box: f.path);
            },
          ),
      ],
    );
  }

  Future<void> _folders() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(c).height * .75,
        ),
        child: _folderList(onPicked: () => Navigator.pop(c), header: false),
      ),
    );
  }

  void _openSearch() {
    HapticFeedback.selectionClick();
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    final had = _query.isNotEmpty;
    _search.clear();
    _searchFocus.unfocus();
    setState(() => _searching = false);
    if (had) _refresh();
  }

  /// Search field shown in place of the folder title while searching.
  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, Space.sm),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: _search,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('searchHint', {'folder': folderLabel(_folder)}),
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.md,
              ),
            ),
            onSubmitted: (_) => _refresh(),
          ),
        ),
        TextButton(onPressed: _closeSearch, child: Text(tr('cancel'))),
      ],
    ),
  );

  Widget _emptyOrError() {
    if (_error != null) {
      return StatusView(
        key: const ValueKey('error'),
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
        title: tr('searchEmptyTitle'),
        message: tr('searchEmpty', {'query': _query}),
        scrollable: true,
        actionLabel: tr('closeSearch'),
        onAction: _closeSearch,
      );
    }
    if (_unread) {
      return StatusView(
        key: const ValueKey('unread-empty'),
        title: tr('noUnreadTitle'),
        message: tr('emptyUnread', {'folder': folderLabel(_folder)}),
        scrollable: true,
        actionLabel: tr('showAll'),
        onAction: () {
          setState(() => _unread = false);
          _refresh();
        },
      );
    }
    final inbox = _folder.kind == FolderKind.inbox;
    return StatusView(
      key: const ValueKey('empty'),
      title: tr('emptyFolderTitle', {'folder': folderLabel(_folder)}),
      message: tr(inbox ? 'emptyInbox' : 'emptyFolder'),
      scrollable: true,
      actionLabel: tr('refresh'),
      onAction: _refresh,
    );
  }

  String _groupLabel(DayDistance d) => switch (d) {
    DayDistance.today => tr('today'),
    DayDistance.yesterday => tr('yesterday'),
    DayDistance.thisWeek => tr('groupThisWeek'),
    DayDistance.thisYear => tr('groupThisYear'),
    DayDistance.older => tr('groupOlder'),
  };

  /// Page title with a one-line note below it.
  Widget _titleBlock({required String title, String? note}) {
    final theme = Theme.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(
          Space.margin,
          Space.md,
          Space.margin,
          Space.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineMedium,
              ),
            ),
            if (note != null)
              Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  String? get _countNote {
    if (_messages.isEmpty) return null;
    if (_unread) return tr('unreadCount', {'count': _total});
    return _total == 1
        ? tr('messageCountOne')
        : tr('messageCount', {'count': _total});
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
      // Day groups (Today, Yesterday, ...) interleaved with the rows.
      final now = DateTime.now();
      final entries = <Object>[];
      DayDistance? last;
      for (final m in _messages) {
        final g = m.date == null
            ? DayDistance.older
            : dayDistance(m.date!, now);
        if (g != last) entries.add(g);
        last = g;
        entries.add(m);
      }
      body = ListView.builder(
        key: const ValueKey('list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: Space.xl),
        itemCount: entries.length + (more ? 1 : 0),
        itemBuilder: (_, i) {
          if (i == entries.length) {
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
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : OutlinedButton(
                        onPressed: () => _refresh(more: true),
                        child: Text(tr('loadMore')),
                      ),
              ),
            );
          }
          final entry = entries[i];
          if (entry is DayDistance) {
            return _DayHeading(label: _groupLabel(entry), first: i == 0);
          }
          final m = entry as MailMessage;
          return MessageTile(
            key: ValueKey(m.key),
            message: m,
            now: now,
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
    final searching = _searching || _query.isNotEmpty;
    return Column(
      children: [
        AnimatedSwitcher(
          duration: Motion.fast,
          child: searching
              ? KeyedSubtree(
                  key: const ValueKey('search'),
                  child: _searchField(),
                )
              : KeyedSubtree(
                  key: const ValueKey('title'),
                  child: _titleBlock(
                    title: folderLabel(_folder),
                    note: _countNote,
                  ),
                ),
        ),
        SizedBox(
          height: 2,
          child: _loading && !firstLoad
              ? const LinearProgressIndicator(minHeight: 2)
              : null,
        ),
        AnimatedSize(
          duration: Motion.medium,
          child: _error != null && _messages.isNotEmpty
              ? InlineErrorBanner(message: _error!, onRetry: _refresh)
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: AnimatedSwitcher(duration: Motion.medium, child: body),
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
      child = const SkeletonList(key: ValueKey('skeleton'), rows: 6);
    } else if (_calendarError != null && _events.isEmpty) {
      child = RefreshIndicator(
        key: const ValueKey('error'),
        onRefresh: _calendar,
        child: StatusView(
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
          title: tr('calendarEmptyTitle'),
          message: tr('calendarEmpty'),
          scrollable: true,
          actionLabel: tr('newEvent'),
          actionIcon: Icons.add_rounded,
          onAction: _editEvent,
        ),
      );
    } else {
      child = CalendarAgenda(
        key: const ValueKey('agenda'),
        events: _events,
        onOpen: _editEvent,
        onRefresh: _calendar,
        bottomPadding: Space.xl,
      );
    }
    final now = DateTime.now();
    return Column(
      children: [
        _titleBlock(
          title: MaterialLocalizations.of(context).formatMonthYear(now),
        ),
        SizedBox(
          height: 2,
          child: _calendarLoading && _calendarLoaded
              ? const LinearProgressIndicator(minHeight: 2)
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
    );
    if (!confirmed) return;
    HapticFeedback.mediumImpact();
    await widget.auth.logout();
    await MailNotifications.instance.reset();
    if (mounted) widget.onSignedOut();
  }

  Future<void> _openAccount() async {
    HapticFeedback.selectionClick();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(
            title: Text(tr('accountTitle')),
            shape: Border(
              bottom: BorderSide(color: Theme.of(c).colorScheme.outlineVariant),
            ),
          ),
          body: _accountView(onDone: () => Navigator.pop(c)),
        ),
      ),
    );
  }

  Widget _accountView({required VoidCallback onDone}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final email = widget.session.email ?? '';
    final name = (widget.session.displayName ?? '').trim();
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: EdgeInsets.only(
            top: Space.lg,
            bottom: MediaQuery.paddingOf(context).bottom + Space.xl,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.margin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('signedInAs'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    name.isEmpty ? email : name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                  if (name.isNotEmpty)
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (_accounts.length > 1) ...[
              GroupTitle(tr('mailboxes')),
              for (final a in _accounts)
                ListTile(
                  title: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: a == _account
                      ? Icon(Icons.check_rounded, color: scheme.onSurface)
                      : null,
                  onTap: a == _account
                      ? null
                      : () {
                          onDone();
                          _selectFolder(account: a, box: 'INBOX');
                          _selectTab(0);
                        },
                ),
            ],
            const AppearanceTile(),
            GroupTitle(tr('language')),
            ListTile(
              title: Text(tr('languageName')),
              subtitle: Text(tr('languageHint')),
            ),
            const SizedBox(height: Space.lg),
            const Divider(),
            ListTile(
              leading: Icon(Icons.logout_rounded, color: scheme.error),
              title: Text(
                tr('signOut'),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onTap: _logout,
            ),
            const Divider(),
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

  /// Top row on every screen: Mail / Calendar switch and the account button.
  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.xs, 0),
    child: Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: SectionSwitch(
              labels: [tr('navMail'), tr('navCalendar')],
              selected: _tab,
              onSelected: _selectTab,
            ),
          ),
        ),
        const SizedBox(width: Space.sm),
        IconButton(
          tooltip: tr('navAccount'),
          icon: const Icon(Icons.person_outline_rounded),
          onPressed: _openAccount,
        ),
      ],
    ),
  );

  Widget _toolbar({required bool folderPane}) {
    if (_tab == 1) {
      return MailToolbar(
        leading: [
          ToolbarItem(
            icon: Icons.refresh_rounded,
            label: tr('refresh'),
            onPressed: _calendarLoading ? null : _calendar,
          ),
        ],
        primary: ToolbarItem(
          icon: Icons.add_rounded,
          label: tr('newEvent'),
          onPressed: () {
            HapticFeedback.lightImpact();
            _editEvent();
          },
        ),
      );
    }
    return MailToolbar(
      leading: [
        if (!folderPane)
          ToolbarItem(
            icon: Icons.folder_outlined,
            label: tr('folders'),
            tooltip: tr('openFolders'),
            onPressed: _folders,
          ),
        ToolbarItem(
          icon: Icons.mark_email_unread_outlined,
          selectedIcon: Icons.mark_email_unread_rounded,
          label: tr('unread'),
          tooltip: tr('filterUnread'),
          labelOnPhones: false,
          selected: _unread,
          onPressed: () {
            HapticFeedback.selectionClick();
            setState(() => _unread = !_unread);
            _refresh();
          },
        ),
      ],
      trailing: [
        ToolbarItem(
          icon: Icons.search_rounded,
          label: tr('search'),
          onPressed: _searching ? _closeSearch : _openSearch,
        ),
      ],
      primary: ToolbarItem(
        icon: Icons.edit_outlined,
        label: tr('compose'),
        onPressed: () {
          HapticFeedback.lightImpact();
          _compose();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= kSplitBreakpoint;
    final extraWide = width >= kWideBreakpoint;
    final scheme = Theme.of(context).colorScheme;
    final rule = VerticalDivider(width: 1, color: scheme.outlineVariant);
    final Widget content = switch (_tab) {
      0 when wide => Row(
        children: [
          if (extraWide) ...[
            SizedBox(width: 248, child: _folderList(onPicked: null)),
            rule,
          ],
          // On tablets the toolbar belongs to the list it acts on.
          SizedBox(
            width: extraWide ? 392 : 340,
            child: Column(
              children: [
                Expanded(child: _list(true)),
                _toolbar(folderPane: extraWide),
              ],
            ),
          ),
          rule,
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: _opened == null
                  ? StatusView(
                      key: const ValueKey('none'),
                      message: tr('selectMessage'),
                    )
                  : KeyedSubtree(
                      key: ValueKey(_opened!.key),
                      child: _reader(_opened!),
                    ),
            ),
          ),
        ],
      ),
      0 => _list(false),
      _ => _calendarView(),
    };
    final offline = AnimatedSize(
      duration: Motion.medium,
      child: widget.session.offline && !_online
          ? InlineErrorBanner(message: tr('offline'), onRetry: _refresh)
          : const SizedBox(width: double.infinity),
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(),
            offline,
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.fast,
                child: KeyedSubtree(key: ValueKey(_tab), child: content),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide && _tab == 0
          ? null
          : _toolbar(folderPane: false),
    );
  }
}

/// Plain day heading in the message list; a rule separates the groups.
class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.label, required this.first});
  final String label;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Container(
        margin: EdgeInsets.only(top: first ? Space.xs : Space.md),
        padding: const EdgeInsets.fromLTRB(
          Space.margin,
          Space.md,
          Space.margin,
          Space.xxs,
        ),
        decoration: first
            ? null
            : BoxDecoration(
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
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
    this.onBack,
  });
  final MailApi api;
  final MailMessage message;
  final Future<void> Function(Object) onError;
  final void Function(MailMessage, bool) onChanged;
  final void Function(MailMessage, bool, bool) onCompose;
  final void Function(String address)? onMailto;

  /// Archive folder path; when set the reader offers a one-tap archive.
  final String? archiveBox;

  /// Shows a back button in the reader's toolbar (phones).
  final VoidCallback? onBack;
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
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      final mail = updated ?? _mail!;
      setState(() => _mail = mail);
      widget.onChanged(mail, removed);
      if (done != null) {
        HapticFeedback.mediumImpact();
        showSnack(context, done);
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
            padding: const EdgeInsets.only(bottom: Space.lg),
            children: [
              GroupTitle(
                tr('moveTo'),
                padding: const EdgeInsets.fromLTRB(
                  Space.margin,
                  0,
                  Space.margin,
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
    );
    if (confirmed && mounted) {
      await _action(
        () => widget.api.deleteMessage(m),
        removed: true,
        done: tr('movedToTrash'),
      );
    }
  }

  Widget _skeleton() => Padding(
    padding: const EdgeInsets.fromLTRB(
      Space.margin,
      Space.lg,
      Space.margin,
      Space.lg,
    ),
    child: Semantics(
      label: tr('loading'),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FractionallySizedBox(widthFactor: .8, child: SkeletonBox(height: 18)),
          SizedBox(height: Space.md),
          SkeletonBox(width: 140, height: 10),
          SizedBox(height: Space.xl),
          SkeletonBox(width: 120, height: 12),
          SizedBox(height: Space.sm),
          SkeletonBox(width: 180, height: 10),
          SizedBox(height: Space.xxl),
          SkeletonBox(height: 10),
          SizedBox(height: Space.md),
          SkeletonBox(height: 10),
          SizedBox(height: Space.md),
          FractionallySizedBox(widthFactor: .7, child: SkeletonBox(height: 10)),
        ],
      ),
    ),
  );

  /// Top bar: back (on phones) and the message actions.
  Widget _toolbar(MailMessage? m) {
    final busy = _busy || m == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.xs, Space.xs, 0),
      child: Row(
        children: [
          if (widget.onBack != null)
            IconButton(
              tooltip: tr('back'),
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: widget.onBack,
            ),
          const Spacer(),
          if (m != null) ...[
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
                      ),
              ),
            IconButton(
              tooltip: tr('delete'),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: busy ? null : () => _delete(m),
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
          ],
        ],
      ),
    );
  }

  Widget _header(MailMessage m) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sender = m.sender;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    Widget detailLine(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 72, child: Text(label, style: muted)),
          Expanded(
            child: SelectableText(value, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
    final recipients = [...m.to, ...m.cc];
    final busy = _busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(subjectLabel(m), style: theme.textTheme.titleLarge),
        if (m.date != null) ...[
          const SizedBox(height: Space.xs),
          Text(formatFullDate(context, m.date), style: muted),
        ],
        const SizedBox(height: Space.lg),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    senderLabel(m),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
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
                ],
              ),
            ),
            IconButton(
              tooltip: tr(m.flagged ? 'unstar' : 'star'),
              icon: Icon(
                m.flagged ? Icons.star_rounded : Icons.star_border_rounded,
                color: m.flagged ? scheme.onSurface : scheme.onSurfaceVariant,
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
        // "to Alice, Bob" expands into the full address block.
        InkWell(
          borderRadius: BorderRadius.circular(Radii.base),
          onTap: () => setState(() => _details = !_details),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    recipients.isEmpty
                        ? tr(_details ? 'hideDetails' : 'details')
                        : tr('toRecipients', {
                            'names': recipients
                                .map((a) => a.display)
                                .join(', '),
                          }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
                Semantics(
                  label: tr(_details ? 'hideDetails' : 'details'),
                  child: AnimatedRotation(
                    turns: _details ? .5 : 0,
                    duration: Motion.fast,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.standard,
          alignment: Alignment.topLeft,
          child: _details
              ? Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      detailLine(tr('from'), MailAddress.joinFormatted(m.from)),
                      detailLine(tr('to'), MailAddress.joinFormatted(m.to)),
                      if (m.cc.isNotEmpty)
                        detailLine(tr('cc'), MailAddress.joinFormatted(m.cc)),
                      if (m.replyTo.isNotEmpty)
                        detailLine(
                          tr('replyToLabel'),
                          MailAddress.joinFormatted(m.replyTo),
                        ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (m.visibleAttachments.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          const Divider(),
          for (final a in m.visibleAttachments) ...[
            AttachmentRow(
              attachment: a,
              loading: _downloading == a.index,
              enabled: !busy,
              onOpen: () => _attachment(a, false),
              onSaveToDocs: a.canArchiveToDocs
                  ? () => _attachment(a, true)
                  : null,
            ),
            const Divider(),
          ],
        ],
      ],
    );
  }

  /// Bottom bar with the reply actions; Reply is the primary one.
  Widget _replyBar(MailMessage m) {
    final scheme = Theme.of(context).colorScheme;
    final busy = _busy;
    final roomy =
        MediaQuery.sizeOf(context).width >= 520 &&
        MediaQuery.textScalerOf(context).scale(10) <= 12;
    Widget secondary(String label, IconData icon, VoidCallback onTap) => roomy
        ? TextButton.icon(
            onPressed: busy ? null : onTap,
            icon: Icon(icon, size: 20),
            label: Text(label, maxLines: 1),
          )
        : IconButton(
            tooltip: label,
            onPressed: busy ? null : onTap,
            icon: Icon(icon),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.sm,
            Space.sm,
            Space.sm,
          ),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => widget.onCompose(m, false, false),
                icon: const Icon(Icons.reply_rounded, size: 20),
                label: Text(
                  tr('reply'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Spacer(),
              secondary(
                tr('replyAll'),
                Icons.reply_all_rounded,
                () => widget.onCompose(m, false, true),
              ),
              secondary(
                tr('forward'),
                Icons.forward_rounded,
                () => widget.onCompose(m, true, false),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _mail;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Widget child;
    if (_error != null) {
      child = StatusView(
        key: const ValueKey('error'),
        tone: StatusTone.error,
        title: tr('errLoadMessage'),
        message: errorText(_error!),
        actionLabel: tr('retry'),
        onAction: _load,
      );
    } else if (m == null) {
      child = KeyedSubtree(key: const ValueKey('loading'), child: _skeleton());
    } else {
      const pad = EdgeInsets.fromLTRB(
        Space.margin,
        Space.sm,
        Space.margin,
        Space.md,
      );
      final Widget body;
      if (m.html.isNotEmpty) {
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              flex: 0,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .45,
                ),
                child: SingleChildScrollView(padding: pad, child: _header(m)),
              ),
            ),
            const Divider(),
            Expanded(
              child: HtmlMailBody(html: m.html, onMailto: widget.onMailto),
            ),
          ],
        );
      } else {
        // Plain text: one scroll for header and body, set for reading.
        body = SingleChildScrollView(
          padding: pad,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _header(m),
                  const SizedBox(height: Space.md),
                  if (m.visibleAttachments.isEmpty) const Divider(),
                  const SizedBox(height: Space.lg),
                  if (m.text.isEmpty)
                    Text(
                      tr('emptyBody'),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  else
                    PlainMailBody(text: m.text),
                  const SizedBox(height: Space.xl),
                ],
              ),
            ),
          ),
        );
      }
      child = Column(
        key: const ValueKey('mail'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: _busy ? const LinearProgressIndicator(minHeight: 2) : null,
          ),
          Expanded(child: body),
          _replyBar(m),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(m),
        Expanded(
          child: AnimatedSwitcher(duration: Motion.medium, child: child),
        ),
      ],
    );
  }
}

/// One attachment as a plain row: type icon, name, size; tap opens it, the
/// cloud button saves it to Docs.
class AttachmentRow extends StatelessWidget {
  const AttachmentRow({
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
    return InkWell(
      onTap: enabled ? onOpen : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      attachmentIcon(a.contentType, a.filename),
                      size: 22,
                      color: scheme.onSurfaceVariant,
                    ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                a.filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: Space.sm),
            Text(
              formatBytes(a.size),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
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
    );
  }
}
