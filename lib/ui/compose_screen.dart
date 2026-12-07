import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';

import '../api/mail_api.dart';
import '../models/mail_models.dart';
import '../l10n.dart';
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
  bool _sending = false, _sent = false;
  String? _error;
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
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(tr('discardTitle')),
                content: Text(tr('discardBody')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(tr('keepEditing')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(tr('discard')),
                  ),
                ],
              ),
            ) ==
            true;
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
      showSnack(
        context,
        tr(result.sentCopySaved ? 'messageSent' : 'sentCopyWarning'),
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _sent,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('newMessage')),
        actions: [
          IconButton(
            tooltip: tr('addAttachment'),
            onPressed: _sending ? null : _pick,
            icon: const Icon(Icons.attach_file),
          ),
          TextButton(
            onPressed: _sending ? null : _send,
            child: Text(tr(_sending ? 'sending' : 'send')),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _sending,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.fromAccount != null)
              ListTile(
                title: Text(tr('from')),
                subtitle: Text(widget.fromAccount!),
              ),
            for (final entry in [
              (_to, 'to'),
              (_cc, 'cc'),
              (_bcc, 'bcc'),
              (_subject, 'subject'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: entry.$1,
                  keyboardType: entry.$2 == 'subject'
                      ? TextInputType.text
                      : TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: tr(entry.$2),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            TextField(
              controller: _body,
              minLines: 8,
              maxLines: null,
              decoration: InputDecoration(
                labelText: tr('message'),
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            for (final a in _attachments)
              ListTile(
                leading: const Icon(Icons.attach_file),
                title: Text(a.filename),
                subtitle: Text(formatBytes(a.size)),
                trailing: IconButton(
                  tooltip: tr('removeAttachment', {'name': a.filename}),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _attachments.remove(a)),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
