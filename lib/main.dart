import 'package:material_ui/material_ui.dart';

import 'api/mail_api.dart';
import 'auth/mail_auth.dart';
import 'services/mail_notifications.dart';
import 'theme.dart';
import 'ui/login_screen.dart';
import 'ui/mail_home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MailNotifications.instance.init();
  runApp(const NoemtMailApp());
}

class NoemtMailApp extends StatefulWidget {
  const NoemtMailApp({super.key, this.auth});
  final MailAuthClient? auth;

  @override
  State<NoemtMailApp> createState() => _NoemtMailAppState();
}

class _NoemtMailAppState extends State<NoemtMailApp> {
  late final MailAuthClient _auth = widget.auth ?? MailAuthClient();
  late final MailApi _api = MailApi(auth: _auth);
  MailSession? _session;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final s = await _auth.checkSession();
      if (mounted) {
        setState(() {
          _session = s.authenticated ? s : null;
          _checking = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'noemt Mail',
      theme: NoemtTheme.light(),
      darkTheme: NoemtTheme.dark(),
      themeMode: ThemeMode.system,
      home: _checking
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (_session == null
              ? MailLoginScreen(auth: _auth, onSignedIn: (s) => setState(() => _session = s))
              : MailHomeScreen(
                  api: _api,
                  auth: _auth,
                  session: _session!,
                  onSignedOut: () => setState(() => _session = null),
                )),
    );
  }
}
