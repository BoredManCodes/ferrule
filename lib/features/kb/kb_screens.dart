import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_response.dart';
import '../../core/api/providers.dart';
import '../../core/list_filters.dart';
import '../../core/widgets.dart';
import '../ai/ai_repository.dart';
import '../ai/ai_sheets.dart';
import '../files/file_actions.dart';
import '../tickets/ticket_html.dart';
import 'kb_repository.dart';

class KbScreen extends ConsumerStatefulWidget {
  const KbScreen({super.key});

  @override
  ConsumerState<KbScreen> createState() => _KbScreenState();
}

class _KbScreenState extends ConsumerState<KbScreen> {
  String _q = '';
  bool _showArchived = false;
  FilterPicks _picks = {};

  static final _filters = [
    ListFilter<KbArticle>('Category', (a) => [a.category ?? 'No category']),
    ListFilter<KbArticle>('Tag', (a) => a.tags.map((t) => t.name)),
    ListFilter<KbArticle>('Who can read it', (a) => [kbVisibility[a.visibility]]),
    ListFilter<KbArticle>(
        'Status',
        (a) => [
              a.published ? 'Published' : 'Draft',
              if (a.reviewDue) 'Review due',
            ]),
  ];

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(kbArticlesProvider);
    final words = _q.split(' ').where((w) => w.isNotEmpty);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Knowledge Base'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(kbArticlesProvider),
          ),
        ],
      ),
      floatingActionButton: async.hasValue
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/kb/new'),
              icon: const Icon(Icons.add),
              label: const Text('New Article'),
            )
          : null,
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          error: errorText(e),
          onRetry: () => ref.invalidate(kbArticlesProvider),
        ),
        data: (rows) {
          final shown = [
            for (final a in rows)
              if ((_showArchived || !a.archived) &&
                  passesFilters(a, _filters, _picks) &&
                  words.every(a.searchText.contains))
                a,
          ];
          return Column(
            children: [
              SearchFilterBar<KbArticle>(
                hint: 'Search articles…',
                onSearch: (v) => setState(() => _q = v.toLowerCase()),
                filters: _filters,
                rows: rows,
                picks: _picks,
                onPicks: (v) => setState(() => _picks = v),
              ),
              if (_showArchived || rows.any((a) => a.archived))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(children: [
                    ShowArchivedChip(
                      selected: _showArchived,
                      onSelected: (v) => setState(() => _showArchived = v),
                    ),
                  ]),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: shown.isEmpty
                    ? EmptyView(
                        icon: Icons.menu_book_outlined,
                        title: rows.isEmpty
                            ? 'No articles yet'
                            : 'No articles match',
                      )
                    : RefreshIndicator(
                        onRefresh: () async =>
                            ref.invalidate(kbArticlesProvider),
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 88),
                          itemCount: shown.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) => _ArticleTile(shown[i]),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _about(KbArticle a) => [
      if (!a.published) 'Draft',
      ?a.category,
      kbVisibility[a.visibility] ?? a.visibility,
      if (a.reviewDue) 'Review due',
    ].join(' · ');

class _ArticleTile extends StatelessWidget {
  final KbArticle a;
  const _ArticleTile(this.a);

  @override
  Widget build(BuildContext context) => ListTile(
        leading: CircleAvatar(
          child: Icon(a.published
              ? Icons.menu_book_outlined
              : Icons.edit_note_outlined),
        ),
        title: Text(a.title),
        subtitle: Text(
          [if (a.summary.isNotEmpty) a.summary, _about(a)].join('\n'),
        ),
        trailing: a.archived
            ? const ArchivedBadge()
            : const Icon(Icons.chevron_right),
        onTap: () => context.push('/kb/${a.id}'),
      );
}

class KbArticleScreen extends ConsumerWidget {
  final int id;
  const KbArticleScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(kbArticleProvider(id));
    final a = async.value;
    final ai = ref.watch(aiRepositoryProvider);
    final canReview =
        ref.watch(articleReviewOfferedProvider(id)).value ?? false;
    final root =
        ref.watch(credentialsProvider).value?.instanceUrl ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(a?.title ?? 'Article'),
        actions: [
          if (ai != null && canReview)
            IconButton(
              tooltip: 'Review with AI',
              icon: const Icon(Icons.auto_awesome),
              onPressed: () =>
                  showAiReview(context, () => ai.reviewArticle(id)),
            ),
          if (a != null && !a.archived)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push('/kb/$id/edit'),
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(kbArticleProvider(id)),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          error: errorText(e),
          onRetry: () => ref.invalidate(kbArticleProvider(id)),
        ),
        data: (a) {
          if (a == null) {
            return const EmptyView(
                icon: Icons.search_off, title: 'Article not found');
          }
          final text = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(a.title, style: text.headlineSmall),
              if (a.summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(a.summary, style: text.bodyLarge),
              ],
              const SizedBox(height: 8),
              Text(
                [
                  _about(a),
                  if (a.updatedAt != null)
                    'Updated ${DateFormat.yMMMd().format(a.updatedAt!)}${a.updatedBy == null ? '' : ' by ${a.updatedBy}'}',
                ].join('\n'),
                style: text.bodySmall,
              ),
              if (a.tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in a.tags)
                      Chip(
                        label: Text(t.name),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
              const Divider(height: 32),
              if (a.html.trim().isEmpty)
                const Text('Nothing written yet')
              else
                TicketHtml(
                  html: withServerAddresses(a.html, root),
                  padding: EdgeInsets.zero,
                  what: 'article',
                ),
            ],
          );
        },
      ),
    );
  }
}

/// ITFlow writes the pictures and links it keeps itself as /uploads/...,
/// which means nothing outside the website.
String withServerAddresses(String html, String root) {
  final base = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
  return html.replaceAllMapped(
    RegExp(r'''\b(src|href)=(["'])/(?!/)'''),
    (m) => '${m[1]}=${m[2]}$base/',
  );
}

/// Why a rich text article's words can't be changed here, if they can't.
typedef LoadedText = ({String? markdown, String? problem});

/// An article's text to edit. Rich text is turned into Markdown by ITFlow,
/// which needs the web login.
Future<LoadedText> loadKbText(KbArticle a, WidgetRef ref) async {
  if (a.markdown != null) return (markdown: a.markdown, problem: null);
  if (a.html.trim().isEmpty) return (markdown: '', problem: null);
  final web = ref.read(itflowWebClientProvider);
  if (web == null) {
    return (
      markdown: null,
      problem:
          'This article was written in rich text. Add your agent email and password in Settings to change its words here.'
    );
  }
  try {
    return (markdown: await web.htmlToMarkdown(a.html), problem: null);
  } on ApiException catch (e) {
    return (
      markdown: null,
      problem: "Its words can't be changed here. ${e.message}"
    );
  }
}
