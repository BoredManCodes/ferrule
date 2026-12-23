import 'package:ferrule/core/api/itflow_web_client.dart';
import 'package:ferrule/features/banners/agent_banners.dart';
import 'package:ferrule/features/tickets/reply_model.dart';
import 'package:flutter_test/flutter_test.dart';

// Markup as ITFlow 26.11.9 renders it.
const _bannersHtml = '''
<div class="itflow-agent-banner is-danger d-flex align-items-start d-print-none" data-agent-banner="4" role="alert"><i class="fas fa-fw fa-exclamation-circle itflow-agent-banner-icon"></i><div class="min-w-0 flex-grow-1"><div class="itflow-agent-banner-title">Office closed Friday</div></div></div><div class="itflow-agent-banner is-warning alert alert-warning gap-2 d-flex align-items-start d-print-none" data-agent-banner="3" role="status"><i class="fas fa-fw fa-exclamation-triangle itflow-agent-banner-icon"></i><div class="min-w-0 flex-grow-1"><div class="itflow-agent-banner-title">On credit hold<span class="itflow-agent-banner-for">ITFlow Development Inc</span></div><div class="itflow-agent-banner-body">No work without approval from <a href="https://example.com">https://example.com</a></div></div><button type="button" class="btn-close" data-agent-banner-hide="3" aria-label="Hide"></button></div>
<div class="dropdown-menu">
<a class="dropdown-item ajax-modal" href="#" data-modal-url="modals/agent_banner/agent_banner_add.php?client_id=1">New Banner</a>
<a class="dropdown-item ajax-modal small" href="#" data-modal-url="modals/agent_banner/agent_banner_edit.php?id=3&client_id=1"><span class="itflow-announcement-dot is-warning me-2 ms-1"></span>On credit hold            </a>
<a class="dropdown-item ajax-modal small" href="#" data-modal-url="modals/agent_banner/agent_banner_edit.php?id=5&client_id=1"><span class="itflow-announcement-dot is-info me-2 ms-1"></span>Audit next week <span class="text-body-secondary">(scheduled)</span></a>
</div>
''';

