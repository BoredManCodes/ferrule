import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/providers.dart';
import '../tickets/ticket_model.dart';
import 'file_actions.dart';
import 'ticket_attachments.dart';

/// Shows pictures in ticket text that sit behind the agent login. Every other
/// picture is left to flutter_html.
HtmlExtension ticketPictures() => MatcherExtension(
      matcher: (c) =>
          c.elementName == 'img' && ticketPictureId(c.attributes['src']) != null,
      builder: (c) => TicketPicture(
        id: ticketPictureId(c.attributes['src'])!,
        name: c.attributes['alt'],
      ),
    );

/// A ticket picture. Tap it for the full size.
class TicketPicture extends ConsumerWidget {
  final int id;
  final String? name;

  /// Set for a square thumbnail; otherwise it's as wide as it fits.
  final double? thumbSize;
  const TicketPicture({super.key, required this.id, this.name, this.thumbSize});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picture =
        ref.watch(ticketPictureProvider((id: id, thumb: thumbSize != null)));
    const broken = Icon(Icons.broken_image_outlined);
    final child = picture.when(
      loading: () => const Center(
        child: SizedBox.square(
            dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      error: (_, _) => broken,
      data: (bytes) => Image.memory(
        bytes,
        width: thumbSize,
        height: thumbSize,
        fit: thumbSize == null ? BoxFit.contain : BoxFit.cover,
        errorBuilder: (_, _, _) => broken,
      ),
    );
    final label = (name ?? '').trim();
    return Semantics(
      image: true,
      button: true,
      label: label.isEmpty ? 'Picture' : label,
      child: GestureDetector(
        onTap: () => Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => TicketPictureScreen(
                id: id, name: label.contains('.') ? label : 'picture-$id.png'),
          ),
        ),
        child: thumbSize == null
            ? child
            : ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox.square(dimension: thumbSize, child: child),
              ),
      ),
    );
  }
}

class TicketPictureScreen extends ConsumerWidget {
  final int id;
  final String name;
  const TicketPictureScreen({super.key, required this.id, required this.name});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (id: id, thumb: false);
    final picture = ref.watch(ticketPictureProvider(key));
    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          if (picture.hasValue)
            IconButton(
              tooltip: 'Save or share',
              icon: const Icon(Icons.download_outlined),
              onPressed: () => saveOrShare(context,
                  name: name, load: () async => picture.requireValue),
            ),
        ],
      ),
      body: picture.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(errorText(e))),
        data: (bytes) => SizedBox.expand(
          child: InteractiveViewer(
            maxScale: 8,
            child: Image.memory(
              bytes,
              errorBuilder: (_, _, _) =>
                  const Center(child: Text("This picture can't be shown.")),
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks files for a ticket, leaving out types ITFlow would drop. [onSkipped]
/// gets the message when any were.
Future<List<PickedFile>> pickTicketFiles(
  BuildContext context,
  WidgetRef ref, {
  required void Function(String message) onSkipped,
}) async {
  try {
    final picked = await ref.read(pickFilesProvider)(context);
    final skipped = [
      for (final f in picked)
        if (!ticketTakesFile(f.name)) f.name,
    ];
    if (skipped.isNotEmpty) {
      onSkipped("ITFlow doesn't take ${skipped.join(', ')} on a ticket.");
    }
    return [
      for (final f in picked)
        if (ticketTakesFile(f.name)) f,
    ];
  } catch (e) {
    onSkipped("Couldn't pick a file: ${errorText(e)}");
    return const [];
  }
}

String refusedText(int refused) =>
    'ITFlow refused $refused file${refused == 1 ? '' : 's'}. Check the type and size.';

/// Every file on a ticket and its replies, with a button to add more.
class TicketFilesCard extends ConsumerStatefulWidget {
  final Ticket ticket;
  const TicketFilesCard({super.key, required this.ticket});

  @override
  ConsumerState<TicketFilesCard> createState() => _TicketFilesCardState();
}

class _TicketFilesCardState extends ConsumerState<TicketFilesCard> {
  bool _busy = false;

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    final files = await pickTicketFiles(context, ref, onSkipped: say);
    final web = ref.read(itflowWebClientProvider);
    if (files.isEmpty || web == null || !mounted) return;
    setState(() => _busy = true);
    try {
      // With no text ITFlow puts the files on the ticket and adds no reply.
      final refused = await web.addTicketReply(
        ticketId: widget.ticket.id,
        clientId: widget.ticket.clientId ?? 0,
        statusId: widget.ticket.statusId ?? 2,
        hours: 0,
        minutes: 0,
        seconds: 0,
        replyText: '',
        replyType: 0,
        attachments: files,
      );
      say(refused > 0
          ? refusedText(refused)
          : 'Added ${files.length} file${files.length == 1 ? '' : 's'}');
    } catch (e) {
      say('Upload failed: ${errorText(e)}');
    } finally {
      if (mounted) {
        ref.invalidate(ticketAttachmentsProvider(widget.ticket.id));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final web = ref.watch(itflowWebClientProvider);
    final files = ref.watch(ticketAttachmentsProvider(widget.ticket.id));
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        );
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('Files',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (web != null)
                  TextButton.icon(
                    onPressed: _busy ? null : _add,
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: Text(_busy ? 'Uploading…' : 'Add'),
                  )
                else
                  const SizedBox(height: 40),
              ],
            ),
          ),
          if (web == null)
            note('Ticket files need your agent email + password in Settings.')
          else
            ...files.when(
              loading: () => const [LinearProgressIndicator()],
              error: (e, _) => [note('Could not load files: ${errorText(e)}')],
              data: (list) => [
                if (list.isEmpty) note('No files yet'),
                for (final a in list)
                  ListTile(
                    leading: a.isImage
                        ? TicketPicture(id: a.id, name: a.name, thumbSize: 40)
                        : const SizedBox.square(
                            dimension: 40,
                            child: Icon(Icons.insert_drive_file_outlined)),
                    title: Text(a.name),
                    trailing: const Icon(Icons.download_outlined),
                    onTap: () => saveOrShare(context,
                        name: a.name,
                        load: () => web.downloadTicketAttachment(a.id)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
