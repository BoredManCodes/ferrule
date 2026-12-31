# Notification inbox

Status: approved 2026-12-31.

## Intent

ITFlow keeps a notification list for every agent and Ferrule shows none of it.
Add an inbox that is quiet by default. `appNotify()` sends to every active
agent, so backups, failed mail and draft invoices land in the same list as a
ticket assigned to you. The app has to separate the two.

## Approaches

- **ITFlow's own bell feed, through the web login (picked).** The site's bell
  uses `agent/ajax.php?notifications_feed`. It returns JSON, applies the
  user's permissions, and marking read there marks it read on the site too.
  It's in upstream master (21 Nov 2026) and in our branch.
- A new v1 API endpoint: works with only an API key, and upstream keys can
  belong to a user (`api_key_user_id`). Every server would need an ITFlow update
  first, so it's a later step, for background checks.
- Reading `agent/notifications.php` as HTML: has paging, but breaks when the
  page layout changes. Used only for the overflow case below.

## Design

1. A bell on Home, beside Settings. A plain dot shows when something in
   "For you" arrived since the inbox was last opened. No count, and no new item
   on the navigation bar.
2. The inbox lists unread items, newest first, in two groups. "For you" is
   open. "Everything else" is one collapsed row with a count, and never lights
   the dot. A menu item switches between unread and all.
3. "For you" is type `Ticket`, `Recurring Ticket` or `Project`, minus the
   messages ITFlow sends to everyone: "New ticket ...", "Email parser: ..." and
   "... was reopened from its guest link ...". "New ticket: X is down" stays in.
   Wording we don't recognise counts as "For you", so a new ITFlow message is
   shown instead of buried.
4. Unread items in the same group with the same ticket become one row: newest
   text, plus "3 updates".
5. Tapping a row marks everything in it read and opens it in the app through
   `appRouteFor`, or on the website when the app has no such page. Swiping
   marks it read, with Undo. "Mark all as read" sits in the menu.
6. It loads when Home opens, on pull to refresh, and when the app comes back
   after 5 minutes or more. No timer and no background work. Coming back never
   starts a sign-in, so it can't raise a 2FA prompt.
7. The bell is hidden with only an API key, or when the server doesn't answer
   with the feed's JSON. If a refresh fails, the last list stays up.

```
Home                          (bell •)  (settings)

Notifications                               (menu)
For you
  Ticket 1042 has been assigned to you         10m
  Sam replied to Ticket 1038 · 3 updates        1h
Everything else (12)                             >
```

## Known limits

- The feed returns the newest 20. When `unread_count` is higher than the number
  returned, also read `agent/notifications.php?type=Ticket`, or 20 backup
  notices would hide an assignment. The inbox ends with a link to the full
  list on the website.
- Grouping reads English text, because ITFlow doesn't record who a message was
  meant for. A server with reworded messages puts more under "For you".
- SLA warnings go to every agent, so they sit under "Everything else".

## Tests

Fixtures from the feed for grouping, folding, dot, missing feed and the
overflow case. A live test on debian that marks an item read and checks the
website agrees.

## Not included

Phone notifications while the app is closed. Browser push is ruled out: the
ITFlow developers don't want it. Background checks by the app get their own
design, and reuse the "For you" rule and the tap handling from here.
