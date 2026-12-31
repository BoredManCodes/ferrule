# Notification Inbox Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show ITFlow's own notifications in Ferrule, with a dot only for things meant for you.

**Architecture:** `ItflowWebClient` reads and marks the website's bell feed. Pure functions in `notice.dart` parse, sort into groups and fold. One Riverpod notifier holds the list and decides when to refresh; the bell and the inbox screen only draw it.

**Tech Stack:** Flutter, flutter_riverpod 3, go_router, dio, html, shared_preferences. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-31-notification-inbox-design.md`

## Global Constraints

- No timer, no background work, no notification permission, no count on the bell, no new navigation item.
- Coming back to the app refreshes after 5 minutes or more, and never starts a sign-in.
- With only an API key, or no feed on the server, the bell is hidden.
- A failed refresh keeps the last list.
- Don't touch `lib/features/shell/app_shell.dart` or the other files with uncommitted work (`git status`).
- No em dashes in any text the app shows, or in CHANGELOG.md.
- Don't commit during the tasks. The message is shown to Trent first and committed once, in Task 5. No co-author line.

## Review Focus

- Two sign-ins at once on Home with 2FA on: one code prompt, not two. (Task 2)
- Session expired while the app was away: list stays, no prompt. (Tasks 2, 3)
- 20 newer backup notices: an older ticket assignment still shows and lights the dot. (Task 3)
- Signing out and into another server with lower notification ids: the dot still works. (Task 3)
- Marking read fails (offline): the row comes back and the person is told. (Tasks 3, 4)

---

### Task 1: Notice model, groups and folding

**Files:** Create `lib/features/notifications/notice.dart`; Test `test/notice_test.dart`

**Interfaces, produces:**

```dart
class Notice {
  final int id; final String type, text; final String? url, client;
  final bool unread; final DateTime? time;
  bool get forYou;
  int? get ticketId;            // ticket_id from url
  Notice copyWith({bool? unread});
}
class NoticeRow { final List<Notice> items; Notice get latest; List<int> get ids; }
({int unreadCount, List<Notice> items})? parseNoticeFeed(Object? body); // null: not the feed
List<Notice> parseNoticePage(String html);
List<NoticeRow> foldNotices(Iterable<Notice> items);                    // newest first
```

- [ ] **Step 1: Failing tests.** Feed item keys: `id, type, text, url, client, client_id, unread, time (ISO 8601), time_full, icon, tone`. `parseNoticeFeed` takes a Map or a JSON string; HTML, `''`, and a Map without `items` or `unread_count` give null.

`forYou`:

| type | text | forYou |
|---|---|---|
| Ticket | Ticket TCK-1 - Subject: New ticket printer has been assigned to you by Sam | true |
| Ticket | Sam replied to Ticket TCK-1 - Subject: VPN that is assigned to you | true |
| Ticket | Sam needs your approval for ticket TCK-1 task Swap disk | true |
| Ticket | New ticket: web01 is down | true |
| Ticket | Some wording ITFlow adds later | true |
| Recurring Ticket | 2 recurring tickets have been assigned to you by Sam | true |
| Project | You now manage Office move | true |
| Ticket | New ticket from Example Co: Printer jam | false |
| Ticket | New ticket via email from Pat: Printer jam | false |
| Ticket | Email parser: a@example.com attempted to re-open ticket TCK-1 | false |
| Ticket | Ticket TCK-1 was reopened from its guest link - VPN | false |
| Ticket SLA, Pending Tickets, Feedback, Backup, Invoice Paid | anything | false |

`foldNotices`: three unread for ticket 7 make one row whose `latest` is the highest id and `ids` has all three; read items, items with no ticket, and a For you and an Everything else item on the same ticket never join.

`parseNoticePage`: two `.itflow-notify-item` rows give id from `data-id`, unread from `is-unread`, type, text, client, `time[datetime]`, and url; `data-no-link` gives a null url. A page with none gives `[]`.

- [ ] **Step 2:** `flutter test test/notice_test.dart`. Expected: fails to compile.
- [ ] **Step 3: Implement.** The rule for the three types is these patterns, in order: `^New ticket: .+ is down$` is for you; `^New ticket\b`, `^Email parser:` and `^Ticket \S+ was reopened from its guest link` are not; the rest are.
- [ ] **Step 4:** Same command. Expected: all pass.

### Task 2: Reading and marking through the web login

**Files:** Modify `lib/core/api/itflow_web_client.dart` (after `rewordText`); Test `test/notice_client_test.dart`

**Interfaces, produces:**

```dart
bool get signedIn;
/// Raw reply, or null when the server has no feed.
Future<Object?> fetchNoticeFeed({bool all = false, bool allowSignIn = true});
Future<String> fetchTicketNoticePage();   // fetchAgentHtml('agent/notifications.php', query: {'type': 'Ticket'})
Future<void> markNotices(List<int> ids, {required bool read});
Future<void> markAllNoticesRead();
```

- [ ] **Step 1: Failing tests** with a fake `HttpClientAdapter`, as in `test/mfa_login_test.dart`:
  - feed is a GET to `/agent/ajax.php?notifications_feed=1`, plus `view=all` when asked
  - 200 with HTML or an empty body returns null
  - redirect to `login.php` signs in once and retries
  - the same redirect with `allowSignIn: false` throws `ApiException`, and login gets no request; so does calling it before any sign-in
  - `fetchNoticeFeed` and `fetchAgentHtml` started together on a 2FA account prompt once
  - mark posts `notifications_mark=1`, `state=read` or `unread`, `ids[]` once per id, and `csrf_token`; mark all posts `all=1` with no ids
  - a mark reply that isn't JSON with `unread_count` gets a new CSRF token and one retry, then throws `ApiException`
  - marking an empty list sends nothing
- [ ] **Step 2:** `flutter test test/notice_client_test.dart`. Expected: fails to compile.
- [ ] **Step 3: Implement.** Build a new `FormData` for the retry; it can't be sent twice.
- [ ] **Step 4:** Run it again with `test/mfa_login_test.dart`. Expected: all pass.

### Task 3: Inbox state

**Files:** Create `lib/features/notifications/inbox_controller.dart`; Modify `lib/core/api/providers.dart` (`logout`); Test `test/inbox_controller_test.dart`

**Interfaces, consumes:** Tasks 1 and 2. **Produces:**

```dart
class Inbox {
  final List<Notice> items; final int unreadCount; final int seenId; final bool all;
  List<NoticeRow> get forYou, everythingElse;
  int get elseCount;   // unread view: unreadCount minus unread For you items; all view: items in that group
  bool get dot;        // an unread For you item with id > seenId
}
final inboxProvider = AsyncNotifierProvider<InboxController, Inbox?>(InboxController.new); // null: no bell
class InboxController {
  Future<void> refresh({bool allowSignIn = true});
  Future<void> onResume({DateTime? now});
  Future<void> showAll(bool all);
  Future<void> markSeen();                          // seenId = highest loaded id
  Future<void> mark(List<int> ids, {required bool read});
  Future<void> markAllRead();
}
```

- [ ] **Step 1: Failing tests**, overriding `itflowWebClientProvider` with a fake client:
  - no web client, or no feed: value is null
  - 20 Backup items with `unread_count` 23 also reads the ticket page; its unread assignment is in `forYou`, `dot` is true, and nothing is listed twice
  - `unread_count` equal to the items returned: the ticket page isn't read
  - the ticket page failing still shows the feed
  - `markSeen` clears `dot`, and it stays clear in a new container; a newer For you item lights it, a newer Backup doesn't
  - `onResume` does nothing at 4 min 59 s, refreshes at 5 min, and passes `allowSignIn: false`
  - a refresh that throws keeps the items; the first load throwing gives an `AsyncError`
  - `mark` changes the list before the reply; on failure it puts the list back and rethrows
  - in the all view, marked items stay and become read; in the unread view they leave
  - `logout()` removes `inbox.seenId`
- [ ] **Step 2:** `flutter test test/inbox_controller_test.dart`. Expected: fails to compile.
- [ ] **Step 3: Implement.** `seenId` is the SharedPreferences int `inbox.seenId`, 0 when absent. `build()` awaits `credentialsProvider.future`, watches `itflowWebClientProvider`, and owns an `AppLifecycleListener(onResume: onResume)` like `play_update.dart`. Give the provider `retry: (_, _) => null`, or a cancelled 2FA prompt comes back by itself. Ignore a refresh reply that lands after a newer refresh or a mark.
- [ ] **Step 4:** Same command. Expected: all pass.

### Task 4: Bell and inbox screen

**Files:** Create `lib/features/notifications/inbox_bell.dart`, `lib/features/notifications/inbox_screen.dart`; Modify `lib/features/dashboard/dashboard_screen.dart` (actions at line 49, `onRefresh`), `lib/core/router.dart` (beside `/timer`); Test `test/inbox_screen_test.dart`

**Interfaces, consumes:** `inboxProvider`, `appRouteFor(String)` from `itflow_dashboard.dart`. **Produces:** `InboxBell`, `InboxScreen`, route `/notifications`, `Uri? noticeWebUri(String root, String url)`.

- [ ] **Step 1: Failing widget tests:**
  - bell: absent for null; `Badge` with no label when `dot`; tooltip "Notifications", or "Notifications, new for you" with the dot; shown without a dot when the first load failed
  - headings "For you" and "Everything else (12)"; the second is closed at first and opens on tap
  - a folded row shows the newest text, "3 updates", the client and how long ago ("10m", "1h", "3d")
  - tapping a ticket row marks all its ids and opens `/tickets/7`; tapping a project row opens the website; a row with no url is only marked
  - swiping marks read and shows "Marked as read" with Undo, which marks the same ids unread
  - a failed mark puts the row back and shows "Couldn't update ITFlow"
  - menu: "Show all" or "Show unread only", and "Mark all as read"
  - nothing unread shows "You're all caught up"; a failed first load shows the error and Retry
  - when `unreadCount` is above the items loaded, the last row is "See all on the website" and opens `agent/notifications.php`
  - opening the screen calls `markSeen`; pull to refresh calls `refresh`
  - `noticeWebUri('https://a.test', '/agent/project.php?project_id=1')` resolves; `https://evil.test/x`, `//evil.test/x` and `javascript:x` give null
