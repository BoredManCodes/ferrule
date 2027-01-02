import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/ai/ai_repository.dart';
import '../../features/ai/html_text.dart';
import '../../features/files/file_actions.dart';
import '../api/providers.dart';
import '../usage/usage.dart';

/// Rewrites what's in [controller] with ITFlow's Reword: as it is, in one of
/// the server's tones, or in another language.
///
/// Renders nothing without a web login, or when the server says AI is off.
class AiRewordButton extends ConsumerStatefulWidget {
  final TextEditingController controller;

  /// Uses the server's model for ticket replies.
  final bool ticketReply;

  /// True while it waits, so the form can hold off saving.
  final ValueChanged<bool>? onBusy;

  const AiRewordButton({
    super.key,
    required this.controller,
    this.ticketReply = false,
    this.onBusy,
  });

  @override
  ConsumerState<AiRewordButton> createState() => _AiRewordButtonState();
}

class _AiRewordButtonState extends ConsumerState<AiRewordButton> {
  bool _busy = false;

  void _setBusy(bool on) {
    if (!mounted) return;
    setState(() => _busy = on);
    widget.onBusy?.call(on);
  }

  Future<void> _run(String tone, {String language = ''}) async {
    final input = widget.controller.text;
    if (input.trim().isEmpty) {
      showMessage(context, 'Nothing to reword');
      return;
    }
    final web = ref.read(itflowWebClientProvider);
    if (web == null) return;
    _setBusy(true);
    try {
      var out = await web.rewordText(input,
          tone: tone, language: language, ticket: widget.ticketReply);
      // It answers in HTML for some tones, which a plain text box would show
      // as tags.
      if (!looksLikeHtml(input) && looksLikeHtml(out)) out = htmlToText(out);
      Usage.action(UsageAction.aiReword);
      if (!mounted) return;
      if (widget.controller.text != input) {
        showMessage(context, 'You changed the text, so it was left alone');
        return;
      }
      widget.controller.value = TextEditingValue(
        text: out,
        selection: TextSelection.collapsed(offset: out.length),
      );
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Text reworded'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (mounted) widget.controller.text = input;
          },
        ),
      ));
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      _setBusy(false);
    }
  }

  Future<void> _translate(List<String> languages) async {
    final language = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Translate into'),
        children: [
          for (final l in languages)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, l),
              child: Text(l),
            ),
        ],
      ),
    );
    if (language != null && mounted) {
      await _run('translate', language: language);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasWeb = ref.watch(itflowWebClientProvider) != null;
    final config =
        ref.watch(aiEditorConfigProvider).value ?? const AiEditorConfig();
    if (!hasWeb || !(widget.ticketReply ? config.rewordTicket : config.reword)) {
      return const SizedBox.shrink();
    }
    final tones = {
      for (final e in config.tones.entries)
        if (e.key != 'translate' || config.languages.isNotEmpty) e.key: e.value,
    };
    return MenuAnchor(
      menuChildren: [
        for (final e in tones.entries)
          MenuItemButton(
            onPressed: () => e.key == 'translate'
                ? _translate(config.languages)
                : _run(e.key),
            child: Text(e.value),
          ),
      ],
      builder: (_, menu, _) => TextButton.icon(
        onPressed: _busy
            ? null
            : tones.isEmpty
                ? () => _run('reword')
                : () => menu.isOpen ? menu.close() : menu.open(),
        icon: _busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.auto_awesome, size: 16),
        label: const Text('AI reword'),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
      ),
    );
  }
}
