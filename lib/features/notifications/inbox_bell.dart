import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'inbox_controller.dart';

/// Opens the inbox. A plain dot means something new for you; there's no
/// count, and nothing at all when the server has no feed.
class InboxBell extends ConsumerStatefulWidget {
  const InboxBell({super.key});

  @override
  ConsumerState<InboxBell> createState() => _InboxBellState();
}

class _InboxBellState extends ConsumerState<InboxBell> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) unawaited(ref.read(inboxProvider.notifier).onHomeOpened());
    });
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(inboxProvider);
    if (inbox.value == null && !inbox.hasError) return const SizedBox.shrink();
    final dot = inbox.value?.dot ?? false;
    return IconButton(
      tooltip: dot ? 'Notifications, new for you' : 'Notifications',
      icon: Badge(
        isLabelVisible: dot,
        child: const Icon(Icons.notifications_outlined),
      ),
      onPressed: () => context.push('/notifications'),
    );
  }
}
