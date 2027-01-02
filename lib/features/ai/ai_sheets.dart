import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../files/file_actions.dart';
import '../tickets/ticket_html.dart';
import '../tickets/ticket_repository.dart';
import 'ai_repository.dart';
import 'html_text.dart';

Future<void> showTicketSummary(
    BuildContext context, AiRepository ai, int ticketId,
    {required bool canSave}) {
  final container = ProviderScope.containerOf(context);
  return _show(
    context,
    AiAnswerSheet(
      title: 'Summary',
      waiting: 'Reading the ticket…',
      ask: (_) => ai.summary(ticketId),
      saveLabel: 'Save as note',
      saved: 'Saved as an internal note',
      save: canSave
          ? (html, _) async {
              await ai.saveSummaryNote(ticketId, html);
              container.invalidate(ticketRepliesProvider(ticketId));
            }
          : null,
    ),
  );
}

Future<void> showClientBriefing(
        BuildContext context, AiRepository ai, int clientId, String name) =>
    _show(
      context,
      AiAnswerSheet(
        title: 'Briefing: $name',
        waiting: 'Reading what ITFlow has on them…',
        periods: const {30: '30 days', 90: '90 days', 365: 'Year'},
        ask: (days) => ai.briefing(clientId, days),
        saveLabel: 'Save as document',
        saved: 'Saved in their documents',
        save: (html, days) => ai.saveDocument(
          clientId: clientId,
          name: 'Client briefing, last $days days',
          description: 'Written by AI from what ITFlow has on them',
          html: html,
        ),
      ),
    );

Future<void> showAiReview(
        BuildContext context, Future<AiReview> Function() ask) =>
    _show(context, AiReviewSheet(ask: ask));

Future<void> _show(BuildContext context, Widget child) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => child,
    );

class _Waiting extends StatelessWidget {
  final String text;
  const _Waiting(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
      );
}

class _Failed extends StatelessWidget {
  final String text;
  const _Failed(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(text,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      );
}

class _SheetFrame extends StatelessWidget {
  final String title;
  final List<Widget> body;
  final List<Widget> actions;
  const _SheetFrame(
      {required this.title, required this.body, required this.actions});

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child:
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: body,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.end,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      );
}

/// Asks the AI as it opens, then shows what it said with Copy, Again and
/// somewhere to keep it.
class AiAnswerSheet extends StatefulWidget {
  final String title;
  final String waiting;

  /// Days to look back over, by what to call them.
  final Map<int, String> periods;
  final Future<String> Function(int days) ask;
  final Future<void> Function(String html, int days)? save;
  final String saveLabel;
  final String saved;

  const AiAnswerSheet({
    super.key,
    required this.title,
    required this.waiting,
    required this.ask,
    required this.saveLabel,
    required this.saved,
    this.save,
    this.periods = const {},
  });

  @override
  State<AiAnswerSheet> createState() => _AiAnswerSheetState();
}

class _AiAnswerSheetState extends State<AiAnswerSheet> {
  int _days = 90;
  String? _html;
  String? _error;
  bool _saving = false;
  bool _copied = false;

  /// Goes up with each question, so a slow answer to an earlier one is
  /// dropped.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    final mine = ++_asked;
    setState(() {
      _html = null;
      _error = null;
      _copied = false;
    });
    try {
      final html = await widget.ask(_days);
      if (mounted && mine == _asked) setState(() => _html = html);
    } catch (e) {
      if (mounted && mine == _asked) setState(() => _error = errorText(e));
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.save!(_html!, _days);
      messenger.showSnackBar(SnackBar(content: Text(widget.saved)));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final html = _html;
    final busy = _saving || (html == null && _error == null);
    return _SheetFrame(
      title: widget.title,
      body: [
        if (widget.periods.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (final e in widget.periods.entries)
                  ButtonSegment(value: e.key, label: Text(e.value)),
              ],
              selected: {_days},
              onSelectionChanged: _saving
                  ? null
                  : (v) {
                      _days = v.first;
                      _ask();
                    },
            ),
          ),
        if (html != null) ...[
          SelectionArea(child: TicketHtml(html: html, padding: EdgeInsets.zero)),
          const SizedBox(height: 8),
          Text('Written by AI. Check it before relying on it.',
              style: Theme.of(context).textTheme.bodySmall),
        ] else if (_error == null)
          _Waiting(widget.waiting),
        if (_error != null) _Failed(_error!),
      ],
      actions: [
        TextButton.icon(
          onPressed: busy ? null : _ask,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Again'),
        ),
        TextButton.icon(
          onPressed: html == null
              ? null
              : () async {
                  await Clipboard.setData(
                      ClipboardData(text: htmlToText(html)));
                  if (mounted) setState(() => _copied = true);
                },
          icon: Icon(_copied ? Icons.check : Icons.copy, size: 18),
          label: Text(_copied ? 'Copied' : 'Copy'),
        ),
        if (widget.save != null)
          FilledButton(
            onPressed: html == null || _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : widget.saveLabel),
          ),
      ],
    );
  }
}

/// What to fix in a document or an article.
class AiReviewSheet extends StatefulWidget {
  final Future<AiReview> Function() ask;
  const AiReviewSheet({super.key, required this.ask});

  @override
  State<AiReviewSheet> createState() => _AiReviewSheetState();
}

class _AiReviewSheetState extends State<AiReviewSheet> {
  AiReview? _review;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    setState(() {
      _review = null;
      _error = null;
    });
    try {
      final r = await widget.ask();
      if (mounted) setState(() => _review = r);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _review;
    final scheme = Theme.of(context).colorScheme;
    return _SheetFrame(
      title: 'AI review',
      body: [
        if (r == null && _error == null) const _Waiting('Reading it…'),
        if (_error != null) _Failed(_error!),
        if (r != null) ...[
          Text(
            switch (r.verdict) {
              'good' => 'Looks good',
              'out of date' => 'Out of date',
              _ => 'Needs work',
            },
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (r.summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(r.summary),
          ],
          if (r.secrets > 0)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.key_outlined, color: scheme.error),
              title: Text(r.secrets == 1
                  ? 'A password or key is written in it'
                  : '${r.secrets} passwords or keys are written in it'),
              subtitle: const Text(
                  "They weren't sent to the AI. Keep them in the vault instead."),
            ),
          for (final f in r.findings)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                f.severity == 'high'
                    ? Icons.error_outline
                    : Icons.info_outline,
                color: f.severity == 'high' ? scheme.error : null,
              ),
              title: Text(f.text),
              subtitle: Text(switch (f.severity) {
                'high' => 'Important',
                'low' => 'Minor',
                _ => 'Worth fixing',
              }),
            ),
        ],
      ],
      actions: [
        TextButton.icon(
          onPressed: r == null && _error == null ? null : _ask,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Again'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
