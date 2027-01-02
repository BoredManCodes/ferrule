import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

/// A text box for Markdown with a formatting bar and a preview.
class MarkdownEditor extends StatefulWidget {
  final TextEditingController controller;
  final bool enabled;
  const MarkdownEditor(
      {super.key, required this.controller, this.enabled = true});

  @override
  State<MarkdownEditor> createState() => _MarkdownEditorState();
}

class _MarkdownEditorState extends State<MarkdownEditor> {
  final _focus = FocusNode();
  bool _preview = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _apply(TextEditingValue Function(TextEditingValue) change) {
    widget.controller.value = change(widget.controller.value);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String label,
            TextEditingValue Function(TextEditingValue) change) =>
        IconButton(
          tooltip: label,
          icon: Icon(icon, size: 20),
          onPressed: widget.enabled ? () => _apply(change) : null,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
                value: false,
                icon: Icon(Icons.edit_outlined),
                label: Text('Write')),
            ButtonSegment(
                value: true,
                icon: Icon(Icons.visibility_outlined),
                label: Text('Preview')),
          ],
          selected: {_preview},
          onSelectionChanged: (v) {
            _focus.unfocus();
            setState(() => _preview = v.first);
          },
        ),
        const SizedBox(height: 8),
        if (_preview)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: widget.controller.text.trim().isEmpty
                  ? const Text('Nothing written yet')
                  : MarkdownBody(
                      data: widget.controller.text,
                      selectable: true,
                      onTapLink: (_, href, _) {
                        final uri = Uri.tryParse(href ?? '');
                        if (uri != null &&
                            const {'http', 'https', 'mailto'}
                                .contains(uri.scheme)) {
                          launchUrl(uri);
                        }
                      },
                      // Pictures need the login; the saved article shows them.
                      sizedImageBuilder: (c) => Text(
                          '[picture${(c.alt ?? '').isEmpty ? '' : ': ${c.alt}'}]'),
                    ),
            ),
          )
        else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              button(Icons.title, 'Heading', (v) => prefixLines(v, '## ')),
              button(Icons.format_bold, 'Bold', (v) => wrapPicked(v, '**')),
              button(Icons.format_italic, 'Italic', (v) => wrapPicked(v, '_')),
              button(Icons.format_list_bulleted, 'Bulleted list',
                  (v) => prefixLines(v, '- ')),
              button(Icons.format_list_numbered, 'Numbered list',
                  (v) => prefixLines(v, '1. ', numbered: true)),
              button(Icons.checklist, 'Checklist',
                  (v) => prefixLines(v, '- [ ] ')),
              button(Icons.link, 'Link', insertLink),
              button(Icons.code, 'Code', (v) => wrapPicked(v, '`')),
              button(Icons.format_quote, 'Quote', (v) => prefixLines(v, '> ')),
            ]),
          ),
          TextField(
            controller: widget.controller,
            focusNode: _focus,
            enabled: widget.enabled,
            minLines: 12,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Content, in Markdown',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ],
    );
  }
}

TextSelection _picked(TextEditingValue v) => v.selection.isValid
    ? v.selection
    : TextSelection.collapsed(offset: v.text.length);

/// Puts [mark] either side of what's picked, or takes it off again. With
/// nothing picked the cursor lands between the marks.
TextEditingValue wrapPicked(TextEditingValue v, String mark) {
  final s = _picked(v);
  final inside = s.textInside(v.text);
  final before = s.textBefore(v.text);
  final after = s.textAfter(v.text);
  if (inside.isNotEmpty && before.endsWith(mark) && after.startsWith(mark)) {
    return TextEditingValue(
      text: before.substring(0, before.length - mark.length) +
          inside +
          after.substring(mark.length),
      selection: TextSelection(
          baseOffset: s.start - mark.length,
          extentOffset: s.end - mark.length),
    );
  }
  return TextEditingValue(
    text: '$before$mark$inside$mark$after',
    selection: TextSelection(
        baseOffset: s.start + mark.length, extentOffset: s.end + mark.length),
  );
}

/// Starts every picked line with [prefix], or takes it off if they all have it.
TextEditingValue prefixLines(TextEditingValue v, String prefix,
    {bool numbered = false}) {
  final s = _picked(v);
  final start = s.start == 0 ? 0 : v.text.lastIndexOf('\n', s.start - 1) + 1;
  var end = v.text.indexOf('\n', s.end);
  if (end < 0) end = v.text.length;
  final lines = v.text.substring(start, end).split('\n');
  final number = RegExp(r'^\d+\. ');
  bool has(String l) => numbered ? number.hasMatch(l) : l.startsWith(prefix);
  final off = lines.every(has);
  final changed = [
    for (final (i, l) in lines.indexed)
      if (off)
        numbered ? l.replaceFirst(number, '') : l.substring(prefix.length)
      else if (has(l))
        l
      else
        '${numbered ? '${i + 1}. ' : prefix}$l',
  ].join('\n');
  return TextEditingValue(
    text: v.text.replaceRange(start, end, changed),
    selection: TextSelection.collapsed(offset: start + changed.length),
  );
}

/// A link around what's picked, with its address ready to type over.
TextEditingValue insertLink(TextEditingValue v) {
  final s = _picked(v);
  final inside = s.textInside(v.text);
  final words = inside.isEmpty ? 'words' : inside;
  const address = 'https://';
  final at = s.start + words.length + 3;
  return TextEditingValue(
    text: '${s.textBefore(v.text)}[$words]($address)${s.textAfter(v.text)}',
    selection: TextSelection.collapsed(offset: at + address.length),
  );
}
