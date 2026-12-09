import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';

import '../api/mail_api.dart';
import '../models/mail_models.dart';
import '../l10n.dart';
import '../theme.dart';
import 'common.dart';

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    required this.api,
    this.initialTo = '',
    this.initialSubject = '',
    this.initialBody = '',
    this.inReplyTo,
    this.references,
    this.fromAccount,
  });
  final MailApi api;
  final String initialTo, initialSubject, initialBody;
  final String? inReplyTo, references, fromAccount;
  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final _to = TextEditingController(text: widget.initialTo);
  late final _subject = TextEditingController(text: widget.initialSubject);
  late final _body = TextEditingController(text: widget.initialBody);
  final _cc = TextEditingController(), _bcc = TextEditingController();
  final List<OutgoingAttachment> _attachments = [];
  bool _showCc = false;
  final _bodyFocus = FocusNode();
  bool _sending = false, _sent = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Replies and forwards start in the body, above the quote.
    if (widget.initialTo.isNotEmpty || widget.initialBody.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _body.selection = const TextSelection.collapsed(offset: 0);
        if (widget.initialTo.isNotEmpty) _bodyFocus.requestFocus();
      });
    }
  }

  bool get _dirty =>
      _to.text != widget.initialTo ||
      _subject.text != widget.initialSubject ||
      _body.text != widget.initialBody ||
      _cc.text.isNotEmpty ||
      _bcc.text.isNotEmpty ||
      _attachments.isNotEmpty;
  Future<void> _leave() async {
    if (_sending) return;
    final discard =
        !_dirty ||
        await confirmDialog(
          context,
          title: tr('discardTitle'),
          message: tr('discardBody'),
          confirmLabel: tr('discard'),
          cancelLabel: tr('keepEditing'),
          destructive: true,
          icon: Icons.delete_sweep_outlined,
        );
    if (discard && mounted) {
      setState(() => _sent = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  Future<void> _pick() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: true,
      );
      if (!mounted || result == null) return;
      final added = result.files
          .map(
            (f) => OutgoingAttachment(
              filename: f.name,
              size: f.size,
              bytes: f.bytes,
              path: f.path,
            ),
          )
          .toList();
      if (_attachments.length + added.length > 25 ||
          [..._attachments, ...added].fold<int>(0, (n, a) => n + a.size) >
              kMaxAttachmentBytes) {
        setState(() => _error = tr('errAttachmentsTooLarge'));
        return;
      }
      HapticFeedback.selectionClick();
      setState(() {
        _attachments.addAll(added);
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = tr('errPickFile'));
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    if (_to.text.trim().isEmpty || _subject.text.trim().isEmpty) {
      HapticFeedback.heavyImpact();
      setState(
        () => _error = tr(
          _to.text.trim().isEmpty ? 'errToRequired' : 'errSubjectRequired',
        ),
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        OutgoingMail(
          to: _to.text,
          cc: _cc.text,
          bcc: _bcc.text,
          subject: _subject.text,
          text: _body.text,
          fromAccount: widget.fromAccount,
          inReplyTo: widget.inReplyTo,
          references: widget.references,
          attachments: _attachments,
        ),
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      showSnack(
        context,
        tr(result.sentCopySaved ? 'messageSent' : 'sentCopyWarning'),
        icon: result.sentCopySaved ? Icons.send : Icons.warning_amber,
      );
      setState(() => _sent = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context, true);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = tr('errSend', {'error': errorText(e)}));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_to, _cc, _bcc, _subject, _body]) {
      c.dispose();
    }
    _bodyFocus.dispose();
    super.dispose();
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    bool email = true,
    bool autofocus = false,
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 64),
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: autofocus,
                keyboardType: email
                    ? TextInputType.emailAddress
                    : TextInputType.text,
                textCapitalization: email
                    ? TextCapitalization.none
                    : TextCapitalization.sentences,
                autocorrect: !email,
                textInputAction: TextInputAction.next,
                autofillHints: email ? const [AutofillHints.email] : null,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: Space.lg,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final totalSize = _attachments.fold<int>(0, (n, a) => n + a.size);
    return PopScope(
      canPop: _sent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          backgroundColor: scheme.surface,
          title: Text(tr('newMessage')),
          actions: [
            IconButton(
              tooltip: tr('addAttachment'),
              onPressed: _sending ? null : _pick,
              icon: const Icon(Icons.attach_file_rounded),
            ),
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  minimumSize: const Size(48, 40),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: _sending ? null : _send,
                icon: _sending
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onSurface.withValues(alpha: .6),
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(tr(_sending ? 'sending' : 'send')),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: AbsorbPointer(
            absorbing: _sending,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              padding: const EdgeInsets.only(bottom: Space.xxl),
              children: [
                AnimatedSize(
                  duration: Motion.medium,
                  alignment: Alignment.topCenter,
                  child: _error == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Space.lg,
                            Space.sm,
                            Space.lg,
                            Space.sm,
                          ),
                          child: FormErrorCard(message: _error!),
                        ),
                ),
                if (widget.fromAccount != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.lg,
                      vertical: Space.sm + 2,
                    ),
                    child: Row(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 64),
                          child: Text(
                            tr('from'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(
                              Space.xs,
                              Space.xs,
                              Space.md,
                              Space.xs,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(Radii.pill),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SenderAvatar(
                                  label: widget.fromAccount!,
                                  radius: 12,
                                ),
                                const SizedBox(width: Space.sm),
                                Flexible(
                                  child: Text(
                                    widget.fromAccount!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(indent: Space.lg, endIndent: Space.lg),
                ],
                _field(
                  label: tr('to'),
                  controller: _to,
                  autofocus: widget.initialTo.isEmpty,
                  trailing: _showCc
                      ? null
                      : TextButton(
                          onPressed: () => setState(() => _showCc = true),
                          child: Text(tr('ccBccShort')),
                        ),
                ),
                const Divider(indent: Space.lg, endIndent: Space.lg),
                if (_showCc || _cc.text.isNotEmpty || _bcc.text.isNotEmpty) ...[
                  _field(label: tr('cc'), controller: _cc),
                  const Divider(indent: Space.lg, endIndent: Space.lg),
                  _field(label: tr('bcc'), controller: _bcc),
                  const Divider(indent: Space.lg, endIndent: Space.lg),
                ],
                _field(
                  label: tr('subject'),
                  controller: _subject,
                  email: false,
                ),
                const Divider(indent: Space.lg, endIndent: Space.lg),
                if (_attachments.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      Space.md,
                      Space.lg,
                      0,
                    ),
                    child: Eyebrow(
                      '${tr('attachments')} · ${_attachments.length} · ${formatBytes(totalSize)}',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      Space.sm,
                      Space.lg,
                      Space.sm,
                    ),
                    child: Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.sm,
                      children: [
                        for (final a in _attachments)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 280),
                            child: InputChip(
                              avatar: Icon(
                                attachmentIcon('', a.filename),
                                size: 18,
                              ),
                              label: Text(
                                '${a.filename} · ${formatBytes(a.size)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              deleteButtonTooltipMessage: tr(
                                'removeAttachment',
                                {'name': a.filename},
                              ),
                              onDeleted: () {
                                HapticFeedback.selectionClick();
                                setState(() => _attachments.remove(a));
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(indent: Space.lg, endIndent: Space.lg),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  child: TextField(
                    controller: _body,
                    focusNode: _bodyFocus,
                    minLines: 12,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    textCapitalization: TextCapitalization.sentences,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
                    decoration: InputDecoration(
                      hintText: tr('composeBodyHint'),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: Space.lg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
