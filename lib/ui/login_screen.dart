import 'package:material_ui/material_ui.dart';

import '../auth/mail_auth.dart';
import '../l10n.dart';

class MailLoginScreen extends StatefulWidget {
  const MailLoginScreen({
    super.key,
    required this.auth,
    required this.onSignedIn,
  });
  final MailAuthClient auth;
  final void Function(MailSession) onSignedIn;
  @override
  State<MailLoginScreen> createState() => _MailLoginScreenState();
}

class _MailLoginScreenState extends State<MailLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _two = false, _busy = false, _hide = true;
  String? _error;
  Future<void> _submit() async {
    if (_busy) return;
    if (_two
        ? _code.text.trim().isEmpty
        : (_email.text.trim().isEmpty || _password.text.isEmpty)) {
      setState(
        () => _error = tr(_two ? 'errCodeRequired' : 'errEmailPassword'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = _two
          ? await widget.auth.verify2fa(_code.text)
          : await widget.auth.loginSso(_email.text, _password.text);
      if (!mounted) return;
      switch (result) {
        case MailLoginSuccess(:final session):
          widget.onSignedIn(session);
        case MailLoginNeeds2fa():
          setState(() => _two = true);
        case MailLoginError(:final message, :final restart):
          setState(() {
            _error = message;
            if (restart) _two = false;
          });
      }
    } catch (_) {
      if (mounted) setState(() => _error = tr('errNetwork'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.mark_email_read_outlined, size: 56),
                  const SizedBox(height: 20),
                  Text(
                    tr(_two ? 'twoFactorTitle' : 'signInTitle'),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(tr(_two ? 'twoFactorSubtitle' : 'signInSubtitle')),
                  const SizedBox(height: 24),
                  if (!_two) ...[
                    TextField(
                      controller: _email,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username],
                      decoration: InputDecoration(labelText: tr('email')),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      enabled: !_busy,
                      obscureText: _hide,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: tr('password'),
                        suffixIcon: IconButton(
                          tooltip: tr(_hide ? 'showPassword' : 'hidePassword'),
                          onPressed: () => setState(() => _hide = !_hide),
                          icon: Icon(
                            _hide ? Icons.visibility : Icons.visibility_off,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    TextField(
                      controller: _code,
                      enabled: !_busy,
                      autofocus: true,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      decoration: InputDecoration(
                        labelText: tr('twoFactorCode'),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      tr(_busy ? 'loading' : (_two ? 'verify' : 'signIn')),
                    ),
                  ),
                  if (_two)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () {
                              widget.auth.cancel2fa();
                              setState(() {
                                _two = false;
                                _error = null;
                                _code.clear();
                              });
                            },
                      child: Text(tr('useOtherAccount')),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
