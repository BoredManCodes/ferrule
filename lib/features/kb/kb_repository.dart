import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_response.dart';
import '../../core/api/itflow_client.dart';
import '../../core/api/itflow_web_client.dart';
import '../../core/api/providers.dart';
import '../../core/util.dart';
import '../ai/html_text.dart';

const kbVisibility = {
  'agents': 'Agents only',
  'clients': 'Clients',
  'public': 'Anyone',
};

const kbReviewMonths = {
  0: 'Never',
  3: 'Every 3 months',
  6: 'Every 6 months',
  12: 'Every year',
  24: 'Every 2 years',
};

List<int> _ids(dynamic v) =>
    v is List ? v.map(toInt).nonNulls.toList() : const [];

class KbArticle {
  final int id;
  final String title;
  final String summary;
  final String html;

  /// As written, or null for an article in rich text.
  final String? markdown;
  final int categoryId;
  final String? category;
  final bool published;
  final String visibility;
  final bool allClients;
  final List<int> clientTagIds;
  final List<int> clientIds;
  final int reviewMonths;
  final bool reviewDue;
  final DateTime? updatedAt;
  final String? updatedBy;
  final bool archived;
  final List<({int id, String name})> tags;

  KbArticle(Map<String, dynamic> r)
      : id = toInt(r['kb_article_id']) ?? 0,
        title = str(r['kb_article_title']) ?? '(untitled)',
        summary = str(r['kb_article_summary']) ?? '',
        html = '${r['kb_article_content'] ?? ''}',
        markdown = r['kb_article_markdown'] as String?,
        categoryId = toInt(r['kb_article_category_id']) ?? 0,
        category = str(r['kb_article_category_name']),
        published = str(r['kb_article_published_at']) != null,
        visibility = str(r['kb_article_visibility']) ?? 'agents',
        allClients = toBool(r['kb_article_all_clients']),
        clientTagIds = _ids(r['kb_article_client_tag_ids']),
        clientIds = _ids(r['kb_article_client_ids']),
        reviewMonths = toInt(r['kb_article_review_months']) ?? 0,
        reviewDue = toBool(r['kb_article_review_due']),
        updatedAt = toDate(r['kb_article_updated_at']) ??
            toDate(r['kb_article_created_at']),
        updatedBy = str(r['kb_article_updated_by_name']) ??
            str(r['kb_article_created_by_name']),
        archived = str(r['kb_article_archived_at']) != null,
        tags = [
          for (final t in (r['tags'] is List ? r['tags'] as List : const []))
            if (t is Map && toInt(t['tag_id']) != null)
              (id: toInt(t['tag_id'])!, name: '${t['tag_name'] ?? ''}'),
        ];

  late final String searchText =
      '$title $summary ${htmlToText(html)} ${tags.map((t) => t.name).join(' ')}'
          .toLowerCase();
}

/// What the form sends. [markdown] null leaves the text as it is.
class KbDraft {
  final String title;
  final String summary;
  final String? markdown;
  final int categoryId;
  final int reviewMonths;
  final bool published;
  final String visibility;
  final bool allClients;
  final List<int> clientTagIds;
  final List<int> clientIds;
  final List<int> tagIds;

  const KbDraft({
    required this.title,
    this.summary = '',
    this.markdown,
    this.categoryId = 0,
    this.reviewMonths = 12,
    this.published = true,
    this.visibility = 'agents',
    this.allClients = false,
    this.clientTagIds = const [],
    this.clientIds = const [],
    this.tagIds = const [],
  });

  Map<String, dynamic> toApi() => {
        'kb_article_title': title,
        'kb_article_summary': summary,
        'kb_article_markdown': ?markdown,
        'kb_article_category_id': categoryId,
        'kb_article_review_months': reviewMonths,
        'kb_article_published': published ? 1 : 0,
        'kb_article_visibility': visibility,
        if (visibility == 'clients') ...{
          'kb_article_all_clients': allClients ? 1 : 0,
          'kb_article_client_tag_ids': clientTagIds,
          'kb_article_client_ids': clientIds,
        },
        'tags': tagIds,
      };
}

class KbRepository {
  final ItflowClient api;
  final ItflowWebClient? web;
  const KbRepository(this.api, this.web);

