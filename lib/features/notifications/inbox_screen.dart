import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/providers.dart';
import '../../core/widgets.dart';
import '../dashboard/itflow_dashboard.dart';
import 'inbox_controller.dart';
import 'notice.dart';

/// A page on the ITFlow site, or null for anything that leads elsewhere.
Uri? noticeWebUri(String root, String url) {
  final base = Uri.tryParse(root);
  if (base == null || !(base.isScheme('https') || base.isScheme('http'))) {
    return null;
  }
  final link = Uri.tryParse(url);
  if (link == null) return null;
  final to = base.resolveUri(link);
  return to.scheme == base.scheme &&
          to.host == base.host &&
          to.port == base.port
      ? to
      : null;
}

String _ago(DateTime time) {
  final d = DateTime.now().difference(time);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  return '${d.inDays}d';
}

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  bool _elseOpen = false;

  InboxController get _inbox => ref.read(inboxProvider.notifier);

  @override
  void initState() {
    super.initState();
    ref.listenManual(inboxProvider, fireImmediately: true, (_, next) {
      if (next.value == null) return;
      Future.microtask(() {
        // Not for a list that loads underneath a ticket opened from here.
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
          unawaited(_inbox.markSeen());
        }
      });
    });
  }

  Future<bool> _try(Future<void> Function() change,
      {String failed = "Couldn't update ITFlow"}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await change();
      return true;
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failed)));
      return false;
    }
  }

  Future<void> _markRead(NoticeRow row) async {
    final messenger = ScaffoldMessenger.of(context);
    final inbox = _inbox;
    if (!await _try(() => inbox.mark(row.ids, read: true))) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Marked as read'),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await inbox.mark(row.ids, read: false);
            } catch (_) {
              messenger.showSnackBar(
                  const SnackBar(content: Text("Couldn't update ITFlow")));
            }
          },
        ),
      ));
  }

  Future<void> _openWeb(String url) async {
    final root = ref.read(credentialsProvider).value?.instanceUrl;
    final to = root == null ? null : noticeWebUri(root, url);
    if (to != null) await launchUrl(to, mode: LaunchMode.externalApplication);
  }

  void _open(NoticeRow row) {
    if (row.latest.unread) {
      unawaited(_try(() => _inbox.mark(row.ids, read: true)));
    }
    final url = row.latest.url;
    if (url == null) return;
    final route = appRouteFor(url);
    if (route != null) {
      context.push(route);
    } else {
      unawaited(_openWeb(url));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(credentialsProvider);
    final async = ref.watch(inboxProvider);
    final inbox = async.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (inbox != null)
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'view' => _try(() => _inbox.showAll(!inbox.all),
                    failed: "Couldn't reach ITFlow"),
                _ => _try(_inbox.markAllRead),
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'view',
                  child: Text(inbox.all ? 'Show unread only' : 'Show all'),
                ),
                PopupMenuItem(
                  value: 'read',
                  enabled: inbox.unreadCount > 0,
                  child: const Text('Mark all as read'),
                ),
              ],
            ),
        ],
      ),
      body: inbox != null
          ? RefreshIndicator(
              onRefresh: () => _inbox.refresh(),
              child: _list(context, inbox),
            )
          : async.isLoading
              ? const Center(child: CircularProgressIndicator())
              : async.hasError
                  ? ErrorView(
                      error: async.error!,
                      onRetry: () => ref.invalidate(inboxProvider),
                    )
                  : const EmptyView(
                      icon: Icons.notifications_off_outlined,
                      title: 'No notifications here',
                      message:
                          'This needs your web login in Settings, and an ITFlow with the notification bell.',
                    ),
    );
  }

  Widget _list(BuildContext context, Inbox inbox) {
    final forYou = inbox.forYou;
    final other = inbox.everythingElse;
    final theme = Theme.of(context);
    final empty = inbox.items.isEmpty && !inbox.hasMore;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 64),
            child: EmptyView(
              icon: Icons.notifications_none,
              title:
                  inbox.all ? 'No notifications yet' : "You're all caught up",
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Semantics(
              header: true,
              child: Text('For you', style: theme.textTheme.titleMedium),
            ),
          ),
          if (forYou.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                inbox.all ? 'Nothing for you' : 'Nothing new for you',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          for (final row in forYou) _row(row),
          if (inbox.elseCount > 0) ...[
            const Divider(),
            Semantics(
              expanded: _elseOpen,
              child: ListTile(
                title: Text('Everything else (${inbox.elseCount})',
                    style: theme.textTheme.titleMedium),
                trailing:
                    Icon(_elseOpen ? Icons.expand_less : Icons.expand_more),
                onTap: () => setState(() => _elseOpen = !_elseOpen),
              ),
            ),
            if (_elseOpen)
              for (final row in other) _row(row),
          ],
          if (inbox.hasMore)
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('See all on the website'),
              onTap: () => _openWeb('/agent/notifications.php'),
            ),
        ],
      ],
    );
  }

  Widget _row(NoticeRow row) {
    final n = row.latest;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final detail = [
      if (row.items.length > 1) '${row.items.length} updates',
      ?n.client,
      if (!n.forYou) n.type,
    ].join(' · ');
    return Dismissible(
      key: ValueKey(n.id),
      direction:
          n.unread ? DismissDirection.horizontal : DismissDirection.none,
      // The list drops the row itself, and keeps it when showing all.
      confirmDismiss: (_) async {
        unawaited(_markRead(row));
        return false;
      },
      background: ColoredBox(
        color: theme.colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 2; i++)
                Icon(Icons.done, color: theme.colorScheme.onSecondaryContainer),
            ],
          ),
        ),
      ),
      child: Semantics(
        customSemanticsActions: {
          if (n.unread)
            const CustomSemanticsAction(label: 'Mark as read'): () =>
                _markRead(row),
        },
        child: ListTile(
          title: Text(
            n.text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: n.unread
                ? const TextStyle(fontWeight: FontWeight.w600)
                : TextStyle(color: muted),
          ),
          subtitle: detail.isEmpty ? null : Text(detail),
          trailing: n.time == null
              ? null
              : Text(_ago(n.time!),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          onTap: () => _open(row),
        ),
      ),
    );
  }
}
