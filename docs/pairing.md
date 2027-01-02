# Pair a webhook (v1)

Install a version of Actually Free Health Data that supports pairing. Return to your
signed-in account on the same iPhone and tap Connect to create a fresh link.
If asked, select only the types you need in Pick your data and allow those in Health.
Check the website and full HTTPS address before continuing.
Continue exchanges the code only. Check the destination again, choose types (all start
off), then tap **Connect and enable sync**. Cancel saves nothing. If the code has
already been exchanged, start again with a fresh link.

**Connection saved** means automatic sync is enabled. To check Steps, take a short
walk and wait for new steps in Health. Tap Done, then Sync → Sync now (all enabled
destinations). Return to your account to verify a new reading. If Steps is missing,
check About → Data types and the app’s read access in Health.

The next normal sync can send records starting at confirmation (rounded up to the next
second). No test or sync is triggered by pairing. Existing destinations still sync normally.
Workouts include totals and heart rate summaries, never GPS routes for paired destinations.
Records may include source names and deletion IDs. In Destinations you can pause, change
the history date, narrow the approved types or delete. Revoke access and manage previously
received data at the receiver too. Pair again to change accounts or expand the approved set.
An exact matching webhook URL must be removed before pairing it again.

## Receiver contract

Use your own HTTPS service. No central registry, callback or app server is needed.
This example uses a reserved domain and dummy values. Replace the date at runtime.

```html
<a href="afhd://pair/v1/receiver.example/abcdefghijklmnopqrstuv">Connect health data</a>
```

Use a lowercase ASCII DNS name (no port), then 22–128 unpadded base64url characters.
No query, fragment or extra path. Generate at least 128 random bits per code, bind it
to the signed-in account and requested types, and expire it within five minutes.
Require deliberate user action to issue the link. Protect issuance against CSRF.

```http
POST /.well-known/afhd/pair/v1 HTTP/1.1
Host: receiver.example
Content-Type: application/json

{"code":"abcdefghijklmnopqrstuv"}
```

Atomically consume the code once, even with concurrent requests. Reject reused or
expired codes (e.g. 409 or 410). Rate-limit attempts. Return 200 JSON (≤8192 bytes)
with a UTC ISO 8601 confirmation deadline without fractional seconds, still in the future
and at most five minutes away. The deadline applies to setup, not token lifetime.

```json
{
  "path": "/api/health",
  "token": "synthetic-example-only",
  "types": ["steps", "sleep"],
  "expiresAt": "2030-01-01T12:03:00Z"
}
```

Use a public path of at most 256 characters, slash-separated nonempty segments of
ASCII letters, digits, hyphen or underscore. No credentials in paths. Both endpoints
use the same HTTPS origin and must work without redirects. The app supplies only the
Authorization bearer header from the reply. Use a new revocable, upload-only token
(16–2048 ASCII letters, digits or `._~-`), restricted to that account and scope.
Expire unused credentials after a suitable grace period. Accept the existing
[export schema](../README.md#receiver-schema) and enforce scopes at ingestion.

Request a nonempty list without duplicates from `workouts`, `heartRate`,
`restingHeartRate`, `heartRateVariability`, `steps`, `activeEnergy`,
`exerciseMinutes`, `sleep`, `bodyMass`. Unknown types fail closed. Global choices
and local approval further limit this list. The receiver cannot select types, dates
or custom headers for the user.

## Trust boundaries

Custom schemes do not verify the calling website or guarantee exclusive app ownership.
Another app might intercept a code, or someone might send a link for their own account.
Only open a link you just created yourself. The host identifies the service, not the
account. Consider a separate signed-in account confirmation before accepting uploads.
Never grant read access through these codes. Avoid third-party scripts and analytics
on the pairing page. Use no-store responses, redact links, codes, headers and bodies
from logs, and never include bearer tokens in links or QR codes. If the app isn't
installed, offer manual setup and a new link after installation.