  Future<List<Map<String, dynamic>>> _all(
      String module, Map<String, dynamic> query) async {
    const pageSize = 200;
    final out = <Map<String, dynamic>>[];
    while (true) {
      final resp = await api.get(module, 'read',
          query: {...query, 'limit': pageSize, 'offset': out.length});
      final rows = resp.rows;
      out.addAll(rows);
      if (rows.length < pageSize) return out;
    }
  }

  Never _explain(ApiException e) => throw e.statusCode == 404
      ? ApiException(
          "Your ITFlow server doesn't have this yet. Update ITFlow to use the Knowledge Base here.",
          statusCode: 404)
      : e;

  Future<List<KbArticle>> list() async {
    try {
      return [
        for (final r in await _all('kb_articles', {'archived': 1}))
          KbArticle(r),
      ];
    } on ApiException catch (e) {
      _explain(e);
    }
  }

  Future<KbArticle?> get(int id) async {
    final row =
        (await api.get('kb_articles', 'read', query: {'kb_article_id': id}))
            .row;
    return row == null ? null : KbArticle(row);
  }

  Future<Map<int, String>> categories() async => {
        for (final r in await _all('categories', {'kind': 'kb'}))
          ?toInt(r['category_id']): '${r['category_name'] ?? ''}',
      };

  Future<Map<int, String>> tags(String kind) async => {
        for (final r in await _all('tags', {'kind': kind}))
          ?toInt(r['tag_id']): '${r['tag_name'] ?? ''}',
      };

  Future<int> create(KbDraft d) async {
    final resp = await api.post('kb_articles', 'create', body: d.toApi());
    final id = resp.insertId;
    if (!resp.success || id == null) {
      throw ApiException(resp.message ?? "ITFlow didn't save the article.");
    }
    return id;
  }

  Future<void> update(int id, KbDraft d) async {
    final resp = await api.post('kb_articles', 'update',
        body: {'kb_article_id': id, ...d.toApi()});
    if (!resp.success) {
      throw ApiException(resp.message ?? "ITFlow didn't save the article.");
    }
  }

  /// Through the website's form, which notes it in the ticket's history.
  /// Returns null when ITFlow doesn't say which article it made.
  Future<int?> createFromTicket(int ticketId, KbDraft d) async {
    final to = await web!.postAgentForm({
      'add_kb_article': '1',
      'from_ticket_id': ticketId,
      'title': d.title,
      'summary': d.summary,
      'category_id': d.categoryId,
      'review_months': d.reviewMonths,
      'published': d.published ? 1 : 0,
      'visibility': d.visibility,
      'all_clients': d.allClients ? 1 : 0,
      'client_tag_ids[]': d.clientTagIds,
      'client_ids[]': d.clientIds,
      'tags_form': '1',
      'tags[]': d.tagIds,
      'format': 'markdown',
      'markdown': d.markdown ?? '',
    }, referer: web!.ticketUrl(ticketId));
    return int.tryParse(
        RegExp(r'kb_article_id=(\d+)').firstMatch(to ?? '')?.group(1) ?? '');
  }
}

final kbRepositoryProvider = Provider<KbRepository?>((ref) {
  final api = ref.watch(itflowClientProvider);
  return api == null
      ? null
      : KbRepository(api, ref.watch(itflowWebClientProvider));
});

Future<KbRepository> _repo(Ref ref) async {
  await ref.watch(credentialsProvider.future);
  final repo = ref.watch(kbRepositoryProvider);
  if (repo == null) throw StateError('Not signed in');
  return repo;
}

final kbArticlesProvider = FutureProvider.autoDispose<List<KbArticle>>(
    (ref) async => (await _repo(ref)).list());

final kbArticleProvider = FutureProvider.autoDispose
    .family<KbArticle?, int>((ref, id) async => (await _repo(ref)).get(id));

final kbCategoriesProvider = FutureProvider.autoDispose<Map<int, String>>(
    (ref) async => (await _repo(ref)).categories());

/// Tags by kind: kb_article or client.
final kbTagsProvider = FutureProvider.autoDispose
    .family<Map<int, String>, String>(
        (ref, kind) async => (await _repo(ref)).tags(kind));
