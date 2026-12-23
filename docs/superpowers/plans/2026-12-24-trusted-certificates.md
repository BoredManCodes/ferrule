# Trusted Certificates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a person approve and pin their own ITFlow server's certificate.

**Architecture:** `ServerTrust` holds pins and a prompt hook, like `MfaBridge`. Its dio adapter checks the leaf certificate during connect, before any HTTP bytes, and asks then reconnects when it isn't trusted. Both API clients use that adapter by default.

**Tech Stack:** Flutter, dio `IOHttpClientAdapter`, `HttpClient.connectionFactory`, flutter_secure_storage, crypto (moved from dev to a normal dependency).

**Spec:** `docs/superpowers/specs/2026-12-24-trusted-certificates-design.md`

## Global Constraints

- Nothing is sent to an unapproved server.
- Pins are SHA-256 of the leaf DER, lowercase hex, keyed `host:port`.
- Commits: no co-author. Messages shown to the user first.

## Review Focus

- Private CA chain: the pin is the server's certificate, not the CA's.
- Several requests at once: one dialog.
- Cancel then retry: still blocked, still nothing sent.
- POST with a form body survives the approve-and-reconnect.
- Mangled fingerprint in a setup code: ignored, code still works.

---

### Task 1: ServerTrust and adapter

**Files:** Create `lib/core/api/server_trust.dart`; Modify `pubspec.yaml`, `lib/core/api/itflow_client.dart`, `lib/core/api/itflow_web_client.dart`; Test `test/server_trust_test.dart`, `test/certs/`

**Interfaces:** Produces `ServerTrust.prompt`, `.dio()`, `.fingerprintFor(url)`, `.trust(url, fingerprint)`, `.askAgain()`, `.clearAll()`, and `UntrustedCertificate`.

- [ ] Tests against local TLS servers: self-signed, private CA chain, changed cert, cancel (zero requests seen), concurrent requests, form POST, other port not covered, sign out.
- [ ] Run, fail. Implement. Run, pass.

### Task 2: Dialog, setup and sign out

**Files:** Create `lib/core/auth/certificate_dialog.dart`; Modify `lib/app.dart`, `lib/core/api/providers.dart`, `lib/features/setup/setup_screen.dart`; Test `test/server_trust_test.dart`

- [ ] Widget tests: first-time and changed wording, Trust returns true, Cancel returns false.
- [ ] Wire `ServerTrust.prompt` in `app.dart`; `logout()` calls `clearAll()`; Connect calls `askAgain()`.

### Task 3: Setup codes

**Files:** Modify `lib/core/auth/api_key_provisioning.dart`, `lib/features/setup/setup_screen.dart`; Test `test/onboarding_test.dart`

- [ ] Tests: `certFingerprint` round trips; absent or mangled gives null and the code still parses.
- [ ] `createSetupCode` fills it from `ServerTrust.fingerprintFor`; setup trusts it before connecting.

### Task 4: https first

**Files:** Create `lib/core/api/server_address.dart`; Modify `lib/core/auth/certificate_dialog.dart`, `lib/features/setup/setup_screen.dart`; Test `test/server_trust_test.dart`

**Interfaces:** Produces `resolveServerAddress(typed, confirmHttp:)` and `showHttpWarningDialog(context, server)`.

- [ ] Tests: https server used without asking; http-only and closed ports ask, and nothing is sent; a refused certificate throws without asking; a typed scheme is kept.

### Task 5: Release

- [ ] Full unit suite and analyzer clean, bump to 1.2.7+19, changelog, `scripts/release-internal.ps1`.
