import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/usage/usage.dart';
import '../../core/widgets.dart';

/// A file on the phone, picked to send to ITFlow.
class PickedFile {
  final String name;
  final String path;
  final int size;
  const PickedFile({required this.name, required this.path, required this.size});
}

enum _Source { camera, gallery, files }

typedef PickFiles = Future<List<PickedFile>> Function(BuildContext context);

/// Behind a provider so tests can pick without a phone.
final pickFilesProvider = Provider<PickFiles>((ref) => _pickFiles);

Future<List<PickedFile>> _pickFiles(BuildContext context) async {
  final source = await showModalBottomSheet<_Source>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, icon, label) in const [
            (_Source.camera, Icons.photo_camera_outlined, 'Take photo'),
            (_Source.gallery, Icons.photo_library_outlined, 'Photo gallery'),
            (_Source.files, Icons.folder_open_outlined, 'Files'),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop(c, value),
            ),
        ],
      ),
    ),
  );
  if (source == null) return const [];
  if (source == _Source.files) {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    return [
      for (final f in result?.files ?? const <PlatformFile>[])
        if (f.path != null)
          PickedFile(name: f.name, path: f.path!, size: f.size),
    ];
  }
  // Phone photos are often over ITFlow's upload limit at full size.
  const side = 2560.0;
  const quality = 85;
  final picker = ImagePicker();
  final shots = source == _Source.camera
      ? [
          await picker.pickImage(
            source: ImageSource.camera,
            maxWidth: side,
            maxHeight: side,
            imageQuality: quality,
          ),
        ]
      : await picker.pickMultiImage(
          maxWidth: side,
          maxHeight: side,
          imageQuality: quality,
        );
  return [
    for (final s in shots)
      if (s != null)
        PickedFile(name: s.name, path: s.path, size: await s.length()),
  ];
}

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// [name] without anything that could change the folder it's written to.
String safeFileName(String name) {
  final n = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  return n.isEmpty || RegExp(r'^\.+$').hasMatch(n) ? 'file' : n;
}

String errorText(Object e) =>
    e.toString().replaceFirst(RegExp(r'^(ApiException\(.*?\)|Bad state): '), '');

void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Asks whether to save or share, then downloads with [load] and does it.
Future<void> saveOrShare(
  BuildContext context, {
  required String name,
  required Future<List<int>> Function() load,
}) async {
  final share = await showModalBottomSheet<bool>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(name, style: Theme.of(c).textTheme.titleMedium)),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Save to phone'),
            onTap: () => Navigator.pop(c, false),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text('Share or open in another app'),
            onTap: () => Navigator.pop(c, true),
          ),
        ],
      ),
    ),
  );
  if (share == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context)
    ..showSnackBar(SnackBar(
        content: Text('Downloading $name'),
        duration: const Duration(minutes: 5)));
  try {
    final bytes = Uint8List.fromList(await load());
    Usage.action(UsageAction.fileDownload);
    messenger.hideCurrentSnackBar();
    final safe = safeFileName(name);
    if (share) {
      // Only the last shared file is kept, for the app it was shared to.
      final dir = Directory('${(await getTemporaryDirectory()).path}/shared');
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final file = File('${dir.path}/$safe');
      await file.writeAsBytes(bytes, flush: true);
      if (!context.mounted) return;
      await Share.shareXFiles([XFile(file.path)],
          sharePositionOrigin: shareOrigin(context));
    } else {
      final saved =
          await FilePicker.platform.saveFile(fileName: safe, bytes: bytes);
      if (saved != null) {
        messenger.showSnackBar(SnackBar(content: Text('Saved $name')));
      }
    }
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text('Download failed: ${errorText(e)}')));
  }
}
