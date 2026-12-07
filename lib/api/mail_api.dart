// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/mail_auth.dart';
import '../models/mail_models.dart';

class MailApiException implements Exception {
  const MailApiException(this.status, this.message);
  final int status;
  final String message;

  @override
  String toString() => message;
}

/// The SSO session is missing or revoked; the user has to sign in again.
class UnauthorizedException extends MailApiException {
  const UnauthorizedException() : super(401, 'unauthorized');
}

/// Client for the mail backend behind the SSO gateway (`/v1/mail-service` → `/api`).
class MailApi {
  MailApi({
    required MailAuthClient auth,
    http.Client? httpClient,
    this.baseUrl = kMailServiceBase,
  }) : _auth = auth,
       _http = httpClient ?? http.Client();

  final MailAuthClient _auth;
  final http.Client _http;
  final String baseUrl;

  static String _enc(String s) => Uri.encodeComponent(s);

  Uri _uri(String path, [Map<String, String>? query]) {
    final u = Uri.parse('$baseUrl$path');
    return (query == null || query.isEmpty)
        ? u
        : u.replace(queryParameters: {...u.queryParameters, ...query});
  }

  Map<String, String> _headers({String? account, bool json = false}) =>
      _auth.authHeaders({
        'Accept': 'application/json',
        if (json) 'Content-Type': 'application/json',
        if (account != null && account.isNotEmpty) 'X-Account-Email': account,
      });

  static String _errorMessage(http.Response r) {
    try {
      final d = jsonDecode(r.body);
      if (d is Map && d['error'] != null) return d['error'].toString();
    } catch (_) {}
    return 'HTTP ${r.statusCode}';
  }

  /// Redirects mean the gateway sent us to the sign-in page.
  static void _check(http.Response r) {
    if (r.statusCode == 401 || (r.statusCode >= 300 && r.statusCode < 400)) {
      throw const UnauthorizedException();
    }
    if (r.statusCode >= 400) {
      throw MailApiException(r.statusCode, _errorMessage(r));
    }
  }

