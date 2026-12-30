# Privacy Policy — Ferrule

_Last updated: 2026-12-31_

Ferrule is an unofficial client for [ITFlow](https://itflow.org). It runs on your own device and talks to the ITFlow instance you point it at. There is no Ferrule account, and your ITFlow data never goes to the developer. The developer runs one small server, which receives anonymous usage counts from people who turn them on. They are off by default.

## What Ferrule stores on your device

All of the following are kept in your operating system's secure storage (Keychain on iOS/macOS, Keystore on Android, DPAPI on Windows). Nothing is uploaded anywhere by the app:

- **Instance URL** — the address of your ITFlow installation.
- **API key** — created by the app on your ITFlow instance when you sign in with an admin account (named "Ferrule (Android) - <date>" under Admin > API Keys, acting as you and expiring after 90 days, with a replacement made and the old one revoked before then), or one you paste in yourself.
- **Vault decrypt password** — the password ITFlow issues alongside the API key, sent to your instance with Vault requests so it can read and write encrypted credential entries.
- **Agent email and password** — used to sign in to your ITFlow web UI for things the v1 API does not cover: creating and rotating the API key, logging time and public notes on tickets, trips, expenses, payments, PDFs, ticket files and agent banners.
- **App preferences** — theme, accent colour, display name, biometric-unlock toggle, crash-report and usage-count choices, trip-tracking mode. These live in regular app preferences, not in secure storage.
- **Usage counts waiting to be sent**: only if you turn on usage counts: the counts since the last send, which ones have come up today, and this month's random ID. These live in regular app preferences. Turning usage counts off deletes them.
- **Files you share or pick** — sharing a file to another app keeps a copy in Ferrule's temporary folder until you share the next one. Photos and files you pick are also copied to the app's temporary storage by the picker. Files you save go where you choose, and stay there if you remove the app.
- **Active trip state** — while a GPS trip is being tracked, the start time, the starting GPS coordinates, and the reverse-geocoded starting address are saved to secure storage so the trip survives if you close the app. The state is cleared the moment you stop or discard the trip.

Removing the app deletes all of the above from your device. Tapping **Sign out** in Settings deletes your instance URL, API key, passwords and other sign-in details; app preferences, including your crash-report and usage-count choices, stay.

## What Ferrule sends over the network

- **To your ITFlow instance** — every action you take in the app (viewing tickets, clients, assets, etc.) results in an HTTPS request to the instance URL you configured. The developer of Ferrule does not see this traffic.
- **Photos and files you add** — a photo you take, or a photo or file you pick, is sent to your ITFlow instance when you post it to a ticket, client or expense. Ferrule only gets the ones you pick.
- **To your ITFlow instance, as a logged-in session** — when you submit time from the Labour Timer, the app signs in as you using the stored agent credentials, fetches a CSRF token, and posts the time entry. This emulates what your browser would do on the ITFlow website.
- **To Google Maps Platform (geocode.googleapis.com and routes.googleapis.com)** — only when you actively use GPS trip tracking. When you start a GPS trip and again when you stop it, the app turns your current latitude/longitude into an address with your phone's own address lookup, and if that finds nothing it asks Google's Geocoding API. On stop it sends the start and end coordinates to Google's Routes API to calculate driving distance. These requests use a Google Maps API key embedded in the app, and carry the app's package name and signing certificate fingerprint, which are the same on every phone, so Google can check they came from Ferrule. Manual-mode trips do not contact Google. The app does not stream a continuous location feed; only the two points captured at start and stop are sent.
- **To Stripe** — only if you tap the optional "Support development" button, which opens Stripe's hosted donation page in your browser. Ferrule itself does not see any payment information.
- **To Google Play** — on Android, the app asks the Google Play app on your phone if a newer version of Ferrule is available, when it opens and at most once an hour after that. Google Play does the check and the update. Ferrule sends no ITFlow data or credentials with it.
- **To Sentry (sentry.io)** — only if you opt in to **Send crash reports** in Settings. Reports include stack traces, OS version, and app version. The Sentry SDK is configured with `sendDefaultPii = false`, meaning the SDK will not attach IP addresses, usernames, or other personal identifiers it would otherwise capture by default. Ferrule does not deliberately add personal information, ITFlow data, API keys, or credentials to crash reports. Crash reporting is **off by default** and can be toggled at any time in Settings → Privacy.
- **To the developer's usage server (ferrule-usage.bordertechsolutions.com.au)**: only if you turn on **Share anonymous usage counts**. See the next section.
- **To GitHub**: opening the privacy policy in the app fetches the current version of this page.

That is the complete list. Ferrule does not contact any other servers and does not include advertising or third-party analytics SDKs.

## Anonymous usage counts

Off by default. Ferrule asks once, and you can change it in Settings → Privacy. If you turn it on, Ferrule sends:

- **Screens opened**, by type, and how many times. Opening a ticket counts as `/tickets/:id`; the ticket's number is not included.
- **Features used** and how many times, from a fixed list in the code: for example creating a ticket, starting the timer or saving a trip.
- **Options in use**: theme, accent setting, app lock on or off, trip mode, how you signed in (login or key), whether an agent login is saved, and which sections are on your bottom bar.
- **App version and platform**, for example 1.2.14 on Android.
- **A random ID**, made on your phone, so that one phone counts as one active user. It is replaced with a new one each calendar month, and nothing connects the new one to the old one.

It never includes your name, email, server address, credentials, location, phone model, anything you type, or anything from ITFlow.

The server stores the ID with the day, app version and platform. Screens, features and options are added to daily totals without the ID, so what one phone did can't be looked up. Your IP address reaches the server, as with any internet request, but is not logged or stored. IDs are deleted after 62 days, and the totals are kept. Turning usage counts off deletes the counts on your phone and asks the server to delete this month's ID; totals already added stay, because nothing ties them to you.

The counts are used to decide what to fix and improve. They are not sold or shared.

Both sides are public: [the code in the app](https://github.com/BoredManCodes/ferrule/blob/main/lib/core/usage/usage.dart) and [the code on the server](https://github.com/BoredManCodes/ferrule/tree/main/server/usage).

## Biometric / device unlock

If you enable **Require unlock on launch**, the app asks your operating system to verify a biometric or device PIN. The result is a yes/no — no biometric data is ever read, transmitted, or stored by Ferrule.

## Camera

The QR scanner uses the device camera to decode asset labels. Frames are processed on-device and discarded, and never leave your device.

Taking a photo for a ticket, client or expense opens your phone's camera app. The photo goes to your ITFlow instance when you post it, and nowhere else.

## Location (GPS trip tracking)

Location is read only when you actively start a GPS trip. The app takes one high-accuracy fix at the moment you tap **Start**, and another at the moment you tap **Stop**. No background tracking, no continuous polling, no route polyline is collected. While a trip is in progress the persistent notification on your device is the only signal the app uses. As described above, the two captured points can be sent to Google's Geocoding and Routes APIs to turn them into addresses and a mileage figure, and the resulting trip (date, source address, destination address, miles, purpose, driver, client) is submitted to your own ITFlow instance when you confirm it. You can avoid contacting Google entirely by choosing **Manual** mode in Settings → Trips; manual trips never read your location.

## Children

Ferrule is a B2B tool for IT service providers. It is not directed at children and we do not knowingly collect data from children.

## Changes to this policy

If this policy changes materially, the change will be visible in the app's commit history and in a new "Last updated" date above. There is no in-app notification.

## Contact

Source, issues, and contact: https://github.com/BoredManCodes/ferrule
