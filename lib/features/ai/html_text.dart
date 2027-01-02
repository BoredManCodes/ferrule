import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Whether [text] has HTML tags in it. `a < b` and `<someone@example.com>`
/// don't count.
bool looksLikeHtml(String text) => RegExp(
      r'</?(p|br|div|span|ul|ol|li|a|b|i|u|strong|em|h[1-6]|table|tr|td|blockquote|pre|code|img|hr)\b[^>]*>',
      caseSensitive: false,
    ).hasMatch(text);

/// What was typed in a plain text box, as the HTML ITFlow keeps replies in.
/// Sent as it is, ITFlow would show it all on one line.
String typedToHtml(String text) {
  if (looksLikeHtml(text)) return text;
  return text
      .replaceAll('\r\n', '\n')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('\n', '<br>\n');
}

class _Lines {
  final _b = StringBuffer();
  bool atLineStart = true;

  void write(String s) {
    if (s.isEmpty) return;
    _b.write(s);
    atLineStart = s.endsWith('\n');
  }

  @override
  String toString() => _b.toString();
}

const _blocks = {
  'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', //
  'blockquote', 'pre', 'table', 'ul', 'ol',
};

/// [html] as plain text, for a text box or the clipboard: paragraphs apart,
/// lists with a dash or number, links with their address.
String htmlToText(String html) {
  final out = _Lines();
  void walk(dom.Node node, {bool pre = false, int depth = 0}) {
    if (node is dom.Text) {
      final text = pre ? node.text : node.text.replaceAll(RegExp(r'\s+'), ' ');
      out.write(!pre && out.atLineStart ? text.trimLeft() : text);
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName;
    if (tag == 'script' || tag == 'style') return;
    if (tag == 'br') {
      out.write('\n');
      return;
    }
    void children({bool? inPre, int? inDepth}) {
      for (final c in node.nodes) {
        walk(c, pre: inPre ?? pre, depth: inDepth ?? depth);
      }
    }

    if (tag == 'li') {
      final parent = node.parent;
      final number = parent?.localName == 'ol'
          ? '${parent!.children.indexOf(node) + 1}. '
          : '- ';
      out.write('\n${'  ' * (depth > 0 ? depth - 1 : 0)}$number');
      // A paragraph in a list item would leave its dash on a line of its own.
      for (final c in node.nodes) {
        if (c is dom.Element && c.localName == 'p') {
          for (final inner in c.nodes) {
            walk(inner, pre: pre, depth: depth);
          }
        } else {
          walk(c, pre: pre, depth: depth);
        }
      }
      return;
    }
    if (tag == 'tr') {
      out.write('\n');
      for (final (i, c) in node.children.indexed) {
        if (i > 0) out.write(' | ');
        walk(c, depth: depth);
      }
      return;
    }
    if (tag == 'a') {
      final href = node.attributes['href'] ?? '';
      children();
      final said = node.text.trim();
      if (RegExp(r'^https?:').hasMatch(href) && said != href) {
        out.write(' ($href)');
      }
      return;
    }
    if (_blocks.contains(tag)) {
      final nested = (tag == 'ul' || tag == 'ol') && depth > 0;
      if (!nested) out.write('\n\n');
      children(
        inPre: pre || tag == 'pre',
        inDepth: tag == 'ul' || tag == 'ol' ? depth + 1 : depth,
      );
      if (!nested) out.write('\n\n');
      return;
    }
    children();
  }

  for (final n in html_parser.parseFragment(html).nodes) {
    walk(n);
  }
  return out
      .toString()
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
