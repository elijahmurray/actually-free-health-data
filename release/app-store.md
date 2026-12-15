# App Store listing: Actually Free Health Data

Source of truth for the App Store Connect metadata. `scripts/asc_setup.py` pushes it.

| Field | Value |
| --- | --- |
| Name (30) | Actually Free Health Data |
| Subtitle (30) | Export your health data free |
| App Store | https://apps.apple.com/app/id6847408042 |
| Bundle ID | com.elijahmurray.openhealthexport |
| SKU | actually-free-health-data |
| Primary category | Health & Fitness |
| Secondary category | Utilities |
| Price | Free |
| Age rating | 4+ (no objectionable content). Questionnaire: all "None"; no unrestricted web access, no gambling, no user-generated content, no medical/treatment information. |
| Copyright | 2026 Elijah Murray |
| Support URL | https://github.com/elijahmurray/actually-free-health-data/issues |
| Marketing URL | https://github.com/elijahmurray/actually-free-health-data |
| Privacy policy URL | https://github.com/elijahmurray/actually-free-health-data/blob/main/PRIVACY.md |
| App privacy | Data Not Collected |
| Encryption | Uses only exempt encryption (HTTPS). `ITSAppUsesNonExemptEncryption = NO` |

## Promotional text (170)

Your health data is yours. Export it to your own webhook, a folder, or anywhere the share sheet goes. Free forever. No subscription. No account. Tip if it helped.

## Description

I couldn't believe there was no free way to get my own health data out of my own iPhone. Every exporter wanted a subscription to hand me back my own heart rate. My heart rate! The one I made, with my heart!

So I built one. It's free. It will always be free. I will never charge for it. Tips are welcome if it helped you. It's fully open source, so if it's missing something, go make it better.

WHAT IT EXPORTS
• Workouts: type, start, end, duration, active calories, distance, average and max heart rate, and GPS routes if you turn them on
• Heart rate, resting heart rate and heart rate variability
• Steps, active energy and exercise minutes
• Sleep stages
• Body weight

WHERE IT GOES
• Webhook: JSON to any URL, with your own headers (like an API token), batching, automatic retries, and a "Send test" button
• Files and iCloud Drive: JSON or CSV in any folder you pick
• Export now: any date range, through the share sheet

KEEPS ITSELF IN SYNC
New data is sent in the background when iOS allows, and each destination only gets what it hasn't had yet, so nothing is sent twice. A sync log shows the last success or failure for every destination. iOS decides when background syncs run, so opening the app always syncs right away.

PRIVATE BY DESIGN
• No account, no analytics, no ads, no tracking
• No server of ours. Your data goes only where you send it
• Webhook tokens stay in your iPhone's Keychain
• Open source under the MIT license

Works with Apple Health. Actually Free Health Data reads only the data types you choose and never writes to Health.

## Keywords (100)

export,health data,webhook,csv,json,heart rate,workouts,sleep,steps,hrv,backup,open source,free,sync

## What's new (1.0.0)

First release. Your health data, out of your phone, free.

## Review notes

Actually Free Health Data exports the user's own HealthKit data to destinations the user configures (their own webhook URL, a Files folder, or the share sheet). There is no account and no server operated by the developer, so no demo account is needed.

To review:
1. Tap Get started, keep the default data types, and tap Allow Health access.
2. In the Destinations tab, add Files / iCloud Drive and pick any folder, or add Webhook with any https URL (for example https://httpbin.org/post) and tap Send test.
3. The Sync tab shows the sync log. The Export tab exports a date range through the share sheet.

HealthKit is used only to read the data types the user picks and send them to the user's chosen destinations. The app never writes to HealthKit. Background delivery is used so new data reaches the user's destination without opening the app.

The tip jar sells three consumable tips ($0.99, $2.99, $4.99). They unlock nothing; all features are free.

## In-app purchases (consumable)

| Product ID | Reference name | Price | Display name | Description |
| --- | --- | --- | --- | --- |
| com.elijahmurray.openhealthexport.tip.small | Small tip | $0.99 (tier 1) | Small tip | A small thank-you. Unlocks nothing. |
| com.elijahmurray.openhealthexport.tip.medium | Medium tip | $2.99 (tier 3) | Medium tip | A medium thank-you. Unlocks nothing. |
| com.elijahmurray.openhealthexport.tip.large | Large tip | $4.99 (tier 5) | Large tip | A large thank-you. Unlocks nothing. |

IAP review screenshot: `release/screenshots/iphone-6.9/6-tip-jar.png`.

## Screenshots (6.9", 1320 × 2868)

`release/screenshots/iphone-6.9/`: onboarding, data picker, destinations, sync log, sync status, tip jar, export.

## Review status and release

1.0.0 (build 2) and the three tips were submitted on 2026-12-15 and are `WAITING_FOR_REVIEW`. The release type is
**automatic after approval** (`AFTER_APPROVAL`), so the app goes live on its own once Apple approves it.

Check status (from the repo root):

```sh
export ASC_KEY_ID=PRQ4T3F4VW ASC_ISSUER_ID=<issuer id>   # key file: ~/.appstoreconnect/private_keys/AuthKey_<id>.p8
uv run --with pyjwt --with cryptography scripts/asc_setup.py status
```

Or open https://appstoreconnect.apple.com/apps/6847408042/distribution/ios/version/inflight. States go
`WAITING_FOR_REVIEW` → `IN_REVIEW` → `PENDING_DEVELOPER_RELEASE`/`READY_FOR_SALE` (or `REJECTED`; then read the
message in App Store Connect › App Review, fix it, and resubmit).

Once approved:

1. Nothing to click: with `AFTER_APPROVAL` it releases automatically. If it shows `PENDING_DEVELOPER_RELEASE`
   instead, click **Release This Version** on the version page.
2. The App Store link is https://apps.apple.com/app/id6847408042. Put it in `appStoreUrl` in
   `src/pages/projects.js` on the Vandra branch `elijahmurray/health-export-portfolio` (PR #2) and push.
3. Add an App Store badge or link at the top of README.md.

Next version: bump `MARKETING_VERSION` in `project.yml`, then `scripts/release.sh <build>`, then
`scripts/asc_setup.py build <build>` (attach), then `submit`.
