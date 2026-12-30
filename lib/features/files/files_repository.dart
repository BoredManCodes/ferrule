import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_response.dart';
import '../../core/api/providers.dart';
import '../../core/util.dart';
import 'file_actions.dart';
import '../../core/usage/usage.dart';

/// A file kept under a client's Files in ITFlow.
class ClientFile {
  final int id;
  final String name;
  final String? description;
  final String? folder;
  final int? clientId;
  final int size;
  final DateTime? createdAt;
  final bool archived;

  ClientFile.fromRow(Map<String, dynamic> r)
      : id = toInt(r['file_id']) ?? 0,
        name = str(r['file_name']) ?? 'File',
        description = str(r['file_description']),
        folder = str(r['folder_name']),
        clientId = toInt(r['file_client_id']),
        size = toInt(r['file_size']) ?? 0,
        createdAt = toDate(r['file_created_at']),
        archived = toDate(r['file_archived_at']) != null;
}

class FilesRepository {
  final Ref ref;
  FilesRepository(this.ref);

  Future<List<ClientFile>> list({int? clientId}) async {
    final client = requireClient(ref);
    const pageSize = 500;
    final out = <ClientFile>[];
    while (true) {
      final resp = await client.get('files', 'read', query: {
        if (clientId != null) 'client_id': clientId,
        'limit': pageSize,
        'offset': out.length,
      });
      final rows = resp.rows;
      out.addAll(rows.map(ClientFile.fromRow));
      if (rows.length < pageSize) return out;
    }
  }

  Future<List<int>> download(int fileId) => requireClient(ref)
      .download('files', 'download', query: {'file_id': fileId});

  Future<int> upload(int clientId, PickedFile file) async {
    final resp = await requireClient(ref).post('files', 'create', body: {
      'client_id': clientId,
      'file_name': file.name,
      'file_data': base64Encode(await File(file.path).readAsBytes()),
    });
    final id = resp.insertId;
    if (!resp.success || id == null) {
      throw ApiException(resp.message ?? 'ITFlow refused ${file.name}.');
    }
    Usage.action(UsageAction.fileUpload);
    return id;
  }
}

final filesRepositoryProvider =
    Provider<FilesRepository>((ref) => FilesRepository(ref));

/// One client's files, or everyone's for null.
final clientFilesProvider = FutureProvider.autoDispose
    .family<List<ClientFile>, int?>((ref, clientId) async {
  await ref.watch(credentialsProvider.future);
  return ref.read(filesRepositoryProvider).list(clientId: clientId);
});
