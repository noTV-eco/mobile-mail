/// The web app and its mail API live behind the SSO gateway on webmail.noemt.dev:
/// `/v1/session` describes the signed-in account and `/v1/mail-service/*` proxies the
/// mail backend's `/api/*` with the session's mailbox token. The mail backend's own
/// `/api/*` is not reachable from outside.
const String kWebmailOrigin = 'https://webmail.noemt.dev';
const String kAccountOrigin = 'https://account.noemt.dev';
const String kMailServiceBase = '$kWebmailOrigin/v1/mail-service';

const String kFlagSeen = r'\Seen';
const String kFlagFlagged = r'\Flagged';

/// Backend limit for all attachments of one message (25 MiB).
const int kMaxAttachmentBytes = 25 * 1024 * 1024;

class MailAddress {
  const MailAddress({this.name = '', this.address = ''});

  final String name;
  final String address;

  bool get isEmpty => name.isEmpty && address.isEmpty;

  /// Human label: the display name, or the address when there is none.
  String get display => name.isNotEmpty ? name : address;

  /// RFC 5322 style `Name <addr>`, quoting names with separators.
  String get formatted {
    if (address.isEmpty) return name;
    if (name.isEmpty || name.toLowerCase() == address.toLowerCase()) {
      return address;
    }
    final needsQuotes = RegExp(r'[,;<>"@]').hasMatch(name);
    final n = needsQuotes ? '"${name.replaceAll('"', r'\"')}"' : name;
    return '$n <$address>';
  }

  static final _angle = RegExp(r'^\s*"?([^"<]*?)"?\s*<([^>]+)>\s*$');

  static MailAddress parse(dynamic raw) {
    if (raw is MailAddress) return raw;
    if (raw is Map) {
      return MailAddress(
        name: (raw['name'] ?? '').toString().trim(),
        address: (raw['address'] ?? raw['email'] ?? '').toString().trim(),
      );
    }
    if (raw is String) {
      final m = _angle.firstMatch(raw);
      if (m != null) {
        return MailAddress(
          name: m.group(1)!.trim(),
          address: m.group(2)!.trim(),
        );
      }
      final s = raw.trim();
      return s.contains('@') ? MailAddress(address: s) : MailAddress(name: s);
    }
    return const MailAddress();
  }

  /// Accepts a list of addresses, a single address map, or a `{value:[...]}` wrapper
  /// (mailparser shape).
  static List<MailAddress> parseList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is Map && raw['value'] is List) return parseList(raw['value']);
    if (raw is List) return raw.map(parse).where((a) => !a.isEmpty).toList();
    final one = parse(raw);
    return one.isEmpty ? const [] : [one];
  }

  static String joinFormatted(Iterable<MailAddress> list) =>
      list.map((a) => a.formatted).join(', ');
}

enum FolderKind { inbox, smart, drafts, sent, archive, junk, trash, other }

class MailboxFolder {
  const MailboxFolder({
    required this.name,
    required this.path,
    this.specialUse,
    this.flags = const [],
    this.virtual = false,
  });

  final String name;
  final String path;
  final String? specialUse;
  final List<String> flags;

  /// Smart folders (Finance, University, …) the backend synthesises over the inbox.
  final bool virtual;

