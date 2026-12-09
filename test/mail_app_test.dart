import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_mail/api/mail_api.dart';
import 'package:noemt_mail/auth/mail_auth.dart';
import 'package:noemt_mail/models/mail_models.dart';
import 'package:noemt_mail/l10n.dart';
import 'package:noemt_mail/ui/mail_home.dart';
import 'package:noemt_mail/ui/compose_screen.dart';
import 'package:noemt_mail/ui/dock.dart';
import 'package:noemt_mail/ui/html_body.dart';
import 'package:noemt_mail/services/mail_notifications.dart';

void main() {
  setUp(() => L10n.setLanguage('en'));
  test('Folded Set-Cookie with expiry comma retains the pending challenge', () {
    final r = http.Response(
      '',
      200,
      headers: {
        'set-cookie': 'other=a; Expires=Wed, 09 Jun 2027 10:18:14 GMT, noemt_2fa_pending=pending%3Dvalue; HttpOnly',
      },
    );
    expect(
      MailAuthClient.cookieFrom(r, k2faPendingCookieName),
      'pending=value',
    );
  });
  test(
    'Calendar create uses backend field names and date-only all-day bounds',
    () async {
      final api = MailApi(
        auth: MailAuthClient(store: MemoryTokenStore()),
        httpClient: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, '/v1/mail-service/calendar');
          final body = jsonDecode(req.body);
          expect(body['startDate'], '2026-12-07');
          expect(body['endDate'], '2026-12-08');
          expect(body['allDay'], true);
          return http.Response('{}', 200);
        }),
      );
      await api.saveEvent(
        title: 'Meeting',
        start: DateTime(2026, 12, 7),
        end: DateTime(2026, 12, 8),
        allDay: true,
      );
    },
  );
  testWidgets(
    'Reader marks seen, displays content, and updates stars only after success',
    (tester) async {
      var star = false;
      final api = MailApi(
        auth: MailAuthClient(store: MemoryTokenStore()),
        httpClient: MockClient((req) async {
          if (req.method == 'GET') {
            return http.Response(
              '{"uid":7,"subject":"Hello","text":"Message body","from":[{"address":"alice@example.com"}]}',
              200,
            );
          }
          if ((jsonDecode(req.body)['add'] as List).contains(r'\Flagged')) {
            star = true;
          }
          return http.Response('{}', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MailReader(
              api: api,
              message: const MailMessage(uid: 7),
              onError: (_) async {},
              onChanged: (_, _) {},
              onCompose: (_, _, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Message body'), findsOneWidget);
      await tester.tap(find.byTooltip('Star'));
      await tester.pumpAndSettle();
      expect(star, true);
      expect(find.byTooltip('Remove star'), findsOneWidget);
    },
  );
  test('Translation tables have matching keys and account language wins', () {
    expect(kStringsDe.keys.toSet(), kStringsEn.keys.toSet());
    L10n.setLanguage('de-DE');
    expect(tr('send'), 'Senden');
  });
  for (final offline in [false, true]) {
    test(
      'Logout revokes SSO and clears credentials even offline: $offline',
      () async {
        final store = MemoryTokenStore();
        await store.write(cookie: 'session', email: 'me@noemt.dev');
        var called = false;
        final auth = MailAuthClient(
          store: store,
          httpClient: MockClient((req) async {
            called = true;
            expect(req.method, 'POST');
            expect(req.url.toString(), 'https://account.noemt.dev/sso/logout');
            expect(req.headers['Cookie'], 'noemt_sso=session');
            if (offline) throw http.ClientException('Offline');
            return http.Response('{}', 200);
          }),
        );
        await auth.load();
        await auth.logout();
        expect(called, true);
        expect(await store.read(), (cookie: null, email: null));
      },
    );
  }
  test(
    'Session network outage retains stored credentials, 401 clears them',
    () async {
      final store = MemoryTokenStore();
      await store.write(cookie: 'session');
      var status = 503;
      final auth = MailAuthClient(
        store: store,
        httpClient: MockClient((_) async => http.Response('{}', status)),
      );
      expect((await auth.checkSession()).offline, true);
      status = 401;
      expect((await auth.checkSession()).authenticated, false);
      expect(auth.hasSession, false);
    },
  );
  test('2FA carries pending cookie and persists returned session', () async {
    final store = MemoryTokenStore();
    final auth = MailAuthClient(
      store: store,
      httpClient: MockClient((req) async {
        if (req.url.path == '/sso/login') {
          return http.Response(
            '{"requires2fa":true}',
            200,
            headers: {'set-cookie': 'noemt_2fa_pending=pending; HttpOnly'},
          );
        }
        if (req.url.path == '/sso/2fa') {
          expect(req.headers['Cookie'], 'noemt_2fa_pending=pending');
          expect(req.body, 'code=123456');
          return http.Response(
            '',
            302,
            headers: {
              'set-cookie': 'noemt_sso=session; HttpOnly',
              'location': '/',
            },
          );
        }
        return http.Response(
          '{"authenticated":true,"email":"me@noemt.dev","language":"de"}',
          200,
        );
      }),
    );
    expect(
      await auth.loginSso('me@noemt.dev', 'password'),
      isA<MailLoginNeeds2fa>(),
    );
    final result = await auth.verify2fa('123456');
    expect(result, isA<MailLoginSuccess>());
    expect((result as MailLoginSuccess).session.language, 'de');
    expect((await store.read()).cookie, 'session');
  });
  test(
    'Flags and account headers match backend; nested folders are encoded',
    () async {
      final auth = MailAuthClient(store: MemoryTokenStore());
      final api = MailApi(
        auth: auth,
        httpClient: MockClient((req) async {
          expect(req.method, 'PUT');
          expect(req.url.path, contains('Projects'));
          expect(req.url.toString(), contains('Projects%2F2026'));
          expect(req.headers['X-Account-Email'], 'other@example.com');
          expect(jsonDecode(req.body), {
            'add': [r'\Seen'],
            'remove': [],
          });
          return http.Response('{}', 200);
        }),
      );
      await api.setSeen(
        const MailMessage(
          uid: 3,
          box: 'Projects/2026',
          account: 'other@example.com',
        ),
        true,
      );
    },
  );
  test('API gateway redirects are expired sessions', () async {
    final api = MailApi(
      auth: MailAuthClient(store: MemoryTokenStore()),
      httpClient: MockClient((_) async => http.Response('', 302)),
    );
    expect(api.boxes(), throwsA(isA<UnauthorizedException>()));
  });
  test(
    'Message parser preserves account, real folder and structured recipients',
    () {
      final m = MailMessage.fromJson({
        'uid': 12,
        'account': 'other@example.com',
        'sourceBox': 'INBOX',
        'from': [
          {'name': 'Alice', 'address': 'alice@example.com'},
        ],
        'flags': [r'\Flagged'],
        'attachments': [
          {'filename': 'invoice.pdf', 'contentType': 'application/pdf'},
        ],
      }, box: 'Finance');
      expect(m.sender!.display, 'Alice');
      expect(m.flagged, true);
      expect(m.box, 'INBOX');
      expect(m.visibleAttachments.single.canArchiveToDocs, true);
      expect(m.key, 'other@example.com|INBOX|12');
    },
  );
  test('HTML removes active elements, blocks remote loads by default, preserves text', () {
    final clean = sanitizeEmailHtml(
      '<script>alert(1)</script><p onclick="bad()">Hello <a href="javascript:bad()">world</a></p><img src="https://tracker.test/pixel">',
    );
    expect(clean, isNot(contains('<script')));
    expect(clean, isNot(contains('onclick')));
    expect(clean, isNot(contains('javascript:')));
    expect(hasRemoteImages(clean), true);
    expect(emailDocument(clean), contains("img-src data: cid:;"));
    expect(htmlToPlainText(clean), 'Hello world');
  });
  test(
    'Notification backlog is suppressed and only new unread mail alerts',
    () {
      const old = MailNotificationItem(id: '1', title: '', body: '');
      const next = MailNotificationItem(id: '2', title: '', body: '');
      expect(selectNewNotifications([old], null).toShow, isEmpty);
      expect(selectNewNotifications([old, next], 1).toShow, [next]);
    },
  );
  testWidgets('Phone and tablet navigation, loading errors and retry', (
    tester,
  ) async {
    var fail = true;
    final auth = MailAuthClient(store: MemoryTokenStore());
    final api = MailApi(
      auth: auth,
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/mail/INBOX')) {
          return http.Response(
            fail ? '{"error":"Unavailable"}' : '{"messages":[],"total":0}',
            fail ? 503 : 200,
          );
        }
        if (req.url.path.endsWith('/mailboxes')) {
          return http.Response('{"mailboxes":[]}', 200);
        }
        return http.Response('[]', 200);
      }),
    );
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MailHomeScreen(
          api: api,
          auth: auth,
          session: const MailSession(authenticated: true),
          onSignedOut: () {},
          enablePolling: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MailDock), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No messages in Inbox.'), findsOneWidget);
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Select a message to read'), findsOneWidget);
  });
  testWidgets(
    'Composer validates recipients before sending and warns before losing edits',
    (tester) async {
      var sends = 0;
      final api = MailApi(
        auth: MailAuthClient(store: MemoryTokenStore()),
        httpClient: MockClient((_) async {
          sends++;
          return http.Response('{}', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  c,
                  MaterialPageRoute(builder: (_) => ComposeScreen(api: api)),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Add at least one recipient.'), findsOneWidget);
      expect(sends, 0);
      await tester.enterText(find.byType(TextField).first, 'alice@example.com');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard this message?'), findsOneWidget);
    },
  );
}
