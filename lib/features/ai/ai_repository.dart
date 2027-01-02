// ITFlow's own AI tools. The server asks the AI provider and holds its key;
// this sends what the website's pages send and reads what they offer, so a
// button only shows where the website has the same one.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html_parser;

import '../../core/api/api_response.dart';
import '../../core/api/itflow_web_client.dart';
import '../../core/api/providers.dart';

/// What the website's editors are told about AI.
class AiEditorConfig {
  /// False when the page says AI is off, or off for this agent.
  final bool reword;
  final bool rewordTicket;
  final bool draft;

  /// Tone to what the website's menu calls it. Empty on older servers.
  final Map<String, String> tones;
  final List<String> languages;

  const AiEditorConfig({
    this.reword = true,
    this.rewordTicket = true,
    this.draft = false,
    this.tones = const {},
    this.languages = const [],
  });
}

AiEditorConfig parseAiEditorConfig(String page) {
  final m = RegExp(r'window\.itflowAi\s*=\s*(.*?);\s*</script>', dotAll: true)
      .firstMatch(page);
  // Older servers don't say. Their Reword may well work.
  if (m == null) return const AiEditorConfig();
  Object? json;
  try {
    json = jsonDecode(m.group(1)!);
  } catch (_) {
    return const AiEditorConfig();
  }
  if (json is! Map) {
    return const AiEditorConfig(reword: false, rewordTicket: false);
  }
  final tones = json['tones'];
  final languages = json['languages'];
  return AiEditorConfig(
    reword: json['reword'] == true,
    rewordTicket: json['rewordTicket'] == true,
    draft: json['draft'] == true,
    tones: tones is Map
        ? {for (final e in tones.entries) '${e.key}': '${e.value}'}
        : const {},
    languages: languages is List ? [for (final l in languages) '$l'] : const [],
  );
}

class TriageChange {
  final String field; // category or priority
  final String to;
  final String? now;
  const TriageChange(this.field, this.to, this.now);
}

class TriageSuggestion {
  final List<TriageChange> changes;
  final String? why;
  final bool canApply;
  const TriageSuggestion(this.changes, {this.why, this.canApply = true});
}

/// The AI tools the website offers on one ticket.
class TicketAi {
  final bool summary;
  final bool triage;
  final bool document;
  final bool kbArticle;
  final TriageSuggestion? suggestion;
  const TicketAi({
    this.summary = false,
    this.triage = false,
    this.document = false,
    this.kbArticle = false,
    this.suggestion,
  });

  bool get any => summary || triage || document || kbArticle;
}

