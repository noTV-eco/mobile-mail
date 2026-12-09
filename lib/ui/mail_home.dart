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
import 'dock.dart';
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

  /// Rows that already played their entrance animation.
  final Set<String> _shown = {};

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
    final scheme = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.lg),
      children: [
        if (header && _accounts.length <= 1)
          SectionHeader(
            tr('folders'),
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.md,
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
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: ListTile(
                leading: SenderAvatar(label: a, radius: 16),
                title: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis),
                selected: a == _account,
                trailing: a == _account
                    ? Icon(Icons.check_rounded, color: scheme.primary)
                    : null,
                onTap: () {
                  onPicked?.call();
                  if (a != _account) _selectFolder(account: a, box: 'INBOX');
                },
              ),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.sm,
            ),
            child: Divider(),
          ),
          SectionHeader(
            tr('folders'),
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.xs,
              Space.md,
              Space.xs,
            ),
          ),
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
              visualDensity: const VisualDensity(vertical: -1),
              title: Text(
                folderLabel(f),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: f.path == _box
                    ? const TextStyle(fontWeight: FontWeight.w700)
                    : null,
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

  Widget _searchField() {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.pill),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.xs,
        Space.lg,
        Space.sm,
      ),
      child: TextField(
        controller: _search,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        onTapOutside: (_) => _searchFocus.unfocus(),
        decoration: InputDecoration(
          hintText: tr('searchHint', {'folder': folderLabel(_folder)}),
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Space.lg,
            vertical: Space.md + 2,
          ),
          border: pill,
          enabledBorder: pill,
          focusedBorder: pill.copyWith(
            borderSide: BorderSide(color: scheme.primary, width: 1.5),
          ),
          fillColor: dark ? scheme.surfaceContainer : scheme.surface,
          suffixIcon: ValueListenableBuilder(
            valueListenable: _search,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: tr('closeSearch'),
                    icon: const Icon(Icons.close_rounded),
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
  }

  /// "All" / "Unread" filter pills under the search field.
  Widget _filters() {
    final theme = Theme.of(context);
    final count = _total == 1
        ? tr('messageCountOne')
        : tr('messageCount', {'count': _total});
    Widget chip(
      String label,
      bool selected,
      VoidCallback onTap, {
      String? tip,
    }) => ChoiceChip(
      label: Text(label),
      tooltip: tip,
      selected: selected,
      showCheckmark: false,
      onSelected: (_) {
        if (selected) return;
        HapticFeedback.selectionClick();
        onTap();
      },
    );
    void setUnread(bool v) {
      setState(() => _unread = v);
      _refresh();
    }

    final countText = AnimatedOpacity(
      duration: Motion.fast,
      opacity: _messages.isEmpty ? 0 : 1,
      child: Text(
        count,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.end,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final chips = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chip(tr('filterAll'), !_unread, () => setUnread(false)),
        const SizedBox(width: Space.sm),
        chip(
          tr('unread'),
          _unread,
          () => setUnread(true),
          tip: tr('filterUnread'),
        ),
      ],
    );
    // The count joins the chips only where it fits next to them.
    final roomy =
        MediaQuery.sizeOf(context).width >= 340 &&
        MediaQuery.textScalerOf(context).scale(10) <= 13;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg + Space.xs, 0),
      child: roomy
          ? Row(
              children: [
                chips,
                const SizedBox(width: Space.md),
                Expanded(child: countText),
              ],
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: chips,
            ),
    );
  }

  Widget _emptyOrError() {
    if (_error != null) {
      return StatusView(
        key: const ValueKey('error'),
        icon: Icons.cloud_off_outlined,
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
        icon: Icons.search_off_rounded,
        title: tr('searchEmptyTitle'),
        message: tr('searchEmpty', {'query': _query}),
        scrollable: true,
        actionLabel: tr('closeSearch'),
        actionIcon: Icons.close_rounded,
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
      title: tr('emptyFolderTitle'),
      message: tr('emptyFolder', {'folder': folderLabel(_folder)}),
      scrollable: true,
      actionLabel: tr('refresh'),
      onAction: _refresh,
    );
  }

  /// Room below scrolling content: clears the floating dock on phones.
  double _bottomInset(bool wide) {
    final system = MediaQuery.paddingOf(context).bottom;
    return wide
        ? system + Space.xl
        : 68 + math.max(system, Space.md) + Space.lg;
  }

  String _groupLabel(DayDistance d) => switch (d) {
    DayDistance.today => tr('today'),
    DayDistance.yesterday => tr('yesterday'),
    DayDistance.thisWeek => tr('groupThisWeek'),
    DayDistance.thisYear => tr('groupThisYear'),
    DayDistance.older => tr('groupOlder'),
  };

  /// Large editorial page title with an optional eyebrow, subtitle and actions.
  Widget _pageHeader({
    required String title,
    String? eyebrow,
    String? subtitle,
    VoidCallback? onTitleTap,
    String? titleTooltip,
    List<Widget> actions = const [],
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget titleRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineMedium,
          ),
        ),
        if (onTitleTap != null) ...[
          const SizedBox(width: Space.xs),
          Icon(Icons.expand_more_rounded, color: scheme.onSurfaceVariant),
        ],
      ],
    );
    if (onTitleTap != null) {
      titleRow = Tooltip(
        message: titleTooltip ?? '',
        child: InkWell(
          onTap: onTitleTap,
          borderRadius: BorderRadius.circular(Radii.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: titleRow,
            ),
          ),
        ),
      );
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.lg + Space.xs,
          Space.sm,
          Space.sm,
          Space.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (eyebrow != null) ...[
                    Eyebrow(eyebrow, color: scheme.primary),
                    const SizedBox(height: Space.xxs),
                  ],
                  Semantics(header: true, child: titleRow),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }

  Widget _mailHeader({required bool folderPane}) {
    final searching = _query.isNotEmpty;
    final mailbox = _accounts.length > 1 ? _account : null;
    return _pageHeader(
      eyebrow: mailbox,
      title: searching
          ? tr('searchResults', {'query': _query})
          : folderLabel(_folder),
      onTitleTap: folderPane ? null : _folders,
      titleTooltip: tr('openFolders'),
      actions: [
        IconButton(
          tooltip: tr('refresh'),
          icon: const Icon(Icons.refresh_rounded),
          onPressed: _loading ? null : _refresh,
        ),
      ],
    );
  }

  Widget _list(bool wide, {bool folderPane = false}) {
    final trash = _folder.kind == FolderKind.trash;
    final archive = _archiveFolder;
    final canArchive =
        archive != null && archive.path != _box && !trash && _query.isEmpty;
    final firstLoad = _loading && _messages.isEmpty && _error == null;
    final bottomPad = _bottomInset(wide);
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
        padding: EdgeInsets.only(bottom: bottomPad),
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
          final entry = entries[i];
          if (entry is DayDistance) {
            return SectionHeader(
              _groupLabel(entry),
              padding: EdgeInsets.fromLTRB(
                Space.lg + Space.xs,
                i == 0 ? Space.sm : Space.lg,
                Space.lg,
                Space.xs,
              ),
            );
          }
          final m = entry as MailMessage;
          final fresh = _shown.add(m.key);
          return Entrance(
            key: ValueKey('in-${m.key}'),
            index: i < 12 ? i : 0,
            enabled: fresh,
            child: MessageTile(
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
            ),
          );
        },
      );
    }
    return Column(
      children: [
        _mailHeader(folderPane: folderPane),
        _searchField(),
        if (_query.isEmpty) _filters(),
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
          icon: Icons.cloud_off_outlined,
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
        bottomPadding: _bottomInset(
          MediaQuery.sizeOf(context).width >= kSplitBreakpoint,
        ),
      );
    }
    final now = DateTime.now();
    return Column(
      children: [
        _pageHeader(
          eyebrow: tr('calendarTitle'),
          title: MaterialLocalizations.of(context).formatMonthYear(now),
          actions: [
            IconButton(
              tooltip: tr('refresh'),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _calendarLoading ? null : _calendar,
            ),
          ],
        ),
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
      icon: Icons.logout_rounded,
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
    return Column(
      children: [
        _pageHeader(title: tr('accountTitle')),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.sm,
                  Space.lg,
                  _bottomInset(
                    MediaQuery.sizeOf(context).width >= kSplitBreakpoint,
                  ),
                ),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Column(
                        children: [
                          SenderAvatar(
                            label: name.isEmpty ? email : name,
                            seed: email,
                            radius: 36,
                          ),
                          const SizedBox(height: Space.lg),
                          Eyebrow(tr('signedInAs')),
                          const SizedBox(height: Space.xs),
                          if (name.isNotEmpty)
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleLarge,
                            ),
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: name.isEmpty
                                ? theme.textTheme.titleLarge
                                : theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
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
                              leading: SenderAvatar(label: a, radius: 16),
                              title: Text(
                                a,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: a == _account
                                  ? Icon(
                                      Icons.check_rounded,
                                      color: scheme.primary,
                                    )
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
                      leading: const Icon(Icons.translate_rounded),
                      title: Text(tr('languageName')),
                      subtitle: Text(tr('languageHint')),
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                      side: BorderSide(
                        color: scheme.error.withValues(alpha: .4),
                      ),
                    ),
                    onPressed: _logout,
                    icon: const Icon(Icons.logout_rounded),
                    label: Text(tr('signOut')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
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
      DockDestination(
        Icons.mail_outline_rounded,
        Icons.mail_rounded,
        tr('navMail'),
      ),
      DockDestination(
        Icons.calendar_today_outlined,
        Icons.calendar_today_rounded,
        tr('navCalendar'),
      ),
      DockDestination(
        Icons.person_outline_rounded,
        Icons.person_rounded,
        tr('navAccount'),
      ),
    ];
    final DockAction? action = switch (_tab) {
      0 => DockAction(
        icon: Icons.edit_outlined,
        label: tr('compose'),
        onPressed: () {
          HapticFeedback.lightImpact();
          _compose();
        },
      ),
      1 => DockAction(
        icon: Icons.add_rounded,
        label: tr('newEvent'),
        onPressed: () {
          HapticFeedback.lightImpact();
          _editEvent();
        },
      ),
      _ => null,
    };
    final Widget content = switch (_tab) {
      0 when wide => Row(
        children: [
          if (extraWide)
            SizedBox(width: 248, child: _folderList(onPicked: null)),
          SizedBox(
            width: extraWide ? 392 : 340,
            child: _list(true, folderPane: extraWide),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, Space.md, Space.md, 0),
              child: Material(
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(Radii.xl),
                  ),
                  side: Theme.of(context).brightness == Brightness.dark
                      ? BorderSide(color: scheme.outlineVariant)
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  child: _opened == null
                      ? StatusView(
                          key: const ValueKey('none'),
                          icon: Icons.drafts_outlined,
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
            ),
          ),
        ],
      ),
      0 => _list(false),
      1 => _calendarView(),
      _ => _accountView(),
    };
    final switcher = AnimatedSwitcher(
      duration: Motion.medium,
      switchInCurve: Motion.emphasized,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .015),
            end: Offset.zero,
          ).animate(a),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_tab), child: content),
    );
    final offline = AnimatedSize(
      duration: Motion.medium,
      child: widget.session.offline && !_online
          ? InlineErrorBanner(
              message: tr('offline'),
              icon: Icons.cloud_off_outlined,
              onRetry: _refresh,
            )
          : const SizedBox(width: double.infinity),
    );
    return Scaffold(
      extendBody: !wide,
      body: wide
          ? SafeArea(
              bottom: false,
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _tab,
                    onDestinationSelected: _selectTab,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -1,
                    minWidth: 88,
                    leading: Padding(
                      padding: const EdgeInsets.only(
                        top: Space.sm,
                        bottom: Space.lg,
                      ),
                      child: AnimatedSwitcher(
                        duration: Motion.fast,
                        transitionBuilder: (c, a) =>
                            ScaleTransition(scale: a, child: c),
                        child: action == null
                            ? const SizedBox(
                                key: ValueKey('no-action'),
                                height: 52,
                              )
                            : DockActionButton(
                                key: ValueKey(action.label),
                                action: action,
                                extended: false,
                              ),
                      ),
                    ),
                    destinations: [
                      for (final d in destinations)
                        NavigationRailDestination(
                          icon: Icon(d.icon),
                          selectedIcon: Icon(d.selectedIcon),
                          label: Text(d.label),
                        ),
                    ],
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        offline,
                        Expanded(child: switcher),
                      ],
                    ),
                  ),
                ],
              ),
            )
          : SafeArea(
              bottom: false,
              child: Column(
                children: [
                  offline,
                  Expanded(child: switcher),
                ],
              ),
            ),
      bottomNavigationBar: wide
          ? null
          : MailDock(
              destinations: destinations,
              selectedIndex: _tab,
              onSelected: _selectTab,
              action: action,
              actionExtended: _fabExtended,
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

  Widget _skeleton() => Shimmer(
    child: Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Semantics(
        label: tr('loading'),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(width: 120, height: 10),
            SizedBox(height: Space.md),
            FractionallySizedBox(
              widthFactor: .85,
              child: SkeletonBox(height: 22),
            ),
            SizedBox(height: Space.sm),
            FractionallySizedBox(
              widthFactor: .5,
              child: SkeletonBox(height: 22),
            ),
            SizedBox(height: Space.xl),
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
            SizedBox(height: Space.xxl),
            SkeletonBox(height: 12),
            SizedBox(height: Space.md),
            SkeletonBox(height: 12),
            SizedBox(height: Space.md),
            FractionallySizedBox(
              widthFactor: .7,
              child: SkeletonBox(height: 12),
            ),
          ],
        ),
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
                        doneIcon: Icons.archive_outlined,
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
    final colors = MailColors.of(context);
    final sender = m.sender;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    Widget addressLine(String label, List<MailAddress> list) => Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: muted?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: SelectableText(
              MailAddress.joinFormatted(list),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
    final recipients = [...m.to, ...m.cc];
    final busy = _busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m.date != null) ...[
          Eyebrow(formatFullDate(context, m.date), color: scheme.primary),
          const SizedBox(height: Space.sm),
        ],
        SelectableText(subjectLabel(m), style: theme.textTheme.headlineSmall),
        const SizedBox(height: Space.lg + Space.xs),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Hero(
              tag: 'avatar-${m.key}',
              child: SenderAvatar(
                label: senderLabel(m),
                seed: sender?.address,
                radius: 22,
              ),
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
                  m.flagged ? Icons.star_rounded : Icons.star_border_rounded,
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
        const SizedBox(height: Space.xs),
        // "to Alice, Bob ▾" expands into the full address block.
        InkWell(
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: () => setState(() => _details = !_details),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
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
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: _details
              ? Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: Space.xs),
                  padding: const EdgeInsets.fromLTRB(
                    Space.md,
                    Space.sm,
                    Space.md,
                    Space.md,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      addressLine(tr('from'), m.from),
                      addressLine(tr('to'), m.to),
                      if (m.cc.isNotEmpty) addressLine(tr('cc'), m.cc),
                      if (m.replyTo.isNotEmpty)
                        addressLine(tr('replyToLabel'), m.replyTo),
                      if (m.date != null)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 76,
                                child: Text(
                                  tr('date'),
                                  style: muted?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  formatFullDate(context, m.date),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (m.visibleAttachments.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          Eyebrow('${tr('attachments')} · ${m.visibleAttachments.length}'),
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

  /// Bottom bar with the reply actions; Reply is the primary one.
  Widget _replyBar(MailMessage m) {
    final scheme = Theme.of(context).colorScheme;
    final busy = _busy;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.md,
            Space.sm,
            Space.md,
            Space.sm,
          ),
          child: Row(
            children: [
              Flexible(
                fit: MediaQuery.sizeOf(context).width >= kSplitBreakpoint
                    ? FlexFit.loose
                    : FlexFit.tight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(160, 48),
                  ),
                  onPressed: busy
                      ? null
                      : () => widget.onCompose(m, false, false),
                  icon: const Icon(Icons.reply_rounded),
                  label: Text(
                    tr('reply'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              IconButton.filledTonal(
                tooltip: tr('replyAll'),
                onPressed: busy ? null : () => widget.onCompose(m, false, true),
                icon: const Icon(Icons.reply_all_rounded),
              ),
              const SizedBox(width: Space.xs),
              IconButton.filledTonal(
                tooltip: tr('forward'),
                onPressed: busy ? null : () => widget.onCompose(m, true, false),
                icon: const Icon(Icons.forward_rounded),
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
        icon: Icons.error_outline_rounded,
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
        Space.lg + Space.xs,
        Space.sm,
        Space.lg + Space.xs,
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
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.md,
                  0,
                  Space.md,
                  Space.sm,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.lg),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Radii.lg),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: HtmlMailBody(
                      html: m.html,
                      onMailto: widget.onMailto,
                    ),
                  ),
                ),
              ),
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
                  const SizedBox(height: Space.lg),
                  Divider(color: scheme.outlineVariant),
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
            child: _busy ? const LinearProgressIndicator() : null,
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

/// Attachment card: a tinted type tile, name and size; tap opens, the cloud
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
      constraints: const BoxConstraints(maxWidth: 300, minHeight: 60),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onOpen : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.sm,
              Space.sm,
              Space.xs,
              Space.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: loading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: scheme.onPrimaryContainer,
                          ),
                        )
                      : Icon(
                          attachmentIcon(a.contentType, a.filename),
                          size: 22,
                          color: scheme.onPrimaryContainer,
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
                          letterSpacing: .2,
                          fontWeight: FontWeight.w500,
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
                  const SizedBox(width: Space.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
