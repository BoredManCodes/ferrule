import 'package:ferrule/features/tickets/ticket_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

void main() {
  test('emails with a layout go to the web view', () {
    expect(needsWebView('<table><tr><td>Hi</td></tr></table>'), isTrue);
    expect(needsWebView('<STYLE>p { color: red }</STYLE><p>Hi</p>'), isTrue);
    expect(needsWebView('<div style="color:#fff;background:#000">Hi</div>'),
        isTrue);
    expect(needsWebView('<td bgcolor="#000000">Hi</td>'), isTrue);
  });

  test('plain replies stay as themed text', () {
    expect(needsWebView('<p>Fixed the <b>printer</b>.</p><br>'), isFalse);
    expect(needsWebView('<p>Put the background on the table</p>'), isFalse);
    expect(needsWebView('<p style="margin:0">Hi</p>'), isFalse);
  });

  test('keeps the layout and styles of an email', () {
    final doc = html_parser.parse(emailDocument(
        '<i>Email from: Bob</i><div><style>.a { color: red }</style>'
        '<table class="a" bgcolor="#060a14"><tr><td>Hello</td></tr></table></div>'));
    final table = doc.querySelector('#ferrule-mail table')!;
    expect(table.attributes['bgcolor'], '#060a14');
    expect(table.text, 'Hello');
    expect(doc.querySelector('#ferrule-mail style')!.text, contains('.a {'));
  });

  test('takes out anything that runs, redirects or loads a page', () {
    final page = emailDocument(
        '<script>bad()</script><meta http-equiv="refresh" content="0;url=https://x.test">'
        '<base href="https://x.test"><iframe src="https://x.test"></iframe>'
        '<a href="https://ok.test" target="_blank">ok</a>');
    expect(page, isNot(contains('x.test')));
    expect(page, isNot(contains('bad()')));
    expect(page, isNot(contains('target=')));
    expect(page, contains('https://ok.test'));
    expect(page, contains("default-src 'none'"));
  });

  test('pictures behind the login are left for the app to fill in', () {
    final doc = html_parser.parse(emailDocument(
        '<img src="/agent/ticket_attachment.php?attachment_id=9&amp;action=view">'
        '<img src="https://ok.test/logo.png">'));
    final img = doc.querySelector('[data-ferrule-picture="9"]')!;
    expect(img.attributes.containsKey('src'), isFalse);
    expect(img.parent!.attributes['href'], 'ferrule-picture:9');
    expect(doc.querySelectorAll('img').last.attributes['src'],
        'https://ok.test/logo.png');
  });
}
