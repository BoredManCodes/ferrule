import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets.dart';
import '../../core/widgets/markdown_editor.dart';
import '../files/file_actions.dart';
import '../readonly/readonly_screens.dart' show invalidateModuleList;
import '../tickets/ticket_html.dart';
import 'ai_repository.dart';

String writeUpNote(WriteUp w, {required String check}) => [
      'Written by AI from the ticket.',
      if (w.removed == 1) '1 password or key was left out.',
      if (w.removed > 1) '${w.removed} passwords or keys were left out.',
      check,
    ].join(' ');

class WriteUpNote extends StatelessWidget {
  final String text;
  const WriteUpNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      );
}

class WritingUp extends StatelessWidget {
  final bool fromTicket;
  const WritingUp({super.key, this.fromTicket = true});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            if (fromTicket) ...[
              const SizedBox(height: 16),
              const Text('AI is writing it up from the ticket…'),
            ],
          ],
        ),
      );
}

Future<bool> confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('What you wrote here will be lost.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep editing')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Leave')),
        ],
      ),
    ) ??
    false;

/// A ticket written up by AI as a document for its client, to check and save.
class TicketDocumentScreen extends ConsumerStatefulWidget {
  final int ticketId;
  const TicketDocumentScreen({super.key, required this.ticketId});

  @override
  ConsumerState<TicketDocumentScreen> createState() =>
      _TicketDocumentScreenState();
}

class _TicketDocumentScreenState extends ConsumerState<TicketDocumentScreen> {
  final _name = TextEditingController();
  final _summary = TextEditingController();
  final _body = TextEditingController();
  WriteUp? _draft;
  ({int clientId, int assetId})? _place;
  Object? _loadError;
  String? _error;
  bool _busy = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _summary.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final ai = ref.read(aiRepositoryProvider);
      if (ai == null) {
        throw StateError('This needs agent email + password in Settings.');
      }
      // First, so a ticket with nowhere to keep it doesn't cost an AI answer.
      final place = await ai.documentPlace(widget.ticketId);
      final w = await ai.ticketDocument(widget.ticketId);
      if (!mounted) return;
      _name.text = w.title;
      _summary.text = w.description;
      _body.text = w.markdown ?? '';
      setState(() {
        _place = place;
        _draft = w;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'It needs a name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(aiRepositoryProvider)!.saveDocument(
            clientId: _place!.clientId,
            assetId: _place!.assetId,
            fromTicketId: widget.ticketId,
            name: name,
            description: _summary.text.trim(),
            markdown: _draft!.markdown == null ? null : _body.text,
            html: _draft!.html,
          );
      if (!mounted) return;
      invalidateModuleList(ref, 'documents');
      showMessage(context, "Saved in the client's documents");
      _leave();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _leave() {
    setState(() => _done = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return PopScope(
      canPop: draft == null || _done,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _busy) return;
        if (await confirmDiscard(context) && mounted) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('New Document')),
        body: _loadError != null
            ? ErrorView(error: errorText(_loadError!), onRetry: _load)
            : draft == null
                ? const WritingUp()
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      WriteUpNote(writeUpNote(draft,
                          check: 'Check it before you save it.')),
                      TextField(
                        controller: _name,
                        maxLength: 200,
                        decoration: const InputDecoration(labelText: 'Name'),
                      ),
                      TextField(
                        controller: _summary,
                        maxLength: 250,
                        decoration:
                            const InputDecoration(labelText: 'Summary'),
                      ),
                      const SizedBox(height: 12),
                      if (draft.markdown != null)
                        MarkdownEditor(controller: _body, enabled: !_busy)
                      else
                        TicketHtml(
                            html: draft.html,
                            padding: EdgeInsets.zero,
                            what: 'document'),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(_error!,
                              style: TextStyle(
                                  color:
                                      Theme.of(context).colorScheme.error)),
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: Text(_busy ? 'Saving…' : 'Save document'),
                      ),
                    ],
                  ),
      ),
    );
  }
}
