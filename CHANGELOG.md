# Changelog

## 1.3.2 - 2027-01-02

- Fixed: replying from a ticket stopped and lost the running timer.
- Fixed: an error after closing the reply box on a long ticket.

## 1.3.1 - 2027-01-02

- Ticket history: when a ticket was closed, reassigned or changed, shown between the replies. Needs your ITFlow login and ITFlow from mid December 2026 or newer.

## 1.3.0 - 2027-01-02

- AI tools on tickets: summarize one, get a suggested category and priority, draft a reply, or write it up as a document or Knowledge Base article. Nothing is sent or saved until you say so.
- AI reword can make text shorter, friendlier, more formal or plainer, fix only the spelling, or translate it.
- AI briefing on a client, and AI review of documents and articles.
- The AI tools use the AI set up in your ITFlow and need your ITFlow login. They show when your server has them.
- Knowledge Base, under More: search, read, write and edit articles in Markdown.
- New Ticket button on a client's page.
- Fixed: line breaks in replies and new tickets were lost.
- Fixed: choosing the top priority made a Medium ticket. It's now called Urgent, as in ITFlow.
- The welcome tour shows real screenshots, with notes pointing at the buttons.

## 1.2.18 - 2026-12-31

- Notifications from ITFlow, under the bell on Home. A dot shows when there's something for you, such as a ticket assigned to you.
- The ticket list shows each ticket's client, and search finds them by client name.
- The bottom bar's labels no longer touch the edges of the screen.
- The feedback form fills the screen.

## 1.2.17 - 2026-12-31

- Home shows ITFlow's own dashboard when you're signed in with a login.
- Filter lists by status, type, client, expiry or overdue invoices.
- Edit clients, and call or email them from their page.
- Lock the vault separately from the app.
- Send feedback from any page, with a screenshot if you like.
- Tablets: smaller Home cards and more in the side bar.
- The accent colour is picked up without tapping re-detect.

## 1.2.16 - 2026-12-31

- On tablets, the side bar now fills with items from More instead of showing only four. It follows your order in Settings, Navigation.
- Items opened from the side bar are highlighted there.

## 1.2.15 - 2026-12-31

- Archived records are now hidden in every list, in the Home and client counts, and when picking a client or contact.
- Lists with archived records have a Show archived switch, and archived ones are marked.
- GPS trips use Google's newer address and distance services, with a key that only works in Ferrule.

## 1.2.14 - 2026-12-30

- Ferrule can now share anonymous usage counts, such as which screens and features get used. It's off unless you turn it on, separate from crash reports, and has its own switch in Settings, Privacy.
- The privacy policy lists everything that is counted, with links to the code in the app and on the server.

## 1.2.13 - 2026-12-29

- Emails in tickets and replies now show with their full layout, like on the ITFlow website. Many came up blank before.
- Long or wide emails have a Show full email button that opens them full screen.

## 1.2.12 - 2026-12-29

- Tickets have a Files section. Add photos from the camera or gallery, or any file, and save or share what is there.
- Attach photos and files to a reply.
- Pictures inside tickets and replies now show. Tap one for the full size.
- Files is new under More and on each client, with upload and download.

## 1.2.11 - 2026-12-29

- Home shows an Update button when Google Play has a newer version of Ferrule, with a one-time popup for each new version.

## 1.2.10 - 2026-12-29

- Fixed Sign out failing if Settings closed while the dialog was open.

## 1.2.9 - 2026-12-28

- Fixed a crash when a ticket, reply or banner contains HTML with responsive (@media) styles.

## 1.2.8 - 2026-12-24

- Ferrule has moved to a new app on Google Play. It installs next to the old one and can't update it, so sign in on the new app, then uninstall the old one.
- Fixed trips being lost when you stop them. The trip form now opens so you can check and save it.

## 1.2.7 - 2026-12-24

- Connect to a server with a self-signed or private certificate. Ferrule shows its fingerprint and only connects if you trust it. It asks again if the certificate changes.
- Addresses typed without https:// now try https first, and ask before using http.
- Setup codes carry the trusted certificate.
- Works with ITFlow 26.12: custom reply statuses, the conversation and the banner list load again.
- Fixed Cancel and confirm when deleting an asset or banner, or archiving a client.

## 1.2.0 - 2026-11-18

