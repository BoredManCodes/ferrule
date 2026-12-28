import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html_parser;

import '../../core/api/providers.dart';

class TicketAttachment {
  final int id;
  final String name;
  const TicketAttachment({required this.id, required this.name});

  /// A kind ITFlow makes thumbnails of and Flutter can show.
  bool get isImage =>
      const {'png', 'jpg', 'jpeg', 'gif', 'webp'}.contains(fileExtension(name));
}

String fileExtension(String name) =>
    name.contains('.') ? name.split('.').last.toLowerCase() : '';

/// What ITFlow's reply form takes. It skips anything else without a word.
const _ticketFileTypes = {
  'jpg', 'jpeg', 'gif', 'png', 'webp', 'pdf', 'txt', 'md', 'doc', 'docx', //
  'odt', 'csv', 'xls', 'xlsx', 'ods', 'pptx', 'odp', 'zip', 'tar', 'gz',
  'xml', 'msg', 'json', 'wav', 'mp3', 'ogg', 'mov', 'mp4', 'av1', 'ovpn',
  'heic', 'heif', 'tif', 'tiff', 'eml', 'xlsm', 'ppt', 'rtf', 'log',
};

bool ticketTakesFile(String name) =>
    _ticketFileTypes.contains(fileExtension(name));

/// The attachment id in a `ticket_attachment.php` address, else null.
int? ticketPictureId(String? url) {
  final m = RegExp(r'ticket_attachment\.php\?(?:[^#]*&)?attachment_id=(\d+)')
      .firstMatch(url ?? '');
  return m == null ? null : int.parse(m.group(1)!);
}

/// The files listed on an agent ticket page, by their Download links. Pictures
/// inside the text have no such link, so they aren't listed.
List<TicketAttachment> parseTicketAttachments(String body) {
  final out = <int, TicketAttachment>{};
  for (final a in html_parser.parse(body).querySelectorAll('a[href]')) {
    final href = a.attributes['href']!;
    final id = ticketPictureId(href);
    if (id == null || href.contains('action=') || href.contains('thumb=')) {
      continue;
    }
    var row = a.parent;
    while (row != null && !row.attributes.containsKey('data-ticket-attachment')) {
      row = row.parent;
    }
    String? name = row?.querySelector('.text-break')?.text;
    if (name == null) {
      // Older pages: loose text beside the file type icon and the links.
      final copy = a.parent?.clone(true);
      copy
          ?.querySelectorAll('a, i, span.align-middle')
          .forEach((e) => e.remove());
      name = copy?.text;
    }
    name = (name ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    out[id] = TicketAttachment(id: id, name: name.isEmpty ? 'File $id' : name);
  }
  return out.values.toList();
}

/// A ticket's files. Only the agent page lists them, so this is empty
/// without the agent login.
final ticketAttachmentsProvider = FutureProvider.autoDispose
    .family<List<TicketAttachment>, int>((ref, ticketId) async {
  await ref.watch(credentialsProvider.future);
  final web = ref.read(itflowWebClientProvider);
  return web == null ? const [] : web.fetchTicketAttachments(ticketId);
});

final ticketPictureProvider = FutureProvider.autoDispose
    .family<Uint8List, ({int id, bool thumb})>((ref, key) async {
  await ref.watch(credentialsProvider.future);
  final web = requireWebClient(ref);
  return Uint8List.fromList(
      await web.downloadTicketAttachment(key.id, thumb: key.thumb));
});
