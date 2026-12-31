import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'feedback.dart';
import 'screenshot_editor.dart';

class FeedbackScreen extends ConsumerStatefulWidget {
  final String page;

  /// The page as it looked when Feedback was tapped. Null on the vault.
  final ui.Image? shot;

  const FeedbackScreen({super.key, required this.page, this.shot});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _formKey = GlobalKey<FormState>();
  final _message = TextEditingController();
  final _contact = TextEditingController();
  FeedbackKind? _kind;
  FeedbackContact _contactKind = FeedbackContact.none;
  ui.Image? _picture;
  List<Stroke> _strokes = [];
  bool _busy = false;

  @override
  void dispose() {
    _message.dispose();
    _contact.dispose();
    super.dispose();
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _choosePhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (file == null) return;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final image = (await codec.getNextFrame()).image;
      if (!mounted) return;
      setState(() {
        _picture = image;
        _strokes = [];
      });
    } catch (_) {
      if (mounted) _say('Couldn\'t open that picture');
    }
  }

  Future<void> _draw() async {
    final strokes = await Navigator.of(context).push(
      MaterialPageRoute<List<Stroke>>(
        builder: (_) => ScreenshotEditor(image: _picture!, strokes: _strokes),
      ),
    );
    if (strokes != null && mounted) setState(() => _strokes = strokes);
  }

  Future<bool> _ask(String title, String text, String yes, String no) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(no),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _send() async {
    if (!_formKey.currentState!.validate()) return;
    final picture = _picture;
    if (picture != null &&
        !await _ask(
          'Checked the screenshot?',
          'It goes to Ferrule\'s developer. Make sure no client names, '
              'passwords or other private details are showing.',
          'Send it',
          'Go back',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    String? error;
    try {
      final Uint8List? png = picture == null
          ? null
          : await flatten(picture, _strokes);
      error = picture != null && png == null
          ? 'The screenshot is too big. Remove it and try again.'
          : await ref.read(feedbackSenderProvider)(
              FeedbackItem(
                kind: _kind!,
                message: _message.text.trim(),
                page: widget.page,
                contactKind: _contactKind,
                contact: _contact.text.trim(),
                screenshot: png,
              ),
            );
    } catch (_) {
      error = 'Couldn\'t send the feedback';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(error ?? 'Feedback sent. Thank you');
    if (error == null) Navigator.pop(context);
  }

  Widget _screenshot(BuildContext context) {
    final picture = _picture;
    if (picture == null) {
      return Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          if (widget.shot != null)
            OutlinedButton.icon(
              onPressed: () => setState(() => _picture = widget.shot),
              icon: const Icon(Icons.screenshot_outlined),
              label: const Text('Attach this page'),
            ),
          OutlinedButton.icon(
            onPressed: _choosePhoto,
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose a picture'),
          ),
        ],
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber, color: scheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Screenshots can show sensitive information, such as client '
                  'names, contact details and prices. Check it before you '
                  'send, and use Draw, then Cover, to black out anything '
                  'private.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: MarkedScreenshot(image: picture, strokes: _strokes),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          children: [
            FilledButton.tonalIcon(
              onPressed: _draw,
              icon: const Icon(Icons.draw_outlined),
              label: const Text('Draw'),
            ),
            TextButton(
              onPressed: () => setState(() {
                _picture = null;
                _strokes = [];
              }),
              child: const Text('Remove'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_busy && _message.text.trim().isEmpty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _busy) return;
        final navigator = Navigator.of(context);
        if (await _ask(
          'Discard this feedback?',
          'It hasn\'t been sent.',
          'Discard',
          'Keep writing',
        )) {
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Send feedback')),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Form(
                  key: _formKey,
                  // Not a ListView, which drops fields scrolled out of view,
                  // and they would skip their checks.
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: (box.maxHeight - 32).clamp(
                          0,
                          double.infinity,
                        ),
                      ),
                      child: IntrinsicHeight(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('What is it about?', style: theme.titleSmall),
                            const SizedBox(height: 8),
                            FormField<FeedbackKind>(
                              validator: (_) => _kind == null
                                  ? 'Pick what it\'s about'
                                  : null,
                              builder: (field) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      for (final k in FeedbackKind.values)
                                        ChoiceChip(
                                          avatar: Icon(k.icon),
                                          label: Text(k.label),
                                          selected: _kind == k,
                                          showCheckmark: false,
                                          onSelected: (_) =>
                                              setState(() => _kind = k),
                                        ),
                                    ],
                                  ),
                                  if (field.hasError)
                                    Text(
                                      field.errorText!,
                                      style: theme.bodySmall?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            // Takes whatever height the rest leaves.
                            Expanded(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 160,
                                ),
                                child: TextFormField(
                                  controller: _message,
                                  expands: true,
                                  minLines: null,
                                  maxLines: null,
                                  textAlignVertical: TextAlignVertical.top,
                                  maxLength: 5000,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  onChanged: (_) => setState(() {}),
                                  validator: (v) => (v ?? '').trim().isEmpty
                                      ? 'Write what you want to say'
                                      : null,
                                  decoration: const InputDecoration(
                                    labelText: 'Your feedback',
                                    alignLabelWithHint: true,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Screenshot, optional',
                              style: theme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            _screenshot(context),
                            const SizedBox(height: 24),
                            Text(
                              'Can we reply to you?',
                              style: theme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final (kind, label) in const [
                                  (FeedbackContact.none, 'No need'),
                                  (FeedbackContact.forum, 'ITFlow forum'),
                                  (FeedbackContact.email, 'Email'),
                                ])
                                  ChoiceChip(
                                    label: Text(label),
                                    selected: _contactKind == kind,
                                    onSelected: (_) => setState(() {
                                      _contactKind = kind;
                                      _contact.clear();
                                    }),
                                  ),
                              ],
                            ),
                            if (_contactKind != FeedbackContact.none)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: TextFormField(
                                  key: ValueKey(_contactKind),
                                  controller: _contact,
                                  autocorrect: false,
                                  maxLength: 200,
                                  keyboardType:
                                      _contactKind == FeedbackContact.email
                                      ? TextInputType.emailAddress
                                      : TextInputType.text,
                                  decoration: InputDecoration(
                                    counterText: '',
                                    labelText:
                                        _contactKind == FeedbackContact.email
                                        ? 'Email address'
                                        : 'Forum username',
                                  ),
                                  validator: (v) {
                                    final s = (v ?? '').trim();
                                    if (s.isEmpty) return 'Required';
                                    if (_contactKind == FeedbackContact.email &&
                                        !RegExp(
                                          r'^\S+@\S+\.\S+$',
                                        ).hasMatch(s)) {
                                      return 'Not an email address';
                                    }
                                    return null;
                                  },
                                ),
                              ),
                            const SizedBox(height: 24),
                            Text(
                              'Goes to Ferrule\'s developer, not to ITFlow. Sent with '
                              'it: the kind of page you were on (${widget.page}), the '
                              'app version and the platform.',
                              style: theme.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _busy ? null : _send,
                              icon: _busy
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.send_outlined),
                              label: Text(_busy ? 'Sending…' : 'Send'),
                            ),
                          ],
                        ),
                      ),
                    ),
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