- [ ] **Step 2:** `flutter test test/inbox_screen_test.dart`. Expected: fails to compile.
- [ ] **Step 3: Implement.** Bell goes just before Settings. Home's `onRefresh` also calls `inboxProvider.notifier.refresh()`. Show text with `Text`, never as HTML. Each row needs a "Mark as read" semantic action, since a screen reader can't swipe.
- [ ] **Step 4:** Same command, then `flutter test` and `flutter analyze`. Expected: all pass, no new analyzer issues.

### Task 5: Live check, notes and commit

**Files:** Modify `test/live/dev_server_test.dart`, `CHANGELOG.md`; check `PRIVACY.md`

- [ ] **Step 1:** Live test "notifications": create a ticket through the API, find its "New ticket via API" notice in the feed, mark it read, check the website's unread page no longer has its `data-id` and `view=all` does, then mark it unread and check it's back.
- [ ] **Step 2:** Update ITFlow on `ssh debian` to the latest develop, then run `FERRULE_LIVE=1 FERRULE_LIVE_URL=<debian url> flutter test test/live/dev_server_test.dart` with that server's login. Expected: pass. Never print the password.
- [ ] **Step 3:** Run the app against debian. Check phone and tablet widths, light and dark, large text, and that the dot clears after opening.
- [ ] **Step 4:** Opening the inbox is counted as `screen:/notifications` for people who share usage. Read PRIVACY.md; change it only if it lists screens by name.
- [ ] **Step 5:** Add to CHANGELOG.md under a new `## Unreleased` heading: "Notifications from ITFlow, under the bell on Home. A dot shows when there's something for you, such as a ticket assigned to you." The version changes when Trent asks for a build.
- [ ] **Step 6:** Show Trent the commit message and wait. Then stage only the files this plan names, plus the spec and plan, and commit. Don't push.
