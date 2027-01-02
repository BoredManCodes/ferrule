import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets.dart';
import '../../core/widgets/ai_reword_button.dart';
import '../../core/widgets/markdown_editor.dart';
import '../ai/ai_repository.dart';
import '../ai/write_up.dart';
import '../clients/client_repository.dart';
import '../files/file_actions.dart';
import '../tickets/ticket_repository.dart';
import 'kb_repository.dart';
import 'kb_screens.dart';

/// Writes a new article, changes article [id], or starts one from a ticket.
class KbFormScreen extends ConsumerStatefulWidget {
  final int? id;
  final int? ticketId;
  const KbFormScreen({super.key, this.id, this.ticketId});

  @override
  ConsumerState<KbFormScreen> createState() => _KbFormScreenState();
}

class _KbFormScreenState extends ConsumerState<KbFormScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _summary = TextEditingController();
  final _body = TextEditingController();

  bool _loading = true;
  Object? _loadError;
  String? _note; // what the AI did
  String? _bodyProblem; // why the text can't be edited
  String? _error;
  bool _busy = false;
  bool _rewording = false;
  bool _saved = false;
  bool _wasRich = false;
  String _bodyBefore = '';
  String _before = '';

  int _category = 0;
  int _review = 12;
  bool _published = true;
  String _visibility = 'agents';
  bool _allClients = false;
  List<int> _clientTags = [];
  List<int> _clients = [];
  List<int> _tags = [];

  /// Everything on the form, to tell whether there's anything to lose.
  String get _state => [
        _title.text, _summary.text, _body.text, _category, _review, //
        _published, _visibility, _allClients, _clientTags, _clients, _tags,
      ].join('\u0000');

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _summary, _body]) {
      c.addListener(_typed);
    }
    _load();
  }

  void _typed() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _summary.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      if (widget.id case final id?) {
        final a = await ref.read(kbArticleProvider(id).future);
        if (a == null) throw StateError('That article no longer exists.');
        final text = await loadKbText(a, ref);
        if (!mounted) return;
        _title.text = a.title;
        _summary.text = a.summary;
        _body.text = text.markdown ?? '';
        _bodyProblem = text.problem;
        _wasRich = a.markdown == null && a.html.trim().isNotEmpty;
        _category = a.categoryId;
        _review = a.reviewMonths;
        _published = a.published;
        _visibility = a.visibility;
        _allClients = a.allClients;
        _clientTags = [...a.clientTagIds];
        _clients = [...a.clientIds];
        _tags = [for (final t in a.tags) t.id];
      } else if (widget.ticketId case final ticket?) {
        // A draft until someone has read it through for client details.
        _published = false;
        await _startFromTicket(ticket);
      }
      _bodyBefore = _body.text;
      // What the AI wrote is worth asking about before it's thrown away.
      _before = widget.ticketId != null && _body.text.isNotEmpty ? '' : _state;
    } catch (e) {
      _loadError = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _startFromTicket(int ticket) async {
    final ai = ref.read(aiRepositoryProvider);
    if (ai == null) {
      throw StateError(
          'Writing up a ticket needs agent email + password in Settings.');
    }
    try {
      final w = await ai.ticketArticle(ticket);
      if (!mounted) return;
      _title.text = w.title;
      _summary.text = w.description;
      _body.text = w.markdown ?? '';
      _note = writeUpNote(w,
          check: 'Read it for anything about the client before you save it.');
      if (w.markdown == null) {
        _note = "Your ITFlow server can't turn the draft into Markdown. Write it here instead.";
      }
    } catch (e) {
      final t = await ref.read(ticketRepositoryProvider).get(ticket);
      if (!mounted) return;
      _title.text = t?.subject ?? '';
      _body.text = '## Symptoms\n\n\n\n## Resolution\n\n1. ';
      _note = '${errorText(e)} You can still write it here yourself.';
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_visibility == 'clients' &&
        !_allClients &&
        _clientTags.isEmpty &&
        _clients.isEmpty) {
      setState(() => _error = 'Pick which clients can read it.');
      return;
    }
    final repo = ref.read(kbRepositoryProvider);
    if (repo == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final draft = KbDraft(
      title: _title.text.trim(),
      summary: _summary.text.trim(),
      // Unchanged text isn't sent, so a rich text article stays one.
      markdown: widget.id != null &&
              (_bodyProblem != null || _body.text == _bodyBefore)
          ? null
          : _body.text,
      categoryId: _category,
      reviewMonths: _review,
      published: _published,
      visibility: _visibility,
      allClients: _allClients,
      clientTagIds: _clientTags,
      clientIds: _clients,
      tagIds: _tags,
    );
    try {
      int? id = widget.id;
      if (id != null) {
        await repo.update(id, draft);
        ref.invalidate(kbArticleProvider(id));
      } else if (widget.ticketId case final ticket?) {
        id = await repo.createFromTicket(ticket, draft);
      } else {
        id = await repo.create(draft);
      }
      ref.invalidate(kbArticlesProvider);
      if (!mounted) return;
      setState(() => _saved = true);
      showMessage(
          context, _published ? 'Article saved' : 'Article saved as a draft');
      // After this frame, so the back guard above has let go.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.id != null) {
          context.pop();
        } else {
          context.pushReplacement(id == null ? '/kb' : '/kb/$id');
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _picker(String label, String none, List<int> picked,
      AsyncValue<Map<int, String>> from, ValueChanged<List<int>> onPicked) {
    final names = from.value ?? const <int, String>{};
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(from.hasError
          ? errorText(from.error!)
          : picked.isEmpty
              ? none
              : picked.map((i) => names[i] ?? '#$i').join(', ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: from.hasValue && !_busy
          ? () async {
              final v = await showDialog<List<int>>(
                context: context,
                builder: (_) =>
                    _PickMany(title: label, names: names, picked: picked),
              );
              if (v != null && mounted) setState(() => onPicked(v));
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.id != null ? 'Edit Article' : 'New Article';
    if (_loading || _loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: _loadError != null
            ? ErrorView(error: errorText(_loadError!), onRetry: _load)
            : WritingUp(fromTicket: widget.ticketId != null),
      );
    }
    final categories = ref.watch(kbCategoriesProvider).value ?? const {};
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _saved || _state == _before,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _busy) return;
        if (await confirmDiscard(context) && context.mounted) {
          setState(() => _saved = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) context.pop();
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_note != null) WriteUpNote(_note!),
              TextFormField(
                controller: _title,
                maxLength: 200,
                decoration: const InputDecoration(labelText: 'Title'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Required' : null,
              ),
              TextFormField(
                controller: _summary,
                maxLength: 255,
                decoration: const InputDecoration(
                  labelText: 'Summary',
                  helperText: 'One line on what it helps with',
                ),
              ),
              const SizedBox(height: 12),
              if (_bodyProblem != null)
                WriteUpNote(_bodyProblem!)
              else ...[
                if (_wasRich && _body.text != _bodyBefore)
                  const WriteUpNote(
                      'This article was in rich text. Saving your changes turns it into Markdown. ITFlow keeps the old version.'),
                MarkdownEditor(
                    controller: _body, enabled: !_busy && !_rewording),
                Align(
                  alignment: Alignment.centerRight,
                  child: AiRewordButton(
                    controller: _body,
                    onBusy: (v) => setState(() => _rewording = v),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: ValueKey('categories-${categories.length}'),
                initialValue: categories.containsKey(_category) ? _category : 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('No category')),
                  for (final e in categories.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _category = v ?? 0),
              ),
              _picker('Tags', 'None', _tags,
                  ref.watch(kbTagsProvider('kb_article')), (v) => _tags = v),
              DropdownButtonFormField<String>(
                initialValue: _visibility,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Who can read it',
                  helperText: "Outside your team, only once it's published",
                ),
                items: [
                  for (final e in kbVisibility.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _visibility = v ?? 'agents'),
              ),
              if (_visibility == 'clients') ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('All clients'),
                  value: _allClients,
                  onChanged: (v) => setState(() => _allClients = v),
                ),
                if (!_allClients) ...[
                  _picker(
                      'Clients tagged',
                      'None',
                      _clientTags,
                      ref.watch(kbTagsProvider('client')),
                      (v) => _clientTags = v),
                  _picker(
                      'Clients',
                      'None',
                      _clients,
                      ref.watch(clientsProvider).whenData((list) => {
                            for (final c in list)
                              if (!c.archived || _clients.contains(c.id))
                                c.id: c.name ?? 'Client #${c.id}',
                          }),
                      (v) => _clients = v),
                ],
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue:
                    kbReviewMonths.containsKey(_review) ? _review : 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Review'),
                items: [
                  for (final e in kbReviewMonths.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _review = v ?? 0),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Published'),
                subtitle: const Text('Off, it stays a draft'),
                value: _published,
                onChanged: (v) => setState(() => _published = v),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child:
                      Text(_error!, style: TextStyle(color: scheme.error)),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy || _rewording ? null : _save,
                child: Text(_busy ? 'Saving…' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickMany extends StatefulWidget {
  final String title;
  final Map<int, String> names;
  final List<int> picked;
  const _PickMany(
      {required this.title, required this.names, required this.picked});

  @override
  State<_PickMany> createState() => _PickManyState();
}

class _PickManyState extends State<_PickMany> {
  late final _picked = {...widget.picked};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final e in widget.names.entries)
        if (e.value.toLowerCase().contains(_q)) e,
    ];
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.names.length > 10)
              TextField(
                decoration: const InputDecoration(
                    hintText: 'Search…', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => _q = v.toLowerCase()),
              ),
            if (shown.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('None set up in ITFlow'),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final e in shown)
                    CheckboxListTile(
                      title: Text(e.value),
                      value: _picked.contains(e.key),
                      onChanged: (on) => setState(() => on == true
                          ? _picked.add(e.key)
                          : _picked.remove(e.key)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _picked.toList()),
            child: const Text('Done')),
      ],
    );
  }
}