void main() {
  formDefaultsTests();
  test('banners showing on a client page', () {
    final st = parseClientBannerState(_bannersHtml);
    expect(st.canEdit, isTrue);
    expect(st.showing.map((b) => b.id), [4, 3]);
    final urgent = st.showing.first;
    expect(urgent.tone, BannerTone.danger);
    expect(urgent.hideable, isFalse);
    expect(urgent.clientName, isNull);
    final warn = st.showing[1];
    expect(warn.title, 'On credit hold');
    expect(warn.clientName, 'ITFlow Development Inc');
    expect(warn.hideable, isTrue);
    expect(warn.bodyHtml, contains('example.com'));
    expect(st.clientBanners.map((b) => b.id), [3, 5]);
    expect(st.clientBanners[1].title, 'Audit next week');
    expect(st.clientBanners[1].status, 'Scheduled');
  });

  test('reply statuses from the Send menu (26.12)', () {
    String page(int current, String name, int stays) => '''
<input type="hidden" name="status" id="ticket_reply_status" value="" data-stays="$stays">
<div data-send-status-menu>
<button data-send-status="3" data-send-status-name="On Hold"><span>On Hold</span></button>
<button data-send-status="7" data-send-status-name="Waiting on parts"><span>x</span></button></div>
<span data-ticket-status-for="9" data-status-id="$current"> <button>$name</button> </span>''';
    expect(ItflowWebClient.parseReplyStatuses(page(6, 'With vendor', 6)), [
      (id: 6, name: 'With vendor', selected: true),
      (id: 3, name: 'On Hold', selected: false),
      (id: 7, name: 'Waiting on parts', selected: false),
    ]);
    // A New ticket's reply makes it Open.
    expect(ItflowWebClient.parseReplyStatuses(page(1, 'New', 2)).first,
        (id: 2, name: 'Open', selected: true));
  });

  test('reply statuses from the older dropdown', () {
    expect(
        ItflowWebClient.parseReplyStatuses(
            '<select id="ticket_reply_status"><option value="2" selected>Open</option><option value="4">Resolved</option></select>'),
        [
          (id: 2, name: 'Open', selected: true),
          (id: 4, name: 'Resolved', selected: false),
        ]);
  });

  test('conversation markup (26.12)', () {
    String reply(int id, String tone, String group, String meta) => '''
<article class="ticket-msg ticket-reply ticket-msg-$tone" id="reply-$id" data-reply-group="$group">
<div class="ticket-msg-head"><span class="ticket-msg-name">Sam Tech</span>
<span class="ticket-msg-when" title="Written Dec 20, 2026 9:00 AM - edited Dec 21, 2026 1:00 PM"><span data-time-ago="1">2 days ago</span> <em>(edited)</em></span></div>
$meta<div class="ticket-msg-body prettyContent"><p>Body $id</p></div></article>''';
    final r = ItflowWebClient.parseReplies(
        '<article class="ticket-msg ticket-msg-request" data-reply-group="request"></article>'
        '${reply(12, 'internal', 'internal', '<div class="ticket-msg-meta"><span title="Time worked"><i></i>1h 5m</span></div>')}'
        '${reply(11, 'client', 'public', '')}${reply(10, 'email', 'public', '')}');
    expect(r.map((x) => x.id), [12, 11, 10]);
    expect(r.map((x) => x.type),
        [ReplyType.internal, ReplyType.client, ReplyType.public]);
    expect(r.first.authorName, 'Sam Tech');
    expect(r.first.timeWorked, '1h 5m');
    expect(r.first.createdAgo, '2 days ago');
    expect(r.first.createdAtRaw, 'Dec 20, 2026 9:00 AM');
    expect(r.first.bodyHtml, contains('Body 12'));
    expect(r[1].timeWorked, isNull);
  });

  test('admin banner list, old and new columns', () {
    String row(String attr, String extra) => '''
<table><tr $attr="8"><td><span class="itflow-announcement-dot is-danger"></span>
<a data-modal-url="/agent/modals/agent_banner/agent_banner_edit.php?id=8">Closed</a>
<span class="badge rounded-pill text-bg-success">Showing</span></td>$extra
<td>Every client</td><td>Dec 1</td><td>Until archived</td><td></td></tr></table>''';
    for (final html in [
      row('data-agent-banner-row', ''),
      row('data-announcement-row', '<td>Agents</td>'),
    ]) {
      final b = parseAdminBannerList(html).single;
      expect(b.id, 8);
      expect(b.title, 'Closed');
      expect(b.tone, BannerTone.danger);
      expect(b.status, 'Showing');
      expect(b.forWho, 'Every client');
      expect(b.when, 'Dec 1 → Until archived');
    }
  });

  test('no banners on an older server', () {
    final st = parseClientBannerState('<html><body>nothing</body></html>');
    expect(st.canEdit, isFalse);
    expect(st.showing, isEmpty);
  });

  test('banner form', () {
    const html = '''
<input type="hidden" name="csrf_token" value="x">
<input type="text" name="title" value="On credit hold">
<textarea name="body">Call Sam</textarea>
<select name="tone"><option value="info">Notice</option><option value="warning" selected>Heads up</option><option value="danger">Urgent</option></select>
<input type="hidden" name="client_id" value="1">
<input type="datetime-local" name="starts_at" value="2026-11-18T09:00">
<input type="datetime-local" name="ends_at" value="">
<a class="btn" href="/agent/post.php?archive_agent_banner=3&csrf_token=x">Archive</a>''';
    final f = parseBannerForm(html, id: 3);
    expect(f.title, 'On credit hold');
    expect(f.body, 'Call Sam');
    expect(f.tone, 'warning');
    expect(f.tones.length, 3);
    expect(f.clientId, 1);
    expect(f.clientFixed, isTrue);
    expect(f.startsAt, '2026-11-18T09:00');
    expect(f.archived, isFalse);
  });

  test('flash errors, new and old markup', () {
    expect(
      ItflowWebClient.flashErrorFrom(
          '<div id="itflowFlashToast" class="toast show itflow-toast text-bg-danger border-0"><div class="toast-body">Pick one of your <strong>vendors</strong></div></div>'),
      'Pick one of your vendors',
    );
    expect(
      ItflowWebClient.flashErrorFrom(
          '<div id="itflowFlashToast" class="toast show text-bg-success"><div class="toast-body">Saved</div></div>'),
      isNull,
    );
    expect(
      ItflowWebClient.flashErrorFrom(
          'toastr["error"]("Invalid \\"amount\\"")'),
      r'Invalid \"amount\"',
    );
    expect(ItflowWebClient.flashErrorFrom('<p>plain page</p>'), isNull);
  });

  test('reply from the API', () {
    final r = ticketReplyFromApi({
      'ticket_reply_id': '7',
      'ticket_reply': '<p>hi</p>',
      'ticket_reply_type': 'Internal',
      'ticket_reply_time_worked': '00:05:00',
      'ticket_reply_created_at': '2026-11-18 09:00:00',
      'ticket_reply_by_name': 'Develop User',
    });
    expect(r.id, 7);
    expect(r.type, ReplyType.internal);
    expect(r.authorInitials, 'DU');
    expect(r.hasTimeWorked, isTrue);
    expect(r.createdAgo, 'Nov 18, 9:00 AM');
  });
}

void formDefaultsTests() {
  test('form defaults take what the form would post', () {
    const html = '''
<form><input type="hidden" name="csrf_token" value="abc">
<input type="text" name="scope" value="">
<input type="checkbox" name="send" value="1">
<input type="checkbox" name="keep" value="1" checked>
<select name="category"><option value="0">- None -</option><option value="7" selected>Support</option></select>
<select name="currency"><option value="AUD">AUD</option><option value="USD">USD</option></select>
<textarea name="note">hello</textarea>
<button type="submit" name="add_invoice">Create</button></form>''';
    final f = ItflowWebClient.formDefaults(html);
    expect(f['csrf_token'], 'abc');
    expect(f['scope'], '');
    expect(f.containsKey('send'), isFalse);
    expect(f['keep'], '1');
    expect(f['category'], '7');
    expect(f['currency'], 'AUD');
    expect(f['note'], 'hello');
    expect(f.containsKey('add_invoice'), isFalse);
  });

  test('invoice id from a post redirect', () {
    expect(ItflowWebClient.invoiceIdFromLocation('invoice.php?invoice_id=42'), 42);
    expect(ItflowWebClient.invoiceIdFromLocation('/agent/invoice.php?client_id=3&invoice_id=9#items'), 9);
    expect(ItflowWebClient.invoiceIdFromLocation('invoices.php'), isNull);
    expect(ItflowWebClient.invoiceIdFromLocation(null), isNull);
  });
}
