import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../models/mail_models.dart';

abstract class TokenStore {
  Future<({String? cookie, String? jwt, String? email})> read();
  Future<void> write({String? cookie, String? jwt, String? email});
  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<({String? cookie, String? jwt, String? email})> read() async => (
        cookie: await _storage.read(key: 'noemt_sso_cookie'),
        jwt: await _storage.read(key: 'mail_jwt'),
        email: await _storage.read(key: 'mail_email'),
      );

  @override
  Future<void> write({String? cookie, String? jwt, String? email}) async {
    if (cookie != null) await _storage.write(key: 'noemt_sso_cookie', value: cookie);
    if (jwt != null) await _storage.write(key: 'mail_jwt', value: jwt);
    if (email != null) await _storage.write(key: 'mail_email', value: email);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: 'noemt_sso_cookie');
    await _storage.delete(key: 'mail_jwt');
    await _storage.delete(key: 'mail_email');
  }
}

class MemoryTokenStore implements TokenStore {
  String? _cookie;
  String? _jwt;
  String? _email;

  @override
  Future<({String? cookie, String? jwt, String? email})> read() async => (cookie: _cookie, jwt: _jwt, email: _email);

  @override
  Future<void> write({String? cookie, String? jwt, String? email}) async {
    if (cookie != null) _cookie = cookie;
    if (jwt != null) _jwt = jwt;
    if (email != null) _email = email;
  }

  @override
  Future<void> clear() async {
    _cookie = null;
    _jwt = null;
    _email = null;
  }
}

class MailSession {
  const MailSession({required this.authenticated, this.email});
  final bool authenticated;
  final String? email;
}

sealed class MailLoginResult {
  const MailLoginResult();
}

class MailLoginSuccess extends MailLoginResult {
  const MailLoginSuccess(this.session);
  final MailSession session;
}

class MailLoginNeeds2fa extends MailLoginResult {
  const MailLoginNeeds2fa();
}

class MailLoginError extends MailLoginResult {
  const MailLoginError(this.message);
  final String message;
}

class MailAuthClient {
  MailAuthClient({http.Client? httpClient, TokenStore? store})
      : _http = httpClient ?? http.Client(),
        _store = store ?? SecureTokenStore();

  final http.Client _http;
  final TokenStore _store;
  String? _cookie;
  String? _jwt;
  String? _email;

  Future<void> load() async {
    final s = await _store.read();
    _cookie = s.cookie;
    _jwt = s.jwt;
    _email = s.email;
  }

  Map<String, String> authHeaders([Map<String, String>? extra]) {
    final h = <String, String>{...?extra};
    if (_cookie != null && _cookie!.isNotEmpty) {
      h['Cookie'] = 'noemt_sso=$_cookie';
      h['X-SSO-Cookie'] = _cookie!;
    }
    if (_jwt != null && _jwt!.isNotEmpty) {
      h['Authorization'] = 'Bearer $_jwt';
    }
    return h;
  }

  void _captureSsoCookie(http.BaseResponse resp) {
    final raw = resp.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final m = RegExp(r'(?:^|,\s*)noemt_sso=([^;,\s]+)').firstMatch(raw);
    if (m != null) _cookie = m.group(1);
  }

  Future<MailSession> checkSession() async {
    await load();
    if ((_cookie == null || _cookie!.isEmpty) && (_jwt == null || _jwt!.isEmpty)) {
      return const MailSession(authenticated: false);
    }
    final r = await _http.get(Uri.parse('$kWebmailOrigin/api/mail/boxes'), headers: authHeaders());
    if (r.statusCode == 200) return MailSession(authenticated: true, email: _email);
    return const MailSession(authenticated: false);
  }

  Future<MailLoginResult> loginSso(String email, String password) async {
    _email = email.trim();
    final r = await _http.post(
      Uri.parse('$kAccountOrigin/sso/login'),
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({'email': _email, 'password': password}),
    );
    _captureSsoCookie(r);
    await _store.write(cookie: _cookie, email: _email);
    Map<String, dynamic> body = {};
    try {
      body = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {}
    if (r.statusCode >= 400) return MailLoginError((body['error'] ?? 'Sign in failed (${r.statusCode})').toString());
    if (body['requires2fa'] == true) return const MailLoginNeeds2fa();
    final s = await checkSession();
    return s.authenticated ? MailLoginSuccess(s) : const MailLoginError('Could not establish webmail session');
  }

  Future<MailLoginResult> verify2fa(String code) async {
    final req = http.Request('POST', Uri.parse('$kAccountOrigin/sso/2fa'))
      ..followRedirects = false
      ..headers.addAll(authHeaders({'Content-Type': 'application/x-www-form-urlencoded'}))
      ..bodyFields = {'code': code.trim()};
    final streamed = await _http.send(req);
    final resp = await http.Response.fromStream(streamed);
    _captureSsoCookie(resp);
    await _store.write(cookie: _cookie, email: _email);
    final s = await checkSession();
    return s.authenticated ? MailLoginSuccess(s) : const MailLoginError('2FA verification failed');
  }

  Future<MailLoginResult> loginMailCredentials(String email, String password) async {
    _email = email.trim();
    final r = await _http.post(
      Uri.parse('$kWebmailOrigin/api/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': _email, 'password': password}),
    );
    if (r.statusCode >= 400) return MailLoginError('Mailbox login failed (${r.statusCode})');
    final d = jsonDecode(r.body) as Map<String, dynamic>;
    _jwt = (d['token'] ?? d['accessToken'] ?? '').toString();
    await _store.write(jwt: _jwt, email: _email);
    final s = await checkSession();
    return s.authenticated ? MailLoginSuccess(s) : const MailLoginError('Mail token rejected');
  }

  Future<void> logout() async {
    if (_cookie != null && _cookie!.isNotEmpty) {
      try {
        await _http.post(
          Uri.parse('https://media.noemt.dev/app/api/logout'),
          headers: authHeaders(),
          body: '{}',
        );
      } catch (_) {
        // Clear local credentials even when the server cannot be reached.
      }
    }
    _cookie = null;
    _jwt = null;
    _email = null;
    await _store.clear();
  }
}
