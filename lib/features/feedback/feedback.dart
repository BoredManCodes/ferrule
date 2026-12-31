import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/usage/usage.dart';
import 'feedback_screen.dart';

/// Feedback goes to the same server as the usage counts, whether or not
/// those are on, and without their ID.
enum FeedbackKind {
  bug('bug', 'Something is broken', Icons.bug_report_outlined),
  wrong('wrong', 'Wrong information', Icons.fact_check_outlined),
  idea('idea', 'Idea to improve it', Icons.lightbulb_outline),
  other('other', 'Something else', Icons.chat_bubble_outline);

  const FeedbackKind(this.key, this.label, this.icon);
  final String key;
  final String label;
  final IconData icon;
}

enum FeedbackContact { none, forum, email }

class FeedbackItem {
  final FeedbackKind kind;
  final String message;

  /// The route's pattern, like `/tickets/:id`, never a record's number.
  final String page;
  final FeedbackContact contactKind;
  final String contact;
  final Uint8List? screenshot;

  const FeedbackItem({
    required this.kind,
    required this.message,
    required this.page,
    this.contactKind = FeedbackContact.none,
    this.contact = '',
    this.screenshot,
  });
}

/// The most the server takes for a screenshot.
const maxScreenshotBytes = 3000000;

/// Where feedback goes. Empty in builds without a server, which hides the
/// button.
final feedbackUrlProvider = Provider<String>((_) => usageUrl);

/// Sends one item. Returns what went wrong, or null when it arrived.
typedef FeedbackSender = Future<String?> Function(FeedbackItem item);

final feedbackSenderProvider = Provider<FeedbackSender>((ref) {
  final url = ref.watch(feedbackUrlProvider);
  return (item) => sendFeedback(url, item);
});

Future<String?> sendFeedback(String url, FeedbackItem item, {Dio? dio}) async {
  dio ??= Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    sendTimeout: const Duration(seconds: 60),
    receiveTimeout: const Duration(seconds: 20),
  ));
  try {
    await dio.post('$url/v1/feedback', data: {
      'kind': item.kind.key,
      'message': item.message,
      'page': item.page,
      'version': (await PackageInfo.fromPlatform()).version,
      'platform': Platform.operatingSystem,
      if (item.contactKind != FeedbackContact.none) ...{
        'contact_kind': item.contactKind.name,
        'contact': item.contact,
      },
      if (item.screenshot != null) 'screenshot': base64Encode(item.screenshot!),
    });
    return null;
  } on DioException catch (e) {
    return switch (e.response?.statusCode) {
      413 => 'The screenshot is too big. Remove it and try again.',
      429 || 503 => 'Too much feedback at once. Try again in a few minutes.',
      null => 'Couldn\'t reach the feedback server. Check your connection.',
      _ => 'The feedback server didn\'t accept it.',
    };
  }
}

/// Around everything the app shell shows, for a picture of the page.
final feedbackBoundary = GlobalKey();

/// Opens the form over the page the user is on.
Future<void> openFeedback(BuildContext context) async {
  var page = '/';
  try {
    page = routePattern(
        GoRouter.of(context).routerDelegate.currentConfiguration);
  } catch (_) {}
  final navigator = Navigator.of(context, rootNavigator: true);
  // The vault shows passwords, so it's never offered.
  final shot = page.startsWith('/credentials') ? null : await _capture();
  if (!navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => FeedbackScreen(page: page.isEmpty ? '/' : page, shot: shot),
  ));
}

/// Held in memory only, and thrown away unless the user attaches it.
Future<ui.Image?> _capture() async {
  try {
    // The tap that got here is still being drawn, and a half drawn page has
    // no picture.
    await WidgetsBinding.instance.endOfFrame;
    final box = feedbackBoundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return null;
    final ratio = (1600 / box.size.longestSide).clamp(0.5, 2.0);
    return await box.toImage(pixelRatio: ratio);
  } catch (_) {
    return null;
  }
}
