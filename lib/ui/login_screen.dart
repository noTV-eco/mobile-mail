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
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium,
        ),
        const SizedBox(height: Space.sm),
        Text(
          tr(_two ? 'twoFactorSubtitle' : 'signInSubtitle'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Space.xl + Space.sm),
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
            decoration: InputDecoration(
              labelText: tr('email'),
              prefixIcon: const Icon(Icons.alternate_email),
            ),
          ),
          const SizedBox(height: Space.lg),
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
              prefixIcon: const Icon(Icons.lock_outline),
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
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(letterSpacing: 4),
            decoration: InputDecoration(
              labelText: tr('twoFactorCode'),
              prefixIcon: const Icon(Icons.verified_user_outlined),
            ),
            onSubmitted: (_) => _submit(),
          ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _error == null
              ? const SizedBox(width: double.infinity, height: Space.xl)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.lg),
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.all(Space.md),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(Radii.md),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 20,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Text(
                              _error!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: AnimatedSwitcher(
            duration: Motion.fast,
            child: _busy
                ? SizedBox(
                    key: const ValueKey('busy'),
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: scheme.onSurface.withValues(alpha: .6),
                      semanticsLabel: tr('loading'),
                    ),
                  )
                : Text(
                    tr(_two ? 'verify' : 'signIn'),
                    key: ValueKey(_two),
                  ),
          ),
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
    return PopScope(
      canPop: !_two,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _cancel2fa();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(
                horizontal: Space.xl,
                vertical: Space.xxl,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Center(child: AppLogo(size: 88)),
                      const SizedBox(height: Space.xl),
                      AnimatedSwitcher(
                        duration: Motion.medium,
                        transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, .04),
                              end: Offset.zero,
                            ).animate(a),
                            child: child,
                          ),
                        ),
                        child: form,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
