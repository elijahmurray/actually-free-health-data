# Privacy Policy: Actually Free Health Data

_Last updated: December 14, 2026_

Actually Free Health Data is a free, open-source iOS app that exports **your** Apple Health data to destinations **you**
choose. This policy is short because the app collects nothing.

## The short version

- **We don't collect any data.** No accounts, no analytics, no crash reporting, no advertising, no tracking.
- **We don't have a server.** The developer never receives, sees, stores, or sells your data.
- **No third-party SDKs.** The app uses only Apple's frameworks.
- Your Health data goes **only** to the destinations you set up in the app.

## What the app reads

With your permission, the app reads the Apple Health data types you pick during setup or later. A new install
suggests workouts, heart rate, resting heart rate, heart rate variability, steps, active energy, exercise minutes,
sleep analysis, and body weight. Any other type in [this list](docs/data-types.md) is read only if you turn it on.
That includes sensitive ones like symptoms, cycle tracking, mental wellbeing, medications and your Health profile,
as well as workout GPS routes and ECG waveforms. If "Include metadata" is on, the details that other apps saved with
a sample (a food's name, say) are read and sent too, without hardware serial numbers. When you pick workouts,
the app also asks to read heart rate, active energy, and distance, so it can include each workout's totals.

The app never writes to Apple Health.

You can change or revoke access at any time in **Settings › Health › Data Access & Devices › Actually Free Health Data**.

## Where your data goes

Only where you send it:

1. **Webhooks:** the URL and headers you enter. Data is sent from your phone directly to that URL. Whoever runs
   that server (you, or a service you chose) is responsible for what happens to it there.
2. **Files / iCloud Drive:** a folder you pick in the Files app. If that folder is in iCloud Drive or another
   cloud provider, that provider's own privacy policy applies.
3. **Export now:** the share sheet. You choose the app or person it goes to.

Health data is never used for advertising or marketing, never sold, and never shared with anyone you didn't
choose. Nothing is sent anywhere until you add a destination or tap Export.

## What's stored on your phone

- Your settings, destinations, and sync log, stored in the app's private storage.
- Webhook header values (often API tokens), stored in the iOS Keychain on this device only.
- A debug log, only if you turn it on: when syncs ran, for which data types, and what failed. It has no health values,
  server addresses or passwords, and it stays on the phone until you share it.
- A sync reminder, only if you turn it on. The phone schedules it itself; no push server is involved.
- Sync anchors: HealthKit markers that record what has already been sent, so nothing is sent twice.

Deleting the app deletes all of this.

## Tips

Tips are optional in-app purchases processed entirely by Apple. The developer receives no personal or payment
information about you, only aggregate sales reports from Apple.

## Children

The app isn't directed at children and collects no data from anyone.

## Changes

If this policy changes, the new version will be published at this address, with the date above updated. The
full history is in the project's Git history.

## Contact

Open an issue at https://github.com/elijahmurray/actually-free-health-data/issues.

Actually Free Health Data isn't affiliated with or endorsed by Apple. Apple Health and HealthKit are trademarks of Apple Inc.
