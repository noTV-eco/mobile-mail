import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/mail_auth.dart';
import '../l10n.dart';
import '../theme.dart';
import 'common.dart';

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
  final _passwordFocus = FocusNode();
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
          HapticFeedback.mediumImpact();
          TextInput.finishAutofillContext();
          widget.onSignedIn(session);
        case MailLoginNeeds2fa():
          setState(() => _two = true);
        case MailLoginError(:final message, :final restart):
          HapticFeedback.heavyImpact();
          setState(() {
            _error = message;
            if (restart) _two = false;
          });
      }
    } catch (_) {
      HapticFeedback.heavyImpact();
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
    _passwordFocus.dispose();
    super.dispose();
  }

  void _cancel2fa() {
    widget.auth.cancel2fa();
    setState(() {
      _two = false;
      _error = null;
      _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final form = Column(
      key: ValueKey(_two),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(_two ? 'twoFactorTitle' : 'signInTitle'),
          style: theme.textTheme.headlineMedium,
        ),
        const SizedBox(height: Space.sm),
        Text(
          tr(_two ? 'twoFactorSubtitle' : 'signInSubtitle'),
          style: theme.textTheme.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Space.xl),
        if (!_two) ...[
          TextField(
            controller: _email,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            onSubmitted: (_) => _passwordFocus.requestFocus(),
            decoration: InputDecoration(labelText: tr('email')),
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _password,
            focusNode: _passwordFocus,
            enabled: !_busy,
            obscureText: _hide,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: tr('password'),
              suffixIcon: IconButton(
                tooltip: tr(_hide ? 'showPassword' : 'hidePassword'),
                onPressed: () => setState(() => _hide = !_hide),
                icon: Icon(
                  _hide
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ] else
          TextField(
            controller: _code,
            enabled: !_busy,
            autofocus: true,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.oneTimeCode],
            style: theme.textTheme.titleLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: InputDecoration(labelText: tr('twoFactorCode')),
            onSubmitted: (_) => _submit(),
          ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.standard,
          alignment: Alignment.topCenter,
          child: _error == null
              ? const SizedBox(width: double.infinity, height: Space.xl)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.lg),
                  child: FormErrorCard(message: _error!),
                ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(64, 52)),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onSurface.withValues(alpha: .6),
                    semanticsLabel: tr('loading'),
                  ),
                )
              : Text(tr(_two ? 'verify' : 'signIn')),
        ),
        if (_two) ...[
          const SizedBox(height: Space.sm),
          TextButton(
            onPressed: _busy ? null : _cancel2fa,
            child: Text(tr('useOtherAccount')),
          ),
        ],
      ],
    );
    final body = Center(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          Space.margin,
          Space.xl,
          Space.margin,
          Space.xl,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const AppLogo(size: 36),
                    const SizedBox(width: Space.md),
                    Flexible(
                      child: Text(
                        tr('appTitle'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.xxl + Space.sm),
                AnimatedSwitcher(duration: Motion.medium, child: form),
              ],
            ),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_two,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _cancel2fa();
      },
      child: Scaffold(body: SafeArea(child: body)),
    );
  }
}
