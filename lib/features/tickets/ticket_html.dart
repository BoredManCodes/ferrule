import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../files/ticket_attachments.dart';
import '../files/ticket_files.dart';

/// Taller emails are cut off here, with a button for the rest. Android can't
/// draw a web view of any height inside a list.
const _maxInlineHeight = 640.0;

const _pictureScheme = 'ferrule-picture';

/// True for text laid out like an email. flutter_html drops tables and most
/// styling, so these need a web view.
bool needsWebView(String html) => RegExp(
      r'<(table|style|center)\b|<[^>]+\b(bgcolor\s*=|style\s*=[^>]*\bbackground)',
      caseSensitive: false,
    ).hasMatch(html);

/// [html] as a page for the web view. Nothing in it can run a script, send a
/// form or load a frame. Pictures behind the agent login lose their address
/// and get a `data-ferrule-picture` id to be filled in later.
String emailDocument(String html) {
  final doc = html_parser.parse(html);
  doc
      .querySelectorAll(
          'script, meta, base, link, title, iframe, frame, object, embed')
      .forEach((e) => e.remove());
  for (final a in doc.querySelectorAll('[target]')) {
    a.attributes.remove('target');
  }
  for (final img in doc.querySelectorAll('img')) {
    final id = ticketPictureId(img.attributes['src']);
    if (id == null) continue;
    img.attributes.remove('src');
    img.attributes['data-ferrule-picture'] = '$id';
    final link = dom.Element.tag('a')
      ..attributes['href'] = '$_pictureScheme:$id';
    img.replaceWith(link);
    link.append(img);
  }
  return '''
<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: http: data:; font-src https: data:; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
<style>
html { color-scheme: light; background: #fff; }
body { margin: 0; padding: 12px; font: 15px/1.5 sans-serif; color: #1c1b1f; overflow-wrap: break-word; }
img { max-width: 100%; height: auto; }
pre { white-space: pre-wrap; }
#ferrule-mail { display: flow-root; }
</style>
${doc.head?.innerHtml ?? ''}</head><body><div id="ferrule-mail">${doc.body?.innerHtml ?? ''}</div></body></html>''';
}

/// Shrinks an email that is wider than the screen and reports its height and
/// how far it shrank.
/// It runs from the app, so the page's own ban on scripts doesn't stop it.
const _fitScript = '''
(function () {
  const root = document.documentElement;
  const mail = document.getElementById('ferrule-mail');
  if (!mail || window.ferruleFit) return;
  let zoom = 1;
  const report = () =>
      FerruleSize.postMessage(root.getBoundingClientRect().height + ' ' + zoom);
  window.ferruleFit = () => {
    mail.style.zoom = zoom = 1;
    if (mail.scrollWidth > mail.clientWidth + 1) {
      mail.style.zoom = zoom = mail.clientWidth / mail.scrollWidth;
    }
    report();
  };
  let width = window.innerWidth;
  window.addEventListener('resize', () => {
    if (window.innerWidth === width) return;
    width = window.innerWidth;
    window.ferruleFit();
  });
  document.addEventListener('load', window.ferruleFit, true);
  new ResizeObserver(report).observe(root);
  window.ferruleFit();
})();
''';

void _openLink(String? url) {
  final uri = Uri.tryParse(url ?? '');
  if (uri == null ||
      !const {'http', 'https', 'mailto', 'tel'}.contains(uri.scheme)) {
    return;
  }
  launchUrl(uri);
}

/// The text of a ticket or reply. Emails show as they do on the website.
class TicketHtml extends StatelessWidget {
  final String html;
  final EdgeInsets padding;

  /// What it is, for the button that opens all of it.
  final String what;
  const TicketHtml({
    super.key,
    required this.html,
    required this.padding,
    this.what = 'email',
  });

  @override
  Widget build(BuildContext context) {
    // There is no web view on Windows or in tests.
    if (WebViewPlatform.instance != null && needsWebView(html)) {
      return _InlineEmail(html: html, what: what);
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Html(
        data: html,
        extensions: [ticketPictures()],
        style: {
          'body': Style(
            margin: Margins.zero,
            padding: HtmlPaddings.zero,
            color: scheme.onSurface,
          ),
          'a': Style(
            color: scheme.primary,
            textDecoration: TextDecoration.underline,
          ),
          'p': Style(margin: Margins.only(bottom: 8)),
          'pre': Style(
            backgroundColor: scheme.surfaceContainerHighest,
            padding: HtmlPaddings.all(8),
            fontFamily: 'monospace',
          ),
          'code': Style(
            backgroundColor: scheme.surfaceContainerHighest,
            fontFamily: 'monospace',
          ),
        },
        onLinkTap: (url, _, _) => _openLink(url),
      ),
    );
  }
}

