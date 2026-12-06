import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:noemt_mail/api/mail_api.dart';
import 'package:noemt_mail/auth/mail_auth.dart';
import 'package:noemt_mail/models/mail_models.dart';
import 'package:noemt_mail/ui/mail_home.dart';

void main() {
  for (final serverUnavailable in [false, true]) {
    test('Logout revokes the server session before clearing local credentials (offline: $serverUnavailable)', () async {
      final store = MemoryTokenStore();
      await store.write(cookie: 'session', jwt: 'mail-token', email: 'me@noemt.dev');
      var called = false;
      final client = MockClient((req) async {
        called = true;
        expect(req.method, 'POST');
        expect(req.url.toString(), 'https://media.noemt.dev/app/api/logout');
        expect(req.headers['Cookie'], 'noemt_sso=session');
        expect(req.headers['X-SSO-Cookie'], 'session');
        expect((await store.read()).cookie, 'session');
        if (serverUnavailable) throw http.ClientException('Offline');
        return http.Response('{}', 200);
      });
      final auth = MailAuthClient(httpClient: client, store: store);
      await auth.load();

      await auth.logout();

      expect(called, isTrue);
      expect(auth.authHeaders(), isEmpty);
      expect(await store.read(), (cookie: null, jwt: null, email: null));
    });
  }

  test('MailboxFolder & MailMessage parsing', () {
    final folder = MailboxFolder.fromJson({'name': 'Inbox', 'path': 'INBOX', 'unseen': 3, 'total': 42});
    expect(folder.unseen, 3);

    final msg = MailMessage.fromJson({
      'uid': 105,
      'subject': 'Invoice PDF',
      'from': {'name': 'Billing', 'address': 'billing@example.com'},
      'flags': ['\\Flagged'],
      'attachments': [
        {'filename': 'invoice.pdf', 'contentType': 'application/pdf', 'size': 10240}
      ],
    });
    expect(msg.from, 'Billing <billing@example.com>');
    expect(msg.seen, isFalse);
    expect(msg.flagged, isTrue);
    expect(msg.attachments.single.filename, 'invoice.pdf');
  });

  test('MailApi sends flag updates cleanly', () async {
    Map<String, dynamic>? sent;
    final mockClient = MockClient((req) async {
      if (req.method == 'PUT' && req.url.path == '/api/mail/INBOX/105/flags') {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true}), 200);
      }
      return http.Response(jsonEncode([]), 200);
    });
    final store = MemoryTokenStore();
    await store.write(jwt: 'jwt123', email: 'me@noemt.dev');
    final auth = MailAuthClient(httpClient: mockClient, store: store);
    await auth.load();
    final api = MailApi(auth: auth, httpClient: mockClient);

    await api.setFlags('INBOX', 105, seen: true, flagged: true);
    expect(sent, {'seen': true, 'flagged': true});
  });

  testWidgets('MailHomeScreen adapts between Phone NavigationBar and Tablet split-pane NavigationRail', (tester) async {
    final mockClient = MockClient((req) async => http.Response(jsonEncode([]), 200));
    final auth = MailAuthClient(httpClient: mockClient, store: MemoryTokenStore());
    final api = MailApi(auth: auth, httpClient: mockClient);
    const session = MailSession(authenticated: true, email: 'me@noemt.dev');

    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(MaterialApp(
      home: MailHomeScreen(api: api, auth: auth, session: session, onSignedOut: () {}, enablePolling: false),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Select a message to read'), findsOneWidget);
  });
}
