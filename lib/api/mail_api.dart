import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/mail_auth.dart';
import '../models/mail_models.dart';

class UnauthorizedException implements Exception {
  const UnauthorizedException();
}

class MailApi {
  MailApi({required MailAuthClient auth, http.Client? httpClient})
      : this._(auth, httpClient ?? http.Client());

  MailApi._(this._auth, this._http);

  final MailAuthClient _auth;
  final http.Client _http;

  Future<dynamic> _getJson(String path) async {
    final r = await _http.get(Uri.parse('$kWebmailOrigin$path'), headers: _auth.authHeaders());
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) throw Exception('HTTP ${r.statusCode}: ${r.body}');
    return jsonDecode(r.body);
  }

  Future<dynamic> _reqJson(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$kWebmailOrigin$path');
    final hdrs = _auth.authHeaders({'Content-Type': 'application/json'});
    late http.Response r;
    if (method == 'PUT') {
      r = await _http.put(uri, headers: hdrs, body: jsonEncode(body ?? const {}));
    } else if (method == 'POST') {
      r = await _http.post(uri, headers: hdrs, body: jsonEncode(body ?? const {}));
    } else if (method == 'DELETE') {
      r = await _http.delete(uri, headers: hdrs);
    } else {
      throw ArgumentError('Unsupported method: $method');
    }
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) throw Exception('HTTP ${r.statusCode}: ${r.body}');
    return r.body.isEmpty ? const {} : jsonDecode(r.body);
  }

  Future<List<MailboxFolder>> boxes() async {
    final d = await _getJson('/api/mail/boxes');
    final list = d is List ? d : ((d as Map)['boxes'] ?? (d['folders']) ?? const []) as List;
    return list.whereType<Map<String, dynamic>>().map(MailboxFolder.fromJson).toList();
  }

  Future<List<MailMessage>> messages(String box, {int limit = 50}) async {
    final d = await _getJson('/api/mail/${Uri.encodeComponent(box)}?limit=$limit');
    final list = d is List ? d : ((d as Map)['messages'] ?? d['items'] ?? const []) as List;
    return list.whereType<Map<String, dynamic>>().map((m) => MailMessage.fromJson(m, mailbox: box)).toList();
  }

  Future<MailMessage> readMessage(String box, int uid) async {
    final d = await _getJson('/api/mail/${Uri.encodeComponent(box)}/$uid') as Map<String, dynamic>;
    final m = (d['message'] is Map<String, dynamic>) ? d['message'] as Map<String, dynamic> : d;
    return MailMessage.fromJson(m, mailbox: box);
  }

  Future<void> setFlags(String box, int uid, {bool? seen, bool? flagged}) async {
    await _reqJson('PUT', '/api/mail/${Uri.encodeComponent(box)}/$uid/flags', {
      'seen': ?seen,
      'flagged': ?flagged,
    });
  }

  Future<void> deleteMessage(String box, int uid) async {
    await _reqJson('DELETE', '/api/mail/${Uri.encodeComponent(box)}/$uid');
  }

  Future<void> archiveAttachmentToDocs(String box, int uid, int index) async {
    await _reqJson('POST', '/api/mail/${Uri.encodeComponent(box)}/$uid/attachment/$index/archive-to-docs');
  }

  Future<void> send({required String to, String cc = '', required String subject, required String text}) async {
    final req = http.MultipartRequest('POST', Uri.parse('$kWebmailOrigin/api/send'));
    req.headers.addAll(_auth.authHeaders());
    req.fields['to'] = to.trim();
    if (cc.trim().isNotEmpty) req.fields['cc'] = cc.trim();
    req.fields['subject'] = subject.trim();
    req.fields['text'] = text;
    final resp = await http.Response.fromStream(await _http.send(req));
    if (resp.statusCode == 401) throw const UnauthorizedException();
    if (resp.statusCode >= 400) throw Exception('Send failed (${resp.statusCode}): ${resp.body}');
  }

  Future<List<MailMessage>> search(String q) async {
    final d = await _getJson('/api/mail/search?q=${Uri.encodeQueryComponent(q.trim())}');
    final list = d is List ? d : ((d as Map)['messages'] ?? d['results'] ?? const []) as List;
    return list.whereType<Map<String, dynamic>>().map(MailMessage.fromJson).toList();
  }

  Future<List<CalendarEventItem>> calendarEvents() async {
    final d = await _getJson('/api/calendar');
    final list = d is List ? d : ((d as Map)['events'] ?? const []) as List;
    return list.whereType<Map<String, dynamic>>().map(CalendarEventItem.fromJson).toList();
  }

  Future<List<MailNotificationItem>> unreadNotifications() async {
    final d = await _getJson('/api/notifications/unread');
    final list = d is List ? d : ((d as Map)['notifications'] ?? const []) as List;
    return list.whereType<Map<String, dynamic>>().map(MailNotificationItem.fromJson).toList();
  }

  Future<void> markNotificationRead(String id) async {
    await _reqJson('PUT', '/api/notifications/${Uri.encodeComponent(id)}/read');
  }
}
