import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../l10n.dart';
import '../models/mail_models.dart';

const String kSsoCookieName = 'noemt_sso';
const String k2faPendingCookieName = 'noemt_2fa_pending';

abstract class TokenStore {
  Future<({String? cookie, String? email})> read();
  Future<void> write({String? cookie, String? email});
  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<({String? cookie, String? email})> read() async => (
    cookie: await _storage.read(key: 'noemt_sso_cookie'),
    email: await _storage.read(key: 'mail_email'),
  );

  @override
  Future<void> write({String? cookie, String? email}) async {
    if (cookie != null) {
      await _storage.write(key: 'noemt_sso_cookie', value: cookie);
    }
    if (email != null) await _storage.write(key: 'mail_email', value: email);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: 'noemt_sso_cookie');
    await _storage.delete(key: 'mail_email');
    // Bearer token of the retired direct-mailbox login (never accepted by the gateway).
    await _storage.delete(key: 'mail_jwt');
  }
}

class MemoryTokenStore implements TokenStore {
  String? _cookie;
  String? _email;

  @override
  Future<({String? cookie, String? email})> read() async =>
      (cookie: _cookie, email: _email);

  @override
  Future<void> write({String? cookie, String? email}) async {
    if (cookie != null) _cookie = cookie;
    if (email != null) _email = email;
  }

  @override
  Future<void> clear() async {
    _cookie = null;
    _email = null;
  }
}

class MailSession {
  const MailSession({
    required this.authenticated,
    this.email,
    this.displayName,
    this.language,
    this.offline = false,
  });

  final bool authenticated;
  final String? email;
  final String? displayName;

  /// `de` or `en` from the noemt account.
  final String? language;

  /// Restored from storage while noemt.dev was unreachable.
  final bool offline;

  factory MailSession.fromJson(
    Map<String, dynamic> j, {
    String? fallbackEmail,
  }) => MailSession(
    authenticated: j['authenticated'] == true,
    email: (j['email'] ?? fallbackEmail)?.toString(),
    displayName: j['displayName']?.toString(),
    language: j['language']?.toString(),
  );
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
  const MailLoginError(this.message, {this.restart = false});
  final String message;

  /// The 2FA challenge is gone; the user has to enter the password again.
  final bool restart;
}

/// Signs in against the noemt SSO gateway (account.noemt.dev) and keeps the
/// `noemt_sso` session cookie, which the gateway accepts for `/v1/*` requests.
class MailAuthClient {
  MailAuthClient({
    http.Client? httpClient,
    TokenStore? store,
    this.accountOrigin = kAccountOrigin,
    this.webmailOrigin = kWebmailOrigin,
  }) : _http = httpClient ?? http.Client(),
       _store = store ?? SecureTokenStore();

  final http.Client _http;
  final TokenStore _store;
  final String accountOrigin;
  final String webmailOrigin;
  String? _cookie;
  String? _pending2fa;
  String? _email;

  bool get hasSession => _cookie != null && _cookie!.isNotEmpty;
  String? get email => _email;

  /// The raw session cookie (account theme and events use it).
  String? get cookie => _cookie;

  Future<void> load() async {
    final s = await _store.read();
    _cookie = s.cookie;
    _email = s.email;
  }

  Map<String, String> authHeaders([Map<String, String>? extra]) {
    final h = <String, String>{...?extra};
    if (hasSession) {
      h['Cookie'] = '$kSsoCookieName=$_cookie';
      h['X-SSO-Cookie'] = _cookie!;
    }
    return h;
  }

  /// Extracts a cookie value from (possibly folded) Set-Cookie headers.
  static String? cookieFrom(http.BaseResponse resp, String name) {
    final raw = resp.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return null;
    final m = RegExp('(?:^|[,;]\\s*)${RegExp.escape(name)}=([^;,\\s]*)')
        .firstMatch(raw);
    final v = m?.group(1);
    if (v == null || v.isEmpty) return null;
    try {
      return Uri.decodeComponent(v);
    } catch (_) {
      return v;
    }
  }

  Future<http.Response> _send(http.BaseRequest req) async {
    req.followRedirects = false;
    return http.Response.fromStream(await _http.send(req));
  }

