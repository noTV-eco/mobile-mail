import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_mail/api/mail_api.dart';
import 'package:noemt_mail/auth/mail_auth.dart';
import 'package:noemt_mail/l10n.dart';
import 'package:noemt_mail/models/mail_models.dart';
import 'package:noemt_mail/theme.dart';
import 'package:noemt_mail/ui/calendar_view.dart';
import 'package:noemt_mail/ui/common.dart';
import 'package:noemt_mail/ui/compose_screen.dart';
import 'package:noemt_mail/ui/toolbar.dart';
import 'package:noemt_mail/ui/html_body.dart';
import 'package:noemt_mail/ui/login_screen.dart';
import 'package:noemt_mail/ui/mail_home.dart';
import 'package:noemt_mail/ui/message_tile.dart';

/// Fake mail backend: INBOX with [count] messages and an Archive folder.
class FakeBackend {
  FakeBackend({this.count = 3, this.unreadEmpty = false});
  final int count;
  final bool unreadEmpty;
  final requests = <http.Request>[];

  late final client = MockClient((req) async {
    requests.add(req);
    final path = req.url.path;
    if (path.endsWith('/mail/boxes')) {
      return http.Response(
        jsonEncode({
          'boxes': [
            {'path': 'INBOX', 'name': 'INBOX'},
            {'path': 'Archive', 'name': 'Archive', 'specialUse': r'\Archive'},
            {'path': 'Trash', 'name': 'Trash', 'specialUse': r'\Trash'},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/mailboxes')) {
      return http.Response('{"mailboxes":[]}', 200);
    }
    if (req.method == 'GET' && path.endsWith('/mail/INBOX')) {
      final unread = req.url.queryParameters['unread'] == '1';
      final n = unread && unreadEmpty ? 0 : count;
      return http.Response(
        jsonEncode({
          'messages': [
            for (var i = 1; i <= n; i++)
              {
                'uid': i,
                'subject':
                    'Subject number $i with a really long title that must be truncated nicely',
                'from': [
                  {
                    'name': 'Sender with an extraordinarily long name $i',
                    'address': 's$i@example.com',
                  },
                ],
                'preview': 'Preview text $i ' * 10,
                'date': DateTime.now().toIso8601String(),
                'flags': i == 1 ? [r'\Flagged'] : [r'\Seen'],
                'hasAttachments': i == 2,
              },
          ],
          'total': n,
        }),
        200,
      );
    }
    return http.Response('{}', 200);
  });

  Iterable<http.Request> get deletes =>
      requests.where((r) => r.method == 'DELETE');
  Iterable<http.Request> get moves =>
      requests.where((r) => r.method == 'PUT' && r.url.path.endsWith('/move'));
}

Future<void> pumpHome(
  WidgetTester tester,
  FakeBackend backend, {
  Size size = const Size(420, 820),
  double textScale = 1,
  ThemeData? theme,
}) async {
  final auth = MailAuthClient(store: MemoryTokenStore());
  final api = MailApi(auth: auth, httpClient: backend.client);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? NoemtTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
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
}

void main() {
  setUp(() => L10n.setLanguage('en'));

  testWidgets('Swipe to trash removes the row and Undo restores it', (
    tester,
  ) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend);
    expect(find.byType(MessageTile), findsNWidgets(3));

    await tester.drag(
      find.textContaining('Subject number 3'),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Subject number 3'), findsNothing);
    expect(find.text('Moved to Trash'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Subject number 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(backend.deletes, isEmpty);
  });

  testWidgets('Swipe to trash commits after the undo window', (tester) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend);
    await tester.drag(
      find.textContaining('Subject number 2'),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    expect(backend.deletes, isEmpty);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(backend.deletes.single.url.path, endsWith('/INBOX/2'));
  });

  testWidgets('Swipe right archives into the archive folder', (tester) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend);
    await tester.drag(
      find.textContaining('Subject number 1'),
      const Offset(400, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Archived'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(jsonDecode(backend.moves.single.body), {'destination': 'Archive'});
  });

  testWidgets('Wide tablets show a persistent folder pane', (tester) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend, size: const Size(1280, 800));
    expect(tester.takeException(), isNull);
    expect(find.byType(SectionSwitch), findsOneWidget);
    expect(find.byTooltip('Show folders'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Archive'), findsOneWidget);
    expect(find.text('Select a message to read'), findsOneWidget);
  });

  testWidgets('Empty unread filter offers to show all mail', (tester) async {
    final backend = FakeBackend(unreadEmpty: true);
    await pumpHome(tester, backend);
    await tester.tap(find.byTooltip('Unread only'));
    await tester.pumpAndSettle();
    expect(find.text('No unread messages'), findsOneWidget);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Subject number 1'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('No overflow at 320 dp and 2x text (dark: $dark)', (
      tester,
    ) async {
      final backend = FakeBackend();
      await pumpHome(
        tester,
        backend,
        size: const Size(320, 640),
        textScale: 2,
        theme: dark ? NoemtTheme.dark() : NoemtTheme.light(),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Account'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Sign-in screen fits 320 dp at 2x text and validates input', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoemtTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: MailLoginScreen(
          auth: MailAuthClient(store: MemoryTokenStore()),
          onSignedIn: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Enter your email address and password.'), findsOneWidget);
  });

  testWidgets('Composer reveals Cc/Bcc on demand', (tester) async {
    final api = MailApi(
      auth: MailAuthClient(store: MemoryTokenStore()),
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: NoemtTheme.light(),
        home: ComposeScreen(api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bcc'), findsNothing);
    await tester.tap(find.text('Cc/Bcc'));
    await tester.pumpAndSettle();
    expect(find.text('Bcc'), findsOneWidget);
  });

  testWidgets('List dates: time today, Yesterday, weekday, then dates', (
    tester,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final now = DateTime(2026, 12, 8, 15);
    expect(dayDistance(DateTime(2026, 12, 8, 1), now), DayDistance.today);
    expect(dayDistance(DateTime(2026, 12, 7, 23), now), DayDistance.yesterday);
    expect(dayDistance(DateTime(2026, 12, 3), now), DayDistance.thisWeek);
    expect(dayDistance(DateTime(2026, 1, 3), now), DayDistance.thisYear);
    expect(dayDistance(DateTime(2025, 12, 31), now), DayDistance.older);
    expect(
      formatListDate(ctx, DateTime(2026, 12, 7, 9), now: now),
      'Yesterday',
    );
    expect(formatListDate(ctx, DateTime(2026, 12, 4), now: now), 'Fri');
    L10n.setLanguage('de');
    expect(formatListDate(ctx, DateTime(2026, 12, 7, 9), now: now), 'Gestern');
  });

  test('Calendar helpers group by day and parse colours', () {
    final events = [
      CalendarEventItem(id: '1', title: 'A', start: DateTime(2026, 12, 8, 9)),
      CalendarEventItem(id: '2', title: 'B', start: DateTime(2026, 12, 8, 14)),
      CalendarEventItem(id: '3', title: 'C', start: DateTime(2026, 12, 9, 9)),
      const CalendarEventItem(id: '4', title: 'No date'),
    ];
    final groups = groupEventsByDay(events);
    expect(groups.length, 2);
    expect(groups.first.$2.map((e) => e.id), ['1', '2']);
    expect(parseEventColor('#f00'), const Color(0xFFFF0000));
    expect(parseEventColor('#3366cc'), const Color(0xFF3366CC));
    expect(parseEventColor('blue'), isNull);
  });

  test('Attachment icons follow MIME type and file extension', () {
    expect(
      attachmentIcon('application/pdf', 'x'),
      Icons.picture_as_pdf_outlined,
    );
    expect(attachmentIcon('', 'photo.JPG'), Icons.image_outlined);
    expect(attachmentIcon('', 'sheet.xlsx'), Icons.table_chart_outlined);
    expect(attachmentIcon('', 'blob'), Icons.insert_drive_file_outlined);
  });

  test('Plain bodies split quoted lines into their own blocks', () {
    final blocks = PlainMailBody.blocks(
      'Hello\n\nThanks!\n\n> On Monday you wrote:\n> Hi\n\nBye',
    );
    expect(blocks, [
      (false, 'Hello\n\nThanks!'),
      (true, 'On Monday you wrote:\nHi'),
      (false, 'Bye'),
    ]);
  });

  testWidgets('Message list is grouped by day; the toolbar carries compose', (
    tester,
  ) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend);
    expect(find.text('Today'), findsOneWidget);
    expect(find.byType(MailToolbar), findsOneWidget);
    expect(find.byTooltip('Compose'), findsOneWidget);
    expect(find.text('3 messages'), findsOneWidget);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('New event'), findsOneWidget);
    expect(find.byTooltip('Compose'), findsNothing);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('Search opens from the toolbar and Cancel closes it', (
    tester,
  ) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Inbox'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Inbox'), findsOneWidget);
  });

  testWidgets('Unread rows carry the margin marker, read rows do not', (
    tester,
  ) async {
    final backend = FakeBackend();
    await pumpHome(tester, backend);
    final scales = tester
        .widgetList<AnimatedScale>(
          find.descendant(
            of: find.byType(MessageTile),
            matching: find.byType(AnimatedScale),
          ),
        )
        .map((w) => w.scale)
        .toList();
    // Message 1 is unread, 2 and 3 have been read.
    expect(scales, [1.0, 0.0, 0.0]);
  });

  test('Every tr() key used in lib/ exists in English and German', () {
    final used = <String>{};
    final literal = RegExp(r"\btr\(\s*'(\w+)'");
    final ternary = RegExp(
      r"\btr\(\s*[\w.!]+\s*(?:==\s*\w+\s*)?\?\s*'(\w+)'\s*:\s*'(\w+)'",
    );
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      used.addAll(literal.allMatches(src).map((m) => m.group(1)!));
      for (final m in ternary.allMatches(src)) {
        used.addAll([m.group(1)!, m.group(2)!]);
      }
    }
    expect(used, isNotEmpty);
    expect(used.difference(kStringsEn.keys.toSet()), isEmpty);
    expect(used.difference(kStringsDe.keys.toSet()), isEmpty);
  });
}
