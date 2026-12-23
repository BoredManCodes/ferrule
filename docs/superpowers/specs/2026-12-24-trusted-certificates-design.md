# Trusted server certificates

## Intent

Some people run ITFlow on a LAN with a self-signed certificate and won't open
ports for Let's Encrypt. Ferrule refuses to connect to them. Let them approve
their own server's certificate without weakening TLS for anyone else.

## Approaches

- **Approve once, pin that certificate (picked).** Works for self-signed and
  private CA certificates. Has to be approved again when the cert is renewed.
- Ignore certificate errors switch: least work, but anyone in the middle could
  read the admin password and vault password. Rejected.
- Import a CA file: survives renewals, fiddly on a phone. Maybe later.

## Design

1. Certificates that verify normally behave exactly as before.
2. When one doesn't, a dialog shows the server, SHA-256 fingerprint, issuer
   and expiry. Nothing is sent to the server until the person approves.
3. Trust is the exact leaf certificate for one host and port, kept in secure
   storage. Sign out forgets it.
4. A different untrusted certificate on a pinned server is blocked and asked
   about again, with a stronger warning.
5. Setup codes carry the fingerprint (`c`), so technicians aren't asked. Codes
   without it, and older apps reading codes with it, keep working.
6. API and web logins share the same trust.
7. An address typed without a scheme tries https first. If the server doesn't
   answer that way, the app asks before using http and sends nothing until
   then. Turning down a certificate never falls back to http. A typed
   `http://` is used as is.

## Calls made while building

- Cancel stops the same certificate asking again for a minute, so background
  requests don't stack dialogs. Pressing Connect always asks.
- A certificate that verifies normally is accepted even on a pinned server, so
  moving to Let's Encrypt needs no step in the app.

## Not included

- Links opened in the browser, and images inside ticket text.
