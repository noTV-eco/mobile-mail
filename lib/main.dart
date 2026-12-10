import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

import 'l10n.dart';
import 'api/mail_api.dart';
import 'auth/mail_auth.dart';
import 'services/mail_notifications.dart';
import 'theme.dart';
import 'ui/common.dart';
import 'ui/login_screen.dart';
import 'ui/mail_home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw behind the status and navigation bars; screens use SafeArea.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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
  late final AccountThemeController _theme = AccountThemeController(
    headers: () => ssoCookieHeaders(_auth.cookie),
    fallbackSeed: NoemtTheme.accentSeed,
    onLanguage: L10n.setLanguage,
    onSignedOut: _check,
  );
  MailSession? _session;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _theme.start();
    _check();
  }

  @override
  void dispose() {
    _theme.dispose();
    super.dispose();
  }

  void _syncTheme() => _session == null ? _theme.disconnect() : _theme.connect();

  Future<void> _check() async {
    try {
      final s = await _auth.checkSession();
      if (mounted) {
        setState(() {
          _session = s.authenticated ? s : null;
          L10n.setLanguage(s.language ?? L10n.deviceLanguage());
          _checking = false;
        });
        _syncTheme();
      }
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AccountThemeBuilder(
      controller: _theme,
      builder: (context, _, _, mode) => ValueListenableBuilder<String>(
      valueListenable: L10n.language,
      builder: (context, _, _) => MaterialApp(
        locale: L10n.locale,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        title: tr('appTitle'),
        debugShowCheckedModeBanner: false,
        theme: NoemtTheme.light(_theme.effective),
        darkTheme: NoemtTheme.dark(_theme.effective),
        themeMode: mode,
        builder: (context, child) => AnnotatedRegion(
          value: NoemtTheme.overlayStyle(Theme.of(context).brightness),
          child: M3eScale.wrap(context, child),
        ),
        home: AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: _checking
              ? const SplashView(key: ValueKey('splash'))
              : (_session == null
                    ? MailLoginScreen(
                        key: const ValueKey('login'),
                        auth: _auth,
                        onSignedIn: (s) {
                          setState(() {
                            L10n.setLanguage(s.language ?? L10n.deviceLanguage());
                            _session = s;
                          });
                          _syncTheme();
                        },
                      )
                    : MailHomeScreen(
                        key: ValueKey('home:${_session!.email}'),
                        api: _api,
                        auth: _auth,
                        session: _session!,
                        onSignedOut: () {
                          setState(() => _session = null);
                          _syncTheme();
                        },
                      )),
        ),
      ),
      ),
    );
  }
}