  factory MailboxFolder.fromJson(Map<String, dynamic> j) {
    final path = (j['path'] ?? j['name'] ?? 'INBOX').toString();
    return MailboxFolder(
      name: (j['name'] ?? path).toString(),
      path: path,
      specialUse: j['specialUse']?.toString(),
      flags:
          (j['flags'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      virtual: j['virtual'] == true,
    );
  }

  bool get selectable => !flags.any((f) => f.toLowerCase() == r'\noselect');

  FolderKind get kind {
    final use = (specialUse ?? '').toLowerCase();
    final lower = name.toLowerCase();
    if (path == 'INBOX' || use == r'\inbox') return FolderKind.inbox;
    if (use == r'\drafts' || lower == 'drafts') return FolderKind.drafts;
    if (use == r'\sent' || lower.startsWith('sent')) return FolderKind.sent;
    if (use == r'\archive' || lower == 'archive') return FolderKind.archive;
    if (use == r'\junk' || lower.contains('junk') || lower.contains('spam')) {
      return FolderKind.junk;
    }
    if (use == r'\trash' ||
        lower.contains('trash') ||
        lower.contains('deleted')) {
      return FolderKind.trash;
    }
    if (flags.contains(r'\SmartFolder')) return FolderKind.smart;
    return FolderKind.other;
  }

  int get order => switch (kind) {
    FolderKind.inbox => 0,
    FolderKind.smart => 1,
    FolderKind.drafts => 2,
    FolderKind.sent => 3,
    FolderKind.archive => 4,
    FolderKind.junk => 5,
    FolderKind.trash => 6,
    FolderKind.other => 7,
  };

  static List<MailboxFolder> sorted(Iterable<MailboxFolder> boxes) {
    final list = boxes.where((b) => b.selectable).toList();
    list.sort((a, b) {
      final o = a.order.compareTo(b.order);
      return o != 0 ? o : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }
}

class MailAttachment {
  const MailAttachment({
    required this.index,
    required this.filename,
    this.contentType = '',
    this.size = 0,
    this.related = false,
  });

  final int index;
  final String filename;
  final String contentType;
  final int size;

  /// Inline part referenced from the HTML body (cid: image), not a user attachment.
  final bool related;

  factory MailAttachment.fromJson(int idx, Map<String, dynamic> j) {
    return MailAttachment(
      index: (j['index'] as num?)?.toInt() ?? idx,
      filename: (j['filename'] ?? 'attachment').toString(),
      contentType: (j['contentType'] ?? j['mimeType'] ?? '').toString(),
      size: (j['size'] as num?)?.toInt() ?? 0,
      related: j['related'] == true,
    );
  }

  /// Same rule as the web reader: the Docs archive accepts PDFs and images.
  bool get canArchiveToDocs =>
      RegExp(r'pdf|image/', caseSensitive: false).hasMatch(contentType) ||
      RegExp(
        r'\.(pdf|png|jpe?g|webp)$',
        caseSensitive: false,
      ).hasMatch(filename);
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _stripTags(String s) => s.replaceAll(RegExp(r'<[^>]*>'), '');

String _collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

class MailMessage {
  const MailMessage({
    required this.uid,
    this.subject = '',
    this.from = const [],
    this.to = const [],
    this.cc = const [],
    this.replyTo = const [],
    this.date,
    this.preview = '',
    this.text = '',
    this.html = '',
    this.flags = const {},
    this.attachments = const [],
    this.hasAttachments = false,
    this.box = 'INBOX',
    this.account,
    this.messageId,
    this.references = '',
  });

  final int uid;
  final String subject;
  final List<MailAddress> from;
  final List<MailAddress> to;
  final List<MailAddress> cc;
  final List<MailAddress> replyTo;
  final DateTime? date;
  final String preview;
  final String text;
  final String html;
  final Set<String> flags;
  final List<MailAttachment> attachments;
  final bool hasAttachments;

  /// The real IMAP folder used for message operations (smart folders resolve to INBOX).
  final String box;

  /// Mailbox the message belongs to (unified inbox rows carry it); sent as X-Account-Email.
  final String? account;
  final String? messageId;
  final String references;

  bool get seen => flags.contains(kFlagSeen);
  bool get flagged => flags.contains(kFlagFlagged);

  MailAddress? get sender => from.isNotEmpty ? from.first : null;

  /// Stable identity within the app (uid alone is not unique across accounts).
  String get key => '${account ?? ''}|$box|$uid';

  List<MailAttachment> get visibleAttachments =>
      attachments.where((a) => !a.related).toList();

  MailMessage copyWith({Set<String>? flags, String? account}) => MailMessage(
    uid: uid,
    subject: subject,
    from: from,
    to: to,
    cc: cc,
    replyTo: replyTo,
    date: date,
    preview: preview,
    text: text,
    html: html,
    flags: flags ?? this.flags,
    attachments: attachments,
    hasAttachments: hasAttachments,
    box: box,
    account: account ?? this.account,
    messageId: messageId,
    references: references,
  );

  MailMessage withFlag(String flag, bool on) {
    final next = {...flags};
    on ? next.add(flag) : next.remove(flag);
    return copyWith(flags: next);
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt()).toLocal();
    }
    return DateTime.tryParse(raw.toString())?.toLocal();
  }

  /// [box] is the folder the message was requested from; rows from smart folders or
  /// search results carry their real folder in `sourceBox` / `box`.
  factory MailMessage.fromJson(
    Map<String, dynamic> j, {
    String box = 'INBOX',
    String? account,
  }) {
    final flags =
        (j['flags'] as List?)?.map((e) => e.toString()).toSet() ?? <String>{};
    if (j['seen'] == true) flags.add(kFlagSeen);
    if (j['flagged'] == true) flags.add(kFlagFlagged);
    final rawAtts = (j['attachments'] as List?) ?? const [];
    final atts = <MailAttachment>[];
    for (var i = 0; i < rawAtts.length; i++) {
      final item = rawAtts[i];
      if (item is Map<String, dynamic>) {
        atts.add(MailAttachment.fromJson(i, item));
      }
    }
    final text = (j['text'] ?? '').toString();
    final html = (j['html'] ?? '').toString();
    var preview = _collapse(
      _stripTags((j['snippet'] ?? j['preview'] ?? '').toString()),
    );
    if (preview.isEmpty && text.isNotEmpty) preview = _collapse(text);
    if (preview.length > 200) preview = preview.substring(0, 200);
    final refs = j['references'];
    final realBox = (j['sourceBox'] ?? j['box'] ?? box).toString();
    final acc = (j['account'] ?? account)?.toString();
    return MailMessage(
      uid: (j['uid'] as num?)?.toInt() ?? int.tryParse('${j['uid']}') ?? 0,
      subject: (j['subject'] ?? '').toString().trim(),
      from: MailAddress.parseList(j['from']),
      to: MailAddress.parseList(j['to']),
      cc: MailAddress.parseList(j['cc']),
      replyTo: MailAddress.parseList(j['replyTo']),
      date: _parseDate(j['date'] ?? j['receivedAt']),
      preview: preview,
      text: text,
      html: html,
      flags: flags,
      attachments: atts,
      hasAttachments:
          j['hasAttachments'] == true || atts.any((a) => !a.related),
      box: realBox.isEmpty ? box : realBox,
      account: (acc == null || acc.isEmpty) ? null : acc,
      messageId: j['messageId']?.toString(),
      references: refs is List
          ? refs.map((e) => e.toString()).join(' ')
          : (refs ?? '').toString(),
    );
  }
}

class MailPage {
  const MailPage({
    required this.messages,
    required this.total,
    required this.page,
  });

  final List<MailMessage> messages;
  final int total;
  final int page;
}

class MailAccounts {
  const MailAccounts({required this.owner, required this.accounts});

  final String? owner;

  /// Mailboxes with stored credentials (usable for reading and sending).
  final List<String> accounts;

  factory MailAccounts.fromJson(Map<String, dynamic> j) {
    final list = (j['mailboxes'] as List? ?? const [])
        .whereType<Map>()
        .where((m) => m['credentialsAvailable'] != false)
        .map((m) => (m['email'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toList();
    return MailAccounts(owner: j['owner']?.toString(), accounts: list);
  }
}

class SendResult {
  const SendResult({this.sentCopySaved = true});
  final bool sentCopySaved;
}

class OutgoingAttachment {
  const OutgoingAttachment({
    required this.filename,
    required this.size,
    this.path,
    this.bytes,
  });

  final String filename;
  final int size;
  final String? path;
  final List<int>? bytes;
}

class OutgoingMail {
  const OutgoingMail({
    required this.to,
    this.cc = '',
    this.bcc = '',
    required this.subject,
    required this.text,
    this.inReplyTo,
    this.references,
    this.fromAccount,
    this.attachments = const [],
  });

  final String to;
  final String cc;
  final String bcc;
  final String subject;
  final String text;
  final String? inReplyTo;
  final String? references;
  final String? fromAccount;
  final List<OutgoingAttachment> attachments;
}

class CalendarEventItem {
  const CalendarEventItem({
    required this.id,
    required this.title,
    this.start,
    this.end,
    this.allDay = false,
    this.location = '',
    this.description = '',
    this.color,
  });

  final String id;
  final String title;
  final DateTime? start;
  final DateTime? end;
  final bool allDay;
  final String location;
  final String description;
  final String? color;

  static DateTime? _date(dynamic raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final d = DateTime.tryParse(s);
    if (d == null) return null;
    return d.isUtc ? d.toLocal() : d;
  }

  factory CalendarEventItem.fromJson(Map<String, dynamic> j) {
    final allDay = j['all_day'] ?? j['allDay'];
    return CalendarEventItem(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? j['summary'] ?? '').toString(),
      start: _date(j['start_date'] ?? j['startDate'] ?? j['start']),
      end: _date(j['end_date'] ?? j['endDate'] ?? j['end']),
      allDay: allDay == true || allDay == 1 || allDay == '1',
      location: (j['location'] ?? '').toString(),
      description: (j['description'] ?? '').toString(),
      color: j['color']?.toString(),
    );
  }

  /// Whether the event is still relevant at [now] (running or upcoming).
  bool isCurrentOrUpcoming(DateTime now) {
    final s = start;
    if (s == null) return false;
    final today = DateTime(now.year, now.month, now.day);
    if (allDay) {
      return !(end ?? s.add(const Duration(days: 1))).isBefore(
        today.add(const Duration(seconds: 1)),
      );
    }
    return !(end ?? s).isBefore(now);
  }
}

class MailNotificationItem {
  const MailNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    this.link,
    this.read = false,
  });

  final String id;
  final String title;
  final String body;
  final String? link;
  final bool read;

  int get numericId => int.tryParse(id) ?? 0;

  factory MailNotificationItem.fromJson(Map<String, dynamic> j) {
    final read = j['read'];
    return MailNotificationItem(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? j['from'] ?? '').toString(),
      body: (j['body'] ?? j['subject'] ?? '').toString(),
      link: j['link']?.toString(),
      read: read == true || read == 1,
    );
  }
}
