const String kWebmailOrigin = 'https://webmail.noemt.dev';
const String kAccountOrigin = 'https://account.noemt.dev';

class MailboxFolder {
  const MailboxFolder({
    required this.name,
    required this.path,
    this.unseen = 0,
    this.total = 0,
  });

  final String name;
  final String path;
  final int unseen;
  final int total;

  factory MailboxFolder.fromJson(Map<String, dynamic> j) {
    final path = (j['path'] ?? j['name'] ?? 'INBOX').toString();
    return MailboxFolder(
      name: (j['name'] ?? path).toString(),
      path: path,
      unseen: (j['unseen'] as num?)?.toInt() ?? 0,
      total: (j['total'] ?? j['messages'] as num?)?.toInt() ?? 0,
    );
  }
}

class MailAttachment {
  const MailAttachment({required this.index, required this.filename, this.contentType = '', this.size = 0});

  final int index;
  final String filename;
  final String contentType;
  final int size;

  factory MailAttachment.fromJson(int idx, Map<String, dynamic> j) {
    return MailAttachment(
      index: (j['index'] as num?)?.toInt() ?? idx,
      filename: (j['filename'] ?? 'attachment').toString(),
      contentType: (j['contentType'] ?? j['mimeType'] ?? '').toString(),
      size: (j['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class MailMessage {
  const MailMessage({
    required this.uid,
    required this.subject,
    required this.from,
    this.to = const [],
    this.date = '',
    this.preview = '',
    this.text = '',
    this.html = '',
    this.seen = false,
    this.flagged = false,
    this.attachments = const [],
    this.mailbox = 'INBOX',
  });

  final int uid;
  final String subject;
  final String from;
  final List<String> to;
  final String date;
  final String preview;
  final String text;
  final String html;
  final bool seen;
  final bool flagged;
  final List<MailAttachment> attachments;
  final String mailbox;

  static String _formatAddress(dynamic raw) {
    if (raw is String) return raw;
    if (raw is Map<String, dynamic>) {
      final name = (raw['name'] ?? '').toString().trim();
      final addr = (raw['address'] ?? raw['email'] ?? '').toString().trim();
      if (name.isNotEmpty && addr.isNotEmpty) return '$name <$addr>';
      return addr.isNotEmpty ? addr : name;
    }
    if (raw is List && raw.isNotEmpty) return _formatAddress(raw.first);
    return '';
  }

  factory MailMessage.fromJson(Map<String, dynamic> j, {String mailbox = 'INBOX'}) {
    final flags = (j['flags'] as List?)?.map((e) => e.toString()).toSet() ?? const <String>{};
    final rawAtts = (j['attachments'] as List?) ?? const [];
    final atts = <MailAttachment>[];
    for (int i = 0; i < rawAtts.length; i++) {
      final item = rawAtts[i];
      if (item is Map<String, dynamic>) atts.add(MailAttachment.fromJson(i, item));
    }
    final rawTo = (j['to'] is List) ? (j['to'] as List).map(_formatAddress).where((s) => s.isNotEmpty).toList() : <String>[];
    return MailMessage(
      uid: (j['uid'] as num?)?.toInt() ?? 0,
      subject: (j['subject'] ?? '(No subject)').toString(),
      from: _formatAddress(j['from']),
      to: rawTo,
      date: (j['date'] ?? j['receivedAt'] ?? '').toString(),
      preview: (j['snippet'] ?? j['preview'] ?? j['text'] ?? '').toString(),
      text: (j['text'] ?? '').toString(),
      html: (j['html'] ?? '').toString(),
      seen: j['seen'] == true || flags.contains('\\Seen'),
      flagged: j['flagged'] == true || flags.contains('\\Flagged'),
      attachments: atts,
      mailbox: mailbox,
    );
  }
}

class CalendarEventItem {
  const CalendarEventItem({required this.id, required this.title, required this.start, this.location = ''});

  final String id;
  final String title;
  final String start;
  final String location;

  factory CalendarEventItem.fromJson(Map<String, dynamic> j) {
    return CalendarEventItem(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? j['summary'] ?? 'Event').toString(),
      start: (j['start'] ?? j['startsAt'] ?? '').toString(),
      location: (j['location'] ?? '').toString(),
    );
  }
}

class MailNotificationItem {
  const MailNotificationItem({required this.id, required this.title, required this.body});

  final String id;
  final String title;
  final String body;

  factory MailNotificationItem.fromJson(Map<String, dynamic> j) {
    return MailNotificationItem(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? j['from'] ?? 'New Email').toString(),
      body: (j['body'] ?? j['subject'] ?? '').toString(),
    );
  }
}
