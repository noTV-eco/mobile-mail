import 'package:material_ui/material_ui.dart';

import '../auth/mail_auth.dart';

class MailLoginScreen extends StatefulWidget {
  const MailLoginScreen({super.key, required this.auth, required this.onSignedIn});

  final MailAuthClient auth;
  final void Function(MailSession session) onSignedIn;

  @override
  State<MailLoginScreen> createState() => _MailLoginScreenState();
}

class _MailLoginScreenState extends State<MailLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _totp = TextEditingController();
  bool _useDirectMail = false;
  bool _needs2fa = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = _needs2fa
          ? await widget.auth.verify2fa(_totp.text)
          : (_useDirectMail
              ? await widget.auth.loginMailCredentials(_email.text, _password.text)
              : await widget.auth.loginSso(_email.text, _password.text));
      switch (res) {
        case MailLoginSuccess(:final session):
          widget.onSignedIn(session);
        case MailLoginNeeds2fa():
          setState(() => _needs2fa = true);
        case MailLoginError(:final message):
          setState(() => _error = message);
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            margin: const EdgeInsets.all(20),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('noemt Mail', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(_useDirectMail ? 'Direct mailbox login (webmail.noemt.dev)' : 'Noemt Account SSO (account.noemt.dev)', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 16),
                  if (!_needs2fa) ...[
                    TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                      onSubmitted: (_) => _submit(),
                    ),
                  ] else ...[
                    TextField(
                      controller: _totp,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '2FA Code', border: OutlineInputBorder()),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _submit, child: Text(_needs2fa ? 'Verify 2FA' : 'Sign In')),
                  TextButton(
                    onPressed: () => setState(() {
                      _useDirectMail = !_useDirectMail;
                      _needs2fa = false;
                    }),
                    child: Text(_useDirectMail ? 'Use Noemt SSO instead' : 'Sign in with mailbox password instead'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
