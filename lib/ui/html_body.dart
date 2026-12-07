import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../l10n.dart';
import 'common.dart';

/// Removes active content from email HTML (same rules as the web reader's sanitizer).
String sanitizeEmailHtml(String raw) {
  final doc = html_parser.parse(raw);
  for (final el in doc.querySelectorAll(
    'script, object, embed, applet, iframe, frame, frameset, form, base, meta, link',
  )) {
    el.remove();
  }
  for (final el in doc.querySelectorAll('*')) {
    final remove = <Object>[];
    el.attributes.forEach((name, value) {
      final n = name.toString().toLowerCase();
      final v = value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
      final dangerousUrl =
          v.startsWith('javascript:') ||
          v.startsWith('vbscript:') ||
          v.startsWith('data:text/html');
      if (n.startsWith('on') || n == 'formaction') {
        remove.add(name);
      } else if (const [
            'href',
            'src',
            'action',
            'xlink:href',
            'background',
          ].contains(n) &&
          dangerousUrl) {
        remove.add(name);
      }
    });
    for (final k in remove) {
      el.attributes.remove(k);
    }
  }
  final styles =
      doc.head?.querySelectorAll('style').map((s) => s.outerHtml).join() ?? '';
  return '$styles${doc.body?.innerHtml ?? ''}';
}

/// Whether the HTML loads images from the network (hidden until the user allows them).
bool hasRemoteImages(String html) =>
    RegExp(
      r'''(src|background)\s*=\s*["']?\s*https?:''',
      caseSensitive: false,
    ).hasMatch(html) ||
    RegExp(
      r'url\(\s*["'
      ']?https?:',
      caseSensitive: false,
    ).hasMatch(html);

/// Wraps sanitized HTML in a document with a CSP: no scripts, no remote loads
/// except images when allowed, links open outside.
String emailDocument(String sanitizedHtml, {bool allowRemoteImages = false}) {
  final csp =
      "default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; "
      "img-src data: cid:${allowRemoteImages ? ' https: http:' : ''}; font-src data:; base-uri 'none'; form-action 'none'";
  return '<!DOCTYPE html><html><head><meta charset="utf-8">'
      '<meta http-equiv="Content-Security-Policy" content="$csp">'
      '<meta name="referrer" content="no-referrer">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<meta name="color-scheme" content="light"><style>'
      'html,body{margin:0;padding:0;background:#fff;color:#1f1f1f}'
      'body{padding:16px;font:15px/1.55 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;word-break:break-word;overflow-wrap:anywhere}'
      'img{max-width:100%!important;height:auto!important}'
      'table,tbody,tr,td,th,div,center{max-width:100%!important;min-width:0!important;box-sizing:border-box!important}'
      'table[width],td[width]{width:auto!important}'
      'a{color:#0b57d0}pre{white-space:pre-wrap}'
      'blockquote{margin:8px 0;padding-left:12px;border-left:3px solid #dadce0;color:#5f6368}'
      '</style></head><body>$sanitizedHtml</body></html>';
}

/// Text rendition of an HTML body (used for quoting and where no WebView exists).
String htmlToPlainText(String html) {
  final doc = html_parser.parse(html);
  doc.querySelectorAll('script, style, head').forEach((e) => e.remove());
  final buf = StringBuffer();
  void walk(dom.Node n) {
    if (n is dom.Text) {
      buf.write(n.text.replaceAll(RegExp(r'\s+'), ' '));
      return;
    }
    if (n is dom.Element) {
      final tag = n.localName;
      if (tag == 'br') {
        buf.write('\n');
        return;
      }
      final block = const {
        'p',
        'div',
        'tr',
        'li',
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
        'blockquote',
        'table',
        'ul',
        'ol',
        'pre',
      }.contains(tag);
      if (block) buf.write('\n');
      if (tag == 'li') buf.write('• ');
      for (final c in n.nodes) {
        walk(c);
      }
      if (tag == 'a') {
        final href = n.attributes['href'] ?? '';
        if (href.startsWith('http') && !n.text.contains(href)) {
          buf.write(' <$href>');
        }
      }
      if (block) buf.write('\n');
      return;
    }
    for (final c in n.nodes) {
      walk(c);
    }
  }

  walk(doc.body ?? doc.documentElement ?? doc);
  return buf
      .toString()
      .split('\n')
      .map((l) => l.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// Renders an HTML email in a locked-down WebView (JavaScript off, links open in the
/// browser, `mailto:` opens our composer). Falls back to text where no WebView exists.
class HtmlMailBody extends StatefulWidget {
  const HtmlMailBody({super.key, required this.html, this.onMailto});

  final String html;
  final void Function(String address)? onMailto;

  static bool get webViewAvailable => WebViewPlatform.instance != null;

  @override
  State<HtmlMailBody> createState() => _HtmlMailBodyState();
}

class _HtmlMailBodyState extends State<HtmlMailBody> {
  WebViewController? _controller;
  bool _allowImages = false;
  late final String _sanitized = sanitizeEmailHtml(widget.html);
  late final bool _remoteImages = hasRemoteImages(_sanitized);

  @override
  void initState() {
    super.initState();
    if (HtmlMailBody.webViewAvailable) {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.disabled)
        ..setBackgroundColor(Colors.white)
        ..setNavigationDelegate(
          NavigationDelegate(onNavigationRequest: _onNavigation),
        );
      _load();
    }
  }

  void _load() => _controller?.loadHtmlString(
    emailDocument(_sanitized, allowRemoteImages: _allowImages),
  );

  Future<NavigationDecision> _onNavigation(NavigationRequest req) async {
    final uri = Uri.tryParse(req.url);
    if (uri == null || uri.scheme == 'about' || uri.scheme == 'data') {
      return NavigationDecision.navigate;
    }
    if (uri.scheme == 'mailto' && widget.onMailto != null) {
      widget.onMailto!(uri.path);
      return NavigationDecision.prevent;
    }
    if (const ['http', 'https', 'mailto', 'tel'].contains(uri.scheme)) {
      final ok = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      ).catchError((_) => false);
      if (!ok && mounted) showSnack(context, tr('errOpenLink'));
    }
    return NavigationDecision.prevent;
  }

  @override
  Widget build(BuildContext context) {
    final banner = _remoteImages && !_allowImages
        ? Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  const Icon(Icons.image_not_supported_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('imagesBlocked'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _allowImages = true);
                      _load();
                    },
                    child: Text(tr('showImages')),
                  ),
                ],
              ),
            ),
          )
        : null;
    final controller = _controller;
    final body = controller != null
        ? WebViewWidget(controller: controller)
        : SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SelectableText(htmlToPlainText(widget.html)),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?banner,
        Expanded(child: body),
      ],
    );
  }
}