- New sign-in screen that asks which kind of account you have and explains each way in: ITFlow admins sign in with email and password, technicians use a setup code, and anyone can still paste an API key.
- Setup codes for technicians who aren't ITFlow admins. An admin opens Settings, Set up a technician, picks the technician and gets a QR code holding a key that acts as them. The technician scans it, picks it from a screenshot, or pastes the text the admin sent. Nothing to change on the ITFlow server. The key lasts a year and the app warns a month before it runs out.
- A short welcome tour after signing in, and one-time tips on Home, Tickets, a ticket, the timer, Trips and More. Settings, Help replays the tour and brings the tips back.
- Choose what's on the bottom bar: More, Customize (or Settings, Navigation) moves any section onto the bar or off it and reorders both lists, so Contacts can sit where Assets was.
- Sign in with your ITFlow email and password. The app creates its own API key acting as you, renews it before it expires, and revokes the old one. Settings shows when it renews and has Rotate now. Pasting an existing key still works under Advanced.
- Agent banners from ITFlow show on the home screen, client pages and tickets, the same ones the web UI shows. Notices and Heads ups can be hidden; Urgent ones can't. Agents who can edit a client can add, change, archive and delete its banners, and admins get Agent Banners under More for every client's.
- Internal notes now stay internal. On current ITFlow the old internal code meant "public and send a text", so notes logged from the app went out as public replies.
- Reply statuses come from your instance instead of a fixed list that called On Hold "In Progress" and Resolved "Closed". A New ticket starts on Open.
- Replies load over the API, so the conversation shows without agent credentials. Internal notes and emailed public replies also post over the API; a public note without email still needs agent credentials.
- Ticket edits save over the API and keep the ticket's other assets and tags. New tickets take a client and contact. Resolving and deleting assets work with keys that reach every client.
- The ticket page shows the agent's name, the booked time with its end and Onsite, and the due date separately.
- Works with ITFlow's new look: trips, expenses, payments, replies, statuses and the instance colour are read from the redesigned pages, and the API key is sent in the X-API-Key header instead of the address.
- When ITFlow turns something away (a missing vendor, an invoice with nothing owed, AI reword not set up) the app now shows ITFlow's own message instead of reporting success.

## 1.1.2 - 2026-05-16

- Trent Buckley in the About dialog is now a tappable link to his site.
- Fixed instance name not appearing in the home title bar after a fresh sign-in when only the API key (no agent web credentials) was entered. The company name now refreshes off the public login page so it loads without web creds.

## 1.1.1 - 2026-05-16

- Trips screen now lists your past trips below the active trip card. Pulls the all-time list from the ITFlow web UI (no v1 API for trips). Pull-to-refresh and newly logged trips appear automatically.

## 1.1.0 - 2026-05-16

- New Trips section under More, with a quick start/stop button in the home AppBar so you can begin a trip without changing tabs.
- GPS mode captures your starting fix when you tap Start, then on Stop captures the end fix, reverse-geocodes both addresses, and calculates miles via Google Distance Matrix (straight-line fallback if Google can't be reached). A review form opens pre-filled, so all you add is the purpose, driver and client before saving.
- Manual mode for trips without GPS. Pick it on first use or in Settings, Trips. The app just times the trip, you enter source, destination and miles by hand when you stop.
- Persistent system notification while a trip is being tracked, so you don't forget to stop it.
- Active trip state survives the app being killed: you can stop a trip the next day from where it left off.
- Trips submit through the existing agent web flow (ITFlow's v1 API has no trips endpoint), so the agent email and password in Settings are required to log them.

## 1.0.4 - 2026-05-16

- Clarify on the connect screen that the vault decrypt password is shown by ITFlow when the API key is created, not something the user chooses.
- After a failed connection attempt, show a checklist (Save Changes in ITFlow, correct URL, trimmed key, reachable from the device).
- New Settings → Support → Get help. Routes app issues to support@bordertechsolutions.com.au and server/ITFlow issues to the ITFlow project, with a quick "open it in a browser to see which" tip.

## 1.0.3 - 2026-05-16

- Reply to tickets directly from the ticket detail screen. Internal notes and Public (no email) replies work over the REST API without needing agent credentials; Public + email still requires agent email/password in Settings.
- Reworked the reply sheet so it opens focused on the reply text with time-worked tucked into an optional section.

## 1.0.2 - 2026-05-15

- Show linked client, vendor, contact, location and domain names (not raw IDs) on expense, invoice, quote, document, software, vendor, network, location and certificate detail screens. Tap a linked row to open it.

## 1.0.1 - 2026-05-15

- Add Expense entry with receipt upload (image or PDF) from camera or files.

## 1.0.0 - 2026-05-15

- Initial Play Store release.
- Dashboard, tickets, clients, contacts, assets, and credentials.
- Built-in ticket timer.
- QR scanner for quick asset lookup.
- Biometric-protected secure storage for session credentials.
- Optional biometric unlock on launch.
