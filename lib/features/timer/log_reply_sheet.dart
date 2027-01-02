import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/providers.dart';
import '../../core/widgets/ai_reword_button.dart';
import '../ai/ai_repository.dart';
import '../ai/html_text.dart';
import '../files/file_actions.dart';
import '../files/ticket_attachments.dart';
import '../files/ticket_files.dart';
import '../tickets/ticket_history.dart';
import '../tickets/ticket_repository.dart';
import 'time_log_history.dart';
import 'timer_state.dart';

class LogReplySheet extends ConsumerStatefulWidget {
  final int ticketId;
  final String? ticketLabel;
  final Duration duration;

  /// When true, the sheet presents itself as a reply flow: title "Reply",
  /// reply text first, time worked tucked into an optional secondary
  /// section, no "Save Locally" button, and a REST fallback so users
  /// without agent credentials can still post Internal or Public-no-email
  /// replies. When false (the timer flow), behaves as the original
  /// "Log time" sheet.
  final bool replyOnly;

  const LogReplySheet({
    super.key,
    required this.ticketId,
    this.ticketLabel,
    required this.duration,
    this.replyOnly = false,
  });

  @override
  ConsumerState<LogReplySheet> createState() => _LogReplySheetState();
}

class _LogReplySheetState extends ConsumerState<LogReplySheet> {
  late Duration _duration = widget.duration;
  final _reply = TextEditingController();
  int _replyType = 0; // Internal by default — safest
  int? _statusId; // null until picked: keeps the ticket's current status
  bool _busy = false;
  String? _error;
  List<PickedFile> _files = const [];
  bool _drafting = false;

  /// What was typed before the AI wrote over it.
  String? _beforeDraft;

  /// The reply type the text was drafted for.
  int? _draftedFor;
  bool _timeExpanded = false; // reply-only: collapsed until user taps

  // ITFlow's own reply-form values.
  static const _replyTypes = {
    0: 'Internal note',
    1: 'Public reply (no email)',
    2: 'Public reply + email',
  };

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  int? _currentStatusId() {
    final list =
        ref.read(ticketReplyStatusesProvider(widget.ticketId)).value ?? const [];
    for (final st in list) {
      if (st.selected) return st.id;
    }
    // A New ticket isn't one of the statuses a reply may set; ITFlow's form
    // starts on the first one (Open) then.
    return list.isEmpty ? null : list.first.id;
  }

  Future<void> _editDuration() async {
    final picked = await showDialog<Duration>(
      context: context,
      builder: (_) => _DurationDialog(initial: _duration),
    );
    if (picked != null) setState(() => _duration = picked);
  }

  Future<void> _attach() async {
    setState(() => _error = null);
    final picked = await pickTicketFiles(context, ref, onSkipped: (message) {
      if (mounted) setState(() => _error = message);
    });
    if (mounted) setState(() => _files = [..._files, ...picked]);
  }

