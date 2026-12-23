import 'dart:io';

import 'package:dio/dio.dart';

import 'server_trust.dart';

/// The full address for what someone typed on the sign-in screen, or null
/// when their server only answers over http and they turned that down.
///
/// Without a scheme it's https if the server answers that way. Otherwise
/// [confirmHttp] is asked first, since http sends passwords in the clear.
/// A certificate that isn't trusted throws and never leads to http.
Future<String?> resolveServerAddress(
  String typed, {
  required Future<bool> Function(String server) confirmHttp,
}) async {
  final address = typed.trim().replaceAll(RegExp(r'/+$'), '');
  if (RegExp('^https?://', caseSensitive: false).hasMatch(address)) {
    return address;
  }
  final https = 'https://$address';
  if (await _answersHttps(https)) return https;
  return await confirmHttp(address) ? 'http://$address' : null;
}

Future<bool> _answersHttps(String url) async {
  final dio = ServerTrust.dio()
    ..options.connectTimeout = const Duration(seconds: 15);
  try {
    await dio.get(
      '$url/login.php',
      options: Options(
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    return true;
  } on DioException catch (e) {
    if (e.type == DioExceptionType.badCertificate) rethrow;
    final cause = e.error;
    // The name doesn't exist, so http won't work either. Let sign-in say so.
    if (cause is SocketException &&
        cause.message.contains('Failed host lookup')) {
      return true;
    }
    return !(e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.connectionError ||
        cause is IOException);
  } finally {
    dio.close();
  }
}