  static Map<String, dynamic> _jsonMap(String body) {
    try {
      final d = jsonDecode(body);
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// Restores the stored session and asks the gateway whether it is still valid.
  /// Network failures keep the stored session (offline start) instead of signing out.
  Future<MailSession> checkSession() async {
    await load();
    if (!hasSession) return const MailSession(authenticated: false);
    final http.Response r;
    try {
      r = await _send(
        http.Request('GET', Uri.parse('$webmailOrigin/v1/session'))
          ..headers.addAll(authHeaders({'Accept': 'application/json'})),
      );
    } catch (_) {
      return MailSession(authenticated: true, email: _email, offline: true);
    }
    if (r.statusCode >= 500) {
      return MailSession(authenticated: true, email: _email, offline: true);
    }
    final body = _jsonMap(r.body);
    if (r.statusCode == 200 && body['authenticated'] == true) {
      final s = MailSession.fromJson(body, fallbackEmail: _email);
      if (s.email != null && s.email != _email) {
        _email = s.email;
        await _store.write(email: _email);
      }
      return s;
    }
    await _clearLocal();
    return const MailSession(authenticated: false);
  }

  Future<MailLoginResult> loginSso(String email, String password) async {
    final normalized = email.trim().toLowerCase();
    final http.Response r;
    try {
      r = await _send(
        http.Request('POST', Uri.parse('$accountOrigin/sso/login'))
          ..headers.addAll({
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          })
          ..body = jsonEncode({'email': normalized, 'password': password}),
      );
    } catch (_) {
      return MailLoginError(tr('errNetwork'));
    }
    final body = _jsonMap(r.body);
    if (r.statusCode >= 400) {
      final msg = body['error']?.toString();
      return MailLoginError(
        msg?.isNotEmpty == true
            ? msg!
            : tr('errSignInFailed', {'status': r.statusCode}),
      );
    }
    if (body['requires2fa'] == true) {
      _pending2fa = cookieFrom(r, k2faPendingCookieName);
      _email = normalized;
      if (_pending2fa == null) {
        return MailLoginError(tr('err2faExpired'), restart: true);
      }
      return const MailLoginNeeds2fa();
    }
    final cookie = cookieFrom(r, kSsoCookieName);
    if (cookie == null) return MailLoginError(tr('errSessionNotCreated'));
    _cookie = cookie;
    _email = (body['email'] ?? normalized).toString();
    await _store.write(cookie: _cookie, email: _email);
    return MailLoginSuccess(
      MailSession.fromJson({
        ...body,
        'authenticated': true,
      }, fallbackEmail: _email),
    );
  }

  /// Completes the TOTP step. The gateway answers with a redirect: a new `noemt_sso`
  /// cookie on success, `/sso/2fa?error=…` for a wrong code, `/sso/login` when expired.
  Future<MailLoginResult> verify2fa(String code) async {
    final pending = _pending2fa;
    if (pending == null) {
      return MailLoginError(tr('err2faExpired'), restart: true);
    }
    final http.Response r;
    try {
      r = await _send(
        http.Request('POST', Uri.parse('$accountOrigin/sso/2fa'))
          ..headers.addAll({
            'Cookie': '$k2faPendingCookieName=$pending',
            'Accept': 'application/json',
          })
          ..bodyFields = {'code': code.trim()},
      );
    } catch (_) {
      return MailLoginError(tr('errNetwork'));
    }
    final cookie = cookieFrom(r, kSsoCookieName);
    if (cookie != null) {
      _cookie = cookie;
      _pending2fa = null;
      await _store.write(cookie: _cookie, email: _email);
      final s = await checkSession();
      return s.authenticated
          ? MailLoginSuccess(s)
          : MailLoginError(tr('errSessionNotCreated'));
    }
    final location = r.headers['location'] ?? '';
    if (location.contains('/sso/login')) {
      _pending2fa = null;
      return MailLoginError(tr('err2faExpired'), restart: true);
    }
    return MailLoginError(tr('err2faFailed'));
  }

  void cancel2fa() => _pending2fa = null;

  Future<void> _clearLocal() async {
    _cookie = null;
    _pending2fa = null;
    _email = null;
    await _store.clear();
  }

  /// Revokes the SSO session on the server, then forgets it locally (even offline).
  Future<void> logout() async {
    if (hasSession) {
      try {
        await _send(
          http.Request('POST', Uri.parse('$accountOrigin/sso/logout'))
            ..headers.addAll(authHeaders({'Accept': 'application/json'})),
        );
      } catch (_) {
        // Clear local credentials even when the server cannot be reached.
      }
    }
    await _clearLocal();
  }

  /// Drops a session the server already rejected (HTTP 401), without a network call.
  Future<void> forget() => _clearLocal();
}
