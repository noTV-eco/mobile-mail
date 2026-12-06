import 'package:material_ui/material_ui.dart';

import '../api/mail_api.dart';

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({super.key, required this.api, this.initialTo = '', this.initialSubject = ''});

  final MailApi api;
  final String initialTo;
  final String initialSubject;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final _to = TextEditingController(text: widget.initialTo);
  final _cc = TextEditingController();
  late final _subject = TextEditingController(text: widget.initialSubject);
  final _body = TextEditingController();
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.api.send(to: _to.text, cc: _cc.text, subject: _subject.text, text: _body.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _to.dispose();
    _cc.dispose();
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compose'),
        actions: [
          FilledButton.icon(
            onPressed: _sending ? null : _send,
            icon: const Icon(Icons.send),
            label: const Text('Send'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _to, decoration: const InputDecoration(labelText: 'To', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _cc, decoration: const InputDecoration(labelText: 'Cc', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _subject, decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(
            controller: _body,
            minLines: 8,
            maxLines: 20,
            decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true, border: OutlineInputBorder()),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