  Future<void> _draft() async {
    final ai = ref.read(aiRepositoryProvider);
    if (ai == null) return;
    final notes = _reply.text;
    final type = _replyType;
    setState(() {
      _drafting = true;
      _error = null;
    });
    try {
      final html = await ai.draft(
        widget.ticketId,
        notes: typedToHtml(notes),
        type: switch (type) { 0 => 'internal', 1 => 'public', _ => 'email' },
      );
      if (!mounted) return;
      setState(() {
        _beforeDraft = notes;
        _draftedFor = type;
        _reply.text = htmlToText(html);
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _drafting = false);
    }
  }

  Future<void> _submit({required bool postToItflow}) async {
    if (!postToItflow && _files.isNotEmpty) {
      setState(() => _error =
          "Files can't be saved locally. Post the reply, or remove them first.");
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final h = _duration.inHours;
    final m = _duration.inMinutes % 60;
    final s = _duration.inSeconds % 60;
    var refused = 0;
    try {
      if (postToItflow) {
        final web = ref.read(itflowWebClientProvider);
        final ticket =
            await ref.read(ticketRepositoryProvider).get(widget.ticketId);
        final clientId = ticket?.clientId ?? 0;
        final status = _statusId ?? _currentStatusId() ?? ticket?.statusId ?? 2;
        // The web form handles every reply type. Without web creds the REST
        // endpoint covers Internal and Public + email (it always emails on
        // Public); a public note without email can't go through it.
        if (web != null) {
          refused = await web.addTicketReply(
            ticketId: widget.ticketId,
            clientId: clientId,
            statusId: status,
            hours: h,
            minutes: m,
            seconds: s,
            replyText: typedToHtml(_reply.text),
            replyType: _replyType,
            attachments: _files,
          );
        } else if (_replyType != 1) {
          final result = await ref.read(ticketRepositoryProvider).addReply(
                ticketId: widget.ticketId,
                clientId: clientId,
                body: typedToHtml(_reply.text),
                replyType: _replyType,
                // Only send a status when it changes; the API refuses some
                // current statuses (e.g. New) as a reply's status.
                status: status != ticket?.statusId ? status : 0,
                timeWorked: _duration,
              );
          if (!result.ok) {
            throw StateError(result.error ?? 'Reply failed.');
          }
        } else {
          throw StateError(
              'Public replies without email need agent email + password in Settings.');
        }
      }
      // Only log to the local time-log history when there's actually time
      // to record. A pure reply with no duration isn't a time-log entry.
      if (_duration > Duration.zero) {
        await ref.read(timeLogHistoryProvider.notifier).add(
              TimeLogEntry(
                ticketId: widget.ticketId,
                ticketLabel: widget.ticketLabel,
                loggedAt: DateTime.now(),
                duration: _duration,
                submitted: postToItflow,
                note: _reply.text.isEmpty ? null : _reply.text,
              ),
            );
      }
      // A plain reply has nothing to do with the timer, which may be running
      // on this ticket or another.
      if (!widget.replyOnly) {
        await ref.read(activeTimerProvider.notifier).discard();
      }
      if (postToItflow) {
        ref.invalidate(ticketsProvider);
        ref.invalidate(ticketProvider(widget.ticketId));
        ref.invalidate(ticketRepliesProvider(widget.ticketId));
        ref.invalidate(ticketPageProvider(widget.ticketId));
        ref.invalidate(ticketAttachmentsProvider(widget.ticketId));
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(refused > 0
              ? '${_successMessage(postToItflow)}, but ${refusedText(refused)}'
              : _successMessage(postToItflow)),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _successMessage(bool postToItflow) {
    if (!postToItflow) return 'Saved locally';
    if (widget.replyOnly) return 'Reply posted';
    return 'Time logged to ITFlow';
  }

  Future<void> _copyDuration() async {
    final h = _duration.inHours;
    final m = _duration.inMinutes % 60;
    final s = _duration.inSeconds % 60;
    final formatted =
        '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    await Clipboard.setData(ClipboardData(text: formatted));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $formatted')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasWeb = ref.watch(itflowWebClientProvider) != null;
    final canDraft =
        hasWeb && (ref.watch(aiEditorConfigProvider).value?.draft ?? false);
    final waiting = _busy || _drafting;
    // REST can handle Internal + Public-no-email without web creds. Submit
    // is only truly disabled when the user picked Public + email AND there
    // are no web creds to fall back on.
    final canSubmit = hasWeb || _replyType != 1;
    final statuses =
        ref.watch(ticketReplyStatusesProvider(widget.ticketId)).value ??
            const <ReplyStatus>[];
    final statusValue = _statusId ??
        statuses.where((x) => x.selected).map((x) => x.id).firstOrNull ??
        statuses.firstOrNull?.id;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).dividerColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(widget.replyOnly ? 'Reply' : 'Log time',
                  style: Theme.of(context).textTheme.titleLarge),
              if (widget.ticketLabel != null) ...[
                const SizedBox(height: 4),
                Text(widget.ticketLabel!,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 16),
              if (!widget.replyOnly) _timeTile(context),
              if (!widget.replyOnly) const SizedBox(height: 16),
              TextField(
                controller: _reply,
                readOnly: _drafting,
                maxLines: widget.replyOnly ? 12 : 5,
                minLines: widget.replyOnly ? 4 : 3,
                autofocus: widget.replyOnly,
                decoration: InputDecoration(
                  labelText: widget.replyOnly
                      ? 'Reply'
                      : 'Reply text (optional for internal note)',
                  alignLabelWithHint: true,
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (hasWeb)
                    TextButton.icon(
                      onPressed: waiting ? null : _attach,
                      icon: const Icon(Icons.attach_file, size: 18),
                      label: const Text('Attach'),
                    ),
                  if (canDraft)
                    TextButton.icon(
                      onPressed: waiting ? null : _draft,
                      icon: _drafting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.edit_note, size: 18),
                      label: Text(_drafting ? 'Drafting…' : 'AI draft'),
                    ),
                  if (!_drafting)
                    AiRewordButton(
                      controller: _reply,
                      ticketReply: true,
                      onBusy: (v) => setState(() => _busy = v),
                    ),
                  if (_beforeDraft != null && !_drafting)
                    TextButton.icon(
                      onPressed: () => setState(() {
                        _reply.text = _beforeDraft!;
                        _beforeDraft = null;
                        _draftedFor = null;
                      }),
                      icon: const Icon(Icons.undo, size: 18),
                      label: const Text('Undo draft'),
                    ),
                ],
              ),
              if (_draftedFor != null)
                Text(
                  _draftedFor == 0 && _replyType != 0
                      ? 'This was drafted as an internal note, so it can have things in it the client shouldn\'t see. Draft it again, or check it before you post.'
                      : 'Drafted by AI. Read it through before you post it.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: _draftedFor == 0 && _replyType != 0
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                ),
              if (_files.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final f in _files)
                      InputChip(
                        label: Text('${f.name} (${fileSize(f.size)})'),
                        onDeleted: _busy
                            ? null
                            : () => setState(() => _files = [
                                  for (final x in _files)
                                    if (x != f) x,
                                ]),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _replyType,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Reply type'),
                      items: [
                        for (final e in _replyTypes.entries)
                          DropdownMenuItem(
                              value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) =>
                          setState(() => _replyType = v ?? 0),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('status-${statuses.length}'),
                      initialValue: statuses.any((x) => x.id == statusValue)
                          ? statusValue
                          : null,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Status'),
                      items: [
                        for (final st in statuses)
                          DropdownMenuItem(
                              value: st.id, child: Text(st.name)),
                      ],
                      onChanged: (v) => setState(() => _statusId = v),
                    ),
                  ),
                ],
              ),
              if (widget.replyOnly) ...[
                const SizedBox(height: 8),
                _ExpandableTimeSection(
                  expanded: _timeExpanded,
                  duration: _duration,
                  onToggle: () =>
                      setState(() => _timeExpanded = !_timeExpanded),
                  onEdit: _editDuration,
                  onCopy: _copyDuration,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(_error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      )),
                ),
              ],
              const SizedBox(height: 20),
              if (widget.replyOnly)
                FilledButton.icon(
                  onPressed: waiting || !canSubmit
                      ? null
                      : () => _submit(postToItflow: true),
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child:
                              CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_outlined),
                  label: Text(_busy ? 'Posting…' : 'Post reply'),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            waiting ? null : () => _submit(postToItflow: false),
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Save Locally'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: waiting || !canSubmit
                            ? null
                            : () => _submit(postToItflow: true),
                        icon: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Icon(Icons.cloud_upload_outlined),
                        label: Text(_busy ? 'Submitting…' : 'Submit'),
                      ),
                    ),
                  ],
                ),
              if (!hasWeb && _replyType == 1) ...[
                const SizedBox(height: 8),
                Text(
                  'A public reply without email needs agent email + password in Settings. Internal and Public + email work over the REST API.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _timeTile(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: _editDuration,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      formatDuration(_duration),
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                    ),
                  ),
                  const Icon(Icons.edit, size: 18),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          onPressed: _copyDuration,
          icon: const Icon(Icons.copy),
          tooltip: 'Copy HH:MM:SS',
        ),
      ],
    );
  }
}