  Future<http.Response> _send(http.BaseRequest req) async {
    req.followRedirects = false;
    final r = await http.Response.fromStream(await _http.send(req));
    _check(r);
    return r;
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? account,
  }) {
    final req = http.Request(method, _uri(path, query))
      ..headers.addAll(_headers(account: account, json: body != null));
    if (body != null) req.body = jsonEncode(body);
    return _send(req);
  }

  static dynamic _decode(http.Response r) {
    if (r.body.trim().isEmpty) return const <String, dynamic>{};
    try {
      return jsonDecode(r.body);
    } catch (_) {
      throw MailApiException(r.statusCode, 'Unexpected response from server');
    }
  }

  Future<dynamic> _getJson(
    String path, {
    Map<String, String>? query,
    String? account,
  }) async =>
      _decode(await _request('GET', path, query: query, account: account));

  static List<Map<String, dynamic>> _list(dynamic d, List<String> keys) {
    dynamic raw = d;
    if (d is Map) {
      raw = null;
      for (final k in keys) {
        if (d[k] is List) {
          raw = d[k];
          break;
        }
      }
    }
    return (raw is List ? raw : const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  String _msgPath(MailMessage m) => '/mail/${_enc(m.box)}/${m.uid}';

  // ── Mailboxes ──────────────────────────────────────────────────────────────

  Future<MailAccounts> accounts() async {
    final d = await _getJson('/mailboxes');
    return MailAccounts.fromJson(d is Map<String, dynamic> ? d : const {});
  }

  Future<List<MailboxFolder>> boxes({String? account}) async {
    final d = await _getJson('/mail/boxes', account: account);
    return _list(d, const [
      'boxes',
      'folders',
    ]).map(MailboxFolder.fromJson).toList();
  }

  Future<MailPage> messages(
    String box, {
    int page = 1,
    int limit = 50,
    bool unreadOnly = false,
    String? account,
  }) async {
    final d = await _getJson(
      '/mail/${_enc(box)}',
      account: account,
      query: {
        'page': '$page',
        if (account != null && box == 'INBOX') 'unified': '0',
        'limit': '$limit',
        if (unreadOnly) 'unread': '1',
      },
    );
    final list = _list(d, const [
      'messages',
      'items',
    ]).map((m) => MailMessage.fromJson(m, box: box, account: account)).toList();
    final total = d is Map
        ? ((d['total'] as num?)?.toInt() ?? list.length)
        : list.length;
    return MailPage(messages: list, total: total, page: page);
  }

  /// Full-text search within one folder, preserving the backend pagination.
  Future<MailPage> searchPage(
    String q, {
    String box = 'INBOX',
    int page = 1,
    int limit = 50,
    String? account,
  }) async {
    final d = await _getJson(
      '/mail/search',
      account: account,
      query: {'q': q.trim(), 'box': box, 'page': '$page', 'limit': '$limit'},
    );
    final messages = _list(d, const [
      'messages',
      'results',
    ]).map((m) => MailMessage.fromJson(m, box: box, account: account)).toList();
    return MailPage(
      messages: messages,
      total: d is Map
          ? (d['total'] as num?)?.toInt() ?? messages.length
          : messages.length,
      page: page,
    );
  }

  Future<List<MailMessage>> search(
    String q, {
    String box = 'INBOX',
    int limit = 50,
    String? account,
  }) async =>
      (await searchPage(q, box: box, limit: limit, account: account)).messages;

  // ── Single messages ────────────────────────────────────────────────────────

  Future<MailMessage> readMessage(MailMessage ref) async {
    final d = await _getJson(_msgPath(ref), account: ref.account);
    final m = (d is Map && d['message'] is Map<String, dynamic>)
        ? d['message'] as Map<String, dynamic>
        : d as Map<String, dynamic>;
    // The detail response has no folder; keep the one we requested.
    return MailMessage.fromJson(
      {...m, 'box': ref.box},
      box: ref.box,
      account: ref.account,
    );
  }

  Future<void> setFlags(
    MailMessage m, {
    List<String> add = const [],
    List<String> remove = const [],
  }) async {
    await _request(
      'PUT',
      '${_msgPath(m)}/flags',
      account: m.account,
      body: {'add': add, 'remove': remove},
    );
  }

  Future<void> setSeen(MailMessage m, bool seen) => seen
      ? setFlags(m, add: const [kFlagSeen])
      : setFlags(m, remove: const [kFlagSeen]);

  Future<void> setFlagged(MailMessage m, bool flagged) => flagged
      ? setFlags(m, add: const [kFlagFlagged])
      : setFlags(m, remove: const [kFlagFlagged]);

  /// Moves to Trash; in Trash the message is deleted for good.
  Future<void> deleteMessage(MailMessage m) async {
    await _request('DELETE', _msgPath(m), account: m.account);
  }

  Future<void> moveMessage(MailMessage m, String destination) async {
    await _request(
      'PUT',
      '${_msgPath(m)}/move',
      account: m.account,
      body: {'destination': destination},
    );
  }

  Future<Uint8List> downloadAttachment(MailMessage m, int index) async {
    final r = await _request(
      'GET',
      '${_msgPath(m)}/attachment/$index',
      account: m.account,
    );
    return r.bodyBytes;
  }

  Future<void> archiveAttachmentToDocs(MailMessage m, int index) async {
    await _request(
      'POST',
      '${_msgPath(m)}/attachment/$index/archive-to-docs',
      account: m.account,
    );
  }

  // ── Sending ────────────────────────────────────────────────────────────────

  Future<SendResult> send(OutgoingMail mail) async {
    final req = http.MultipartRequest('POST', _uri('/send'))
      ..headers.addAll(_headers());
    void field(String k, String? v) {
      if (v != null && v.trim().isNotEmpty) req.fields[k] = v.trim();
    }

    field('to', mail.to);
    field('cc', mail.cc);
    field('bcc', mail.bcc);
    req.fields['subject'] = mail.subject.trim();
    req.fields['text'] = mail.text;
    field('inReplyTo', mail.inReplyTo);
    field('references', mail.references);
    field('fromAccount', mail.fromAccount);
    for (final a in mail.attachments) {
      if (a.bytes != null) {
        req.files.add(
          http.MultipartFile.fromBytes(
            'attachments',
            a.bytes!,
            filename: a.filename,
          ),
        );
      } else if (a.path != null) {
        req.files.add(
          await http.MultipartFile.fromPath(
            'attachments',
            a.path!,
            filename: a.filename,
          ),
        );
      }
    }
    final r = await _send(req);
    final d = _decode(r);
    return SendResult(
      sentCopySaved: !(d is Map && d['sentCopySaved'] == false),
    );
  }

  // ── Calendar & notifications ───────────────────────────────────────────────

  Future<List<CalendarEventItem>> calendarEvents() async {
    final d = await _getJson('/calendar');
    return _list(d, const ['events']).map(CalendarEventItem.fromJson).toList();
  }

  Future<void> saveEvent({
    String? id,
    required String title,
    required DateTime start,
    DateTime? end,
    bool allDay = false,
    String location = '',
    String description = '',
  }) async {
    await _request(
      id == null ? 'POST' : 'PUT',
      '/calendar${id == null ? '' : '/${_enc(id)}'}',
      body: {
        'title': title.trim(),
        'startDate': allDay
            ? start.toIso8601String().substring(0, 10)
            : start.toIso8601String(),
        'endDate': end == null
            ? null
            : (allDay
                  ? end.toIso8601String().substring(0, 10)
                  : end.toIso8601String()),
        'allDay': allDay,
        'location': location,
        'description': description,
      },
    );
  }

  Future<void> deleteEvent(String id) async {
    await _request('DELETE', '/calendar/${_enc(id)}');
  }

  Future<List<MailNotificationItem>> notifications({int limit = 20}) async {
    final d = await _getJson('/notifications', query: {'limit': '$limit'});
    return _list(d, const [
      'notifications',
    ]).map(MailNotificationItem.fromJson).toList();
  }

  Future<void> markNotificationRead(String id) async {
    await _request(
      'PUT',
      '/notifications/${_enc(id)}/read',
      body: const <String, dynamic>{},
    );
  }
}