String _tidy(String? s) => (s ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

TicketAi parseTicketAi(String page) {
  TriageSuggestion? suggestion;
  if (page.contains('data-ai-triage')) {
    final form = html_parser.parse(page).querySelector('form[data-ai-triage]');
    final changes = <TriageChange>[];
    for (final label
        in form?.querySelectorAll('[data-ai-triage-change]') ?? const []) {
      final field = label.attributes['data-ai-triage-change'] ?? '';
      final nowEl = label.querySelector('.small');
      final now = _tidy(nowEl?.text)
          .replaceAll(RegExp(r'^\(|\)$'), '')
          .replaceFirst(RegExp(r'^now '), '');
      nowEl?.remove();
      final to = _tidy(label.text)
          .replaceFirst(RegExp(r'^(Category|Priority)\s*'), '');
      if (field.isEmpty || to.isEmpty) continue;
      changes.add(TriageChange(
          field, to, now.isEmpty || now == 'none now' ? null : now));
    }
    if (changes.isNotEmpty) {
      final why = _tidy(form!.querySelector('[data-ai-triage-summary]')?.text);
      suggestion = TriageSuggestion(
        changes,
        why: why.isEmpty ? null : why,
        canApply:
            form.querySelector('button[name="apply_ticket_ai_triage"]') != null,
      );
    }
  }
  return TicketAi(
    summary: page.contains('modals/ticket/ticket_summary.php'),
    triage: page.contains('triage_ticket_ai='),
    document: page.contains('modals/ticket/ticket_document.php'),
    kbArticle: page.contains('modals/kb/kb_article_from_ticket.php'),
    suggestion: suggestion,
  );
}

/// A ticket written up by AI, to read through before it's kept.
class WriteUp {
  final String title;
  final String description;
  final String html;

  /// [html] as Markdown, or null if the server can't turn it into that.
  final String? markdown;

  /// How many passwords and keys were left out.
  final int removed;
  const WriteUp({
    required this.title,
    required this.description,
    required this.html,
    this.markdown,
    this.removed = 0,
  });
}

class AiReview {
  final String verdict; // good, needs work or out of date
  final String summary;
  final List<({String severity, String text})> findings;
  final int secrets;
  const AiReview({
    required this.verdict,
    required this.summary,
    required this.findings,
    this.secrets = 0,
  });

  factory AiReview.fromJson(Map<String, dynamic> j) => AiReview(
        verdict: '${j['verdict'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        secrets: int.tryParse('${j['secrets'] ?? 0}') ?? 0,
        findings: [
          for (final f in (j['findings'] is List ? j['findings'] as List : const []))
            if (f is List && f.length >= 2)
              (severity: '${f[0]}', text: '${f[1]}'),
        ],
      );
}

class AiRepository {
  final ItflowWebClient web;
  const AiRepository(this.web);

  static String _html(Map<String, dynamic> answer) {
    final html = '${answer['html'] ?? ''}';
    if (html.trim().isEmpty) {
      throw ApiException('The AI answered with nothing. Try again.');
    }
    return html;
  }

  Future<String> summary(int ticketId) async =>
      _html(await web.askAi('ai_ticket_summary', {'ticket_id': ticketId}));

  Future<void> saveSummaryNote(int ticketId, String html) =>
      web.postAgentForm({
        'add_ticket_ai_note': '1',
        'ticket_id': ticketId,
        'note': html,
      }, referer: web.ticketUrl(ticketId));

  /// [type] is who reads it: internal, public or email.
  Future<String> draft(int ticketId, {String notes = '', required String type}) async =>
      _html(await web.askAi(
        'ai_ticket_draft',
        {'ticket_id': ticketId, 'notes': notes, 'type': type},
        json: true,
      ));

  Future<void> triage(int ticketId) => web.agentGetAction(
      {'triage_ticket_ai': ticketId},
      referer: web.ticketUrl(ticketId));

  Future<void> applyTriage(int ticketId, Iterable<String> fields) =>
      web.postAgentForm({
        'apply_ticket_ai_triage': '1',
        'ticket_id': ticketId,
        'apply[]': fields.toList(),
      }, referer: web.ticketUrl(ticketId));

  Future<void> dismissTriage(int ticketId) => web.postAgentForm({
        'dismiss_ticket_ai_triage': '1',
        'ticket_id': ticketId,
      }, referer: web.ticketUrl(ticketId));

  Future<String> briefing(int clientId, int days) async => _html(await web
      .askAi('ai_client_briefing', {'client_id': clientId, 'days': days}));

  Future<WriteUp> ticketDocument(int ticketId) =>
      _writeUp('ai_ticket_document', ticketId);

  Future<WriteUp> ticketArticle(int ticketId) =>
      _writeUp('ai_ticket_kb_article', ticketId);

  Future<WriteUp> _writeUp(String what, int ticketId) async {
    final a = await web.askAi(what, {'ticket_id': ticketId});
    final html = _html(a);
    String? markdown;
    try {
      markdown = await web.htmlToMarkdown(html);
    } on ApiException catch (_) {
      // Before ITFlow had Markdown documents.
    }
    return WriteUp(
      title: '${a['title'] ?? ''}',
      description: '${a['description'] ?? ''}',
      html: html,
      markdown: markdown,
      removed: int.tryParse('${a['removed'] ?? 0}') ?? 0,
    );
  }

  /// Where the website would keep a document written from this ticket.
  Future<({int clientId, int assetId})> documentPlace(int ticketId) async {
    final doc = html_parser.parse(await web.fetchModalHtml(
        'agent/modals/ticket/ticket_document.php',
        query: {'ticket_id': ticketId}));
    int field(String name) =>
        int.tryParse(
            doc.querySelector('input[name="$name"]')?.attributes['value'] ??
                '') ??
        0;
    final client = field('client_id');
    if (client == 0) {
      throw ApiException('This ticket has no client to keep the document with.');
    }
    return (clientId: client, assetId: field('asset'));
  }

  Future<void> saveDocument({
    required int clientId,
    required String name,
    String description = '',
    String? markdown,
    String html = '',
    int assetId = 0,
    int fromTicketId = 0,
  }) =>
      web.postAgentForm({
        'add_document': '1',
        'client_id': clientId,
        'name': name,
        'description': description,
        'folder': 0,
        if (assetId > 0) 'asset': assetId,
        if (fromTicketId > 0) 'from_ticket_id': fromTicketId,
        if (markdown != null) ...{
          'format': 'markdown',
          'markdown': markdown,
        } else
          'content': html,
      });

  Future<AiReview> reviewDocument(int id) async => AiReview.fromJson(
      await web.askAi('ai_document_review', {'document_id': id}));

  Future<AiReview> reviewArticle(int id) async => AiReview.fromJson(
      await web.askAi('ai_kb_article_review', {'kb_article_id': id}));
}

final aiRepositoryProvider = Provider<AiRepository?>((ref) {
  final web = ref.watch(itflowWebClientProvider);
  return web == null ? null : AiRepository(web);
});

/// Kept for as long as the login is: it's the same on every page.
final aiEditorConfigProvider = FutureProvider<AiEditorConfig?>((ref) async {
  final web = ref.watch(itflowWebClientProvider);
  if (web == null) return null;
  try {
    return parseAiEditorConfig(await web.fetchAgentHtml('index.php'));
  } catch (_) {
    return const AiEditorConfig();
  }
});

final ticketAiProvider =
    FutureProvider.autoDispose.family<TicketAi, int>((ref, id) async {
  final web = ref.watch(itflowWebClientProvider);
  if (web == null) return const TicketAi();
  return parseTicketAi(await web
      .fetchAgentHtml('agent/ticket.php', query: {'ticket_id': id}));
});

Future<bool> _offers(
    Ref ref, String page, Map<String, dynamic> query, String modal) async {
  final web = ref.watch(itflowWebClientProvider);
  if (web == null) return false;
  return (await web.fetchAgentHtml(page, query: query)).contains(modal);
}

final documentReviewOfferedProvider = FutureProvider.autoDispose
    .family<bool, ({int id, int clientId})>((ref, k) => _offers(
        ref,
        'agent/document.php',
        {'client_id': k.clientId, 'document_id': k.id},
        'modals/document/document_review.php'));

final articleReviewOfferedProvider = FutureProvider.autoDispose
    .family<bool, int>((ref, id) => _offers(ref, 'agent/kb_article.php',
        {'kb_article_id': id}, 'modals/kb/kb_article_review.php'));

final briefingOfferedProvider = FutureProvider.autoDispose
    .family<bool, int>((ref, id) => _offers(ref, 'agent/client_overview.php',
        {'client_id': id}, 'modals/client/client_briefing.php'));