class _InlineEmail extends StatefulWidget {
  final String html;
  final String what;
  const _InlineEmail({required this.html, required this.what});

  @override
  State<_InlineEmail> createState() => _InlineEmailState();
}

class _InlineEmailState extends State<_InlineEmail>
    with AutomaticKeepAliveClientMixin {
  double? _height;
  double _zoom = 1;

  // Scrolling away and back would otherwise reload it and jump the list.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final height = _height;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: math.min(height ?? 160, _maxInlineHeight),
          child: _EmailView(
            html: widget.html,
            onSize: (height, zoom) {
              if (height == _height && zoom == _zoom) return;
              setState(() {
                _height = height;
                _zoom = zoom;
              });
            },
          ),
        ),
        if (height != null && (height > _maxInlineHeight || _zoom < 0.8))
          TextButton.icon(
            icon: const Icon(Icons.open_in_full, size: 18),
            label: Text('Show full ${widget.what}'),
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => Scaffold(
                  appBar: AppBar(
                      title: Text(widget.what[0].toUpperCase() +
                          widget.what.substring(1))),
                  body: SafeArea(
                      top: false,
                      child: _EmailView(html: widget.html, zoom: true)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _EmailView extends ConsumerStatefulWidget {
  final String html;
  final bool zoom;
  final void Function(double height, double zoom)? onSize;
  const _EmailView({required this.html, this.zoom = false, this.onSize});

  @override
  ConsumerState<_EmailView> createState() => _EmailViewState();
}

class _EmailViewState extends ConsumerState<_EmailView> {
  final _web = WebViewController();
  final _pictures = <int, ProviderSubscription<AsyncValue<Uint8List>>>{};
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    // Only for _fitScript. The page's own policy blocks scripts in the email.
    await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _web.setBackgroundColor(Colors.white);
    await _web.enableZoom(widget.zoom);
    await _web.addJavaScriptChannel('FerruleSize', onMessageReceived: (m) {
      final [h, zoom] = m.message.split(' ').map(double.parse).toList();
      if (mounted && h > 0) widget.onSize?.call(h.ceilToDouble(), zoom);
    });
    await _web.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: _navigate,
      onPageFinished: (_) => _loaded(),
    ));
    await _load();
  }

  Future<void> _load() async {
    final html = widget.html;
    // Emails can carry megabytes of inline pictures.
    final page = await compute(emailDocument, html);
    if (mounted && html == widget.html) await _web.loadHtmlString(page);
  }

  @override
  void didUpdateWidget(_EmailView old) {
    super.didUpdateWidget(old);
    if (old.html != widget.html) _load();
  }

  NavigationDecision _navigate(NavigationRequest request) {
    final url = request.url;
    // The email itself, and links within it.
    if (url.startsWith('about:') || !request.isMainFrame) {
      return NavigationDecision.navigate;
    }
    final uri = Uri.tryParse(url);
    final picture =
        uri?.scheme == _pictureScheme ? int.tryParse(uri!.path) : null;
    if (picture != null) {
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            TicketPictureScreen(id: picture, name: 'picture-$picture.png'),
      ));
    } else {
      _openLink(url);
    }
    return NavigationDecision.prevent;
  }

  Future<void> _loaded() async {
    if (!mounted) return;
    await _web.runJavaScript(_fitScript);
    if (!mounted) return;
    setState(() => _ready = true);
    for (final s in _pictures.values) {
      s.close();
    }
    _pictures.clear();
    final ids = RegExp(r'<img\b[^>]*>', caseSensitive: false)
        .allMatches(widget.html)
        .map((m) => ticketPictureId(m[0]!.replaceAll('&amp;', '&')))
        .nonNulls
        .toSet();
    for (final id in ids) {
      _pictures[id] = ref.listenManual(
        ticketPictureProvider((id: id, thumb: false)),
        (_, next) => next.whenData((bytes) => _showPicture(id, bytes)),
        fireImmediately: true,
      );
    }
  }

  void _showPicture(int id, Uint8List bytes) {
    final src = jsonEncode('data:image/png;base64,${base64Encode(bytes)}');
    _web.runJavaScript(
        "document.querySelectorAll('[data-ferrule-picture=\"$id\"]')"
        '.forEach((i) => { i.src = $src; });');
  }

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned.fill(child: WebViewWidget(controller: _web)),
          if (!_ready)
            const Positioned(
                left: 0, right: 0, top: 0, child: LinearProgressIndicator()),
        ],
      );
}
