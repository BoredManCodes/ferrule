import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_response.dart';
import '../../core/widgets.dart';
import '../clients/client_repository.dart';
import 'file_actions.dart';
import 'files_repository.dart';

/// Files kept in ITFlow: one client's (with uploading), or everyone's.
class FilesScreen extends ConsumerStatefulWidget {
  final int? clientId;
  const FilesScreen({super.key, this.clientId});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  String _q = '';
  bool _showArchived = false;
  bool _busy = false;

  Future<void> _upload() async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = <String>[];
    var sent = 0;
    try {
      final picked = await ref.read(pickFilesProvider)(context);
      if (picked.isEmpty || !mounted) return;
      setState(() => _busy = true);
      final repo = ref.read(filesRepositoryProvider);
      for (final f in picked) {
        try {
          await repo.upload(widget.clientId!, f);
          sent++;
        } catch (e) {
          failed.add('${f.name} (${fileSize(f.size)}): ${errorText(e)}');
        }
      }
    } catch (e) {
      failed.add(errorText(e));
    }
    messenger.showSnackBar(SnackBar(
      content: Text(failed.isEmpty
          ? 'Uploaded $sent file${sent == 1 ? '' : 's'}'
          : 'Not uploaded: ${failed.join('\n')}'),
    ));
    if (!mounted) return;
    ref.invalidate(clientFilesProvider);
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final files = ref.watch(clientFilesProvider(widget.clientId));
    final clients = {
      if (widget.clientId == null)
        for (final c in ref.watch(clientsProvider).value ?? const [])
          c.id: c.name,
    };
    void reload() => ref.invalidate(clientFilesProvider(widget.clientId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Files'),
        actions: [
          IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: reload),
        ],
      ),
      floatingActionButton: widget.clientId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : _upload,
              icon: const Icon(Icons.upload_file_outlined),
              label: Text(_busy ? 'Uploading…' : 'Upload'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Search files…'),
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
            ),
          ),
          if (_showArchived || (files.value?.any((f) => f.archived) ?? false))
            Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ShowArchivedChip(
                selected: _showArchived,
                onSelected: (v) => setState(() => _showArchived = v),
              ),
            ),
          ),
          Expanded(
            child: files.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(
                error: e is ApiException && e.statusCode == 404
                    ? 'Update ITFlow to use Files here. This version has no files API.'
                    : e,
                onRetry: reload,
              ),
              data: (all) {
                final list = [
                  for (final f in all)
                    if ((_showArchived || !f.archived) &&
                        '${f.name} ${f.description ?? ''} ${f.folder ?? ''} ${clients[f.clientId] ?? ''}'
                            .toLowerCase()
                            .contains(_q))
                      f,
                ];
                if (list.isEmpty) {
                  return const EmptyView(
                      icon: Icons.folder_open_outlined, title: 'No files');
                }
                return RefreshIndicator(
                  onRefresh: () async => reload(),
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final f = list[i];
                      return ListTile(
                        leading: const Icon(Icons.insert_drive_file_outlined),
                        title: Text(f.name),
                        subtitle: Text([
                          ?clients[f.clientId],
                          ?f.folder,
                          fileSize(f.size),
                          if (f.createdAt != null)
                            DateFormat('d MMM yyyy').format(f.createdAt!),
                        ].join(' • ')),
                        trailing: f.archived
                            ? const ArchivedBadge()
                            : const Icon(Icons.download_outlined),
                        onTap: () => saveOrShare(context,
                            name: f.name,
                            load: () =>
                                ref.read(filesRepositoryProvider).download(f.id)),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