class _ExpandableTimeSection extends StatelessWidget {
  final bool expanded;
  final Duration duration;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onCopy;
  const _ExpandableTimeSection({
    required this.expanded,
    required this.duration,
    required this.onToggle,
    required this.onEdit,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final hasTime = duration > Duration.zero;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 20),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    hasTime
                        ? 'Time worked: ${formatDuration(duration)}'
                        : 'Add time worked (optional)',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onEdit,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.timer_outlined),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            formatDuration(duration),
                            style:
                                Theme.of(context).textTheme.titleLarge?.copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                          ),
                        ),
                        const Icon(Icons.edit, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: onCopy,
                icon: const Icon(Icons.copy),
                tooltip: 'Copy HH:MM:SS',
              ),
            ],
          ),
      ],
    );
  }
}

class _DurationDialog extends StatefulWidget {
  final Duration initial;
  const _DurationDialog({required this.initial});

  @override
  State<_DurationDialog> createState() => _DurationDialogState();
}

class _DurationDialogState extends State<_DurationDialog> {
  late int _h = widget.initial.inHours;
  late int _m = widget.initial.inMinutes % 60;
  late int _s = widget.initial.inSeconds % 60;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit duration'),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _NumberField(label: 'h', value: _h, max: 99, onChanged: (v) => _h = v),
          const SizedBox(width: 8),
          _NumberField(label: 'm', value: _m, max: 59, onChanged: (v) => _m = v),
          const SizedBox(width: 8),
          _NumberField(label: 's', value: _s, max: 59, onChanged: (v) => _s = v),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(
              context, Duration(hours: _h, minutes: _m, seconds: _s)),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _NumberField extends StatelessWidget {
  final String label;
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  const _NumberField({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 70,
      child: TextFormField(
        initialValue: value.toString(),
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
        onChanged: (v) {
          final n = int.tryParse(v) ?? 0;
          onChanged(n.clamp(0, max));
        },
      ),
    );
  }
}
