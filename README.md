<p align="center"><img src="docs/icon.png" width="128" alt="Actually Free Health Data icon"></p>

# Actually Free Health Data

**Get your own Apple Health data out. Free. Forever. No effing subscription.**

I couldn't believe there was no free way to get my own Apple Health data out of my own phone. Every exporter
wanted a subscription to hand me back my own heart rate. My heart rate! The one I made, with my heart!

So I built one. It's free. It will always be free. I will never charge for it. Tips are welcome if it helped you.
It's fully open source (MIT), so if it's missing something, go make it better.

— Elijah

<p align="center">
  <img src="docs/screenshots/1-onboarding.png" width="200" alt="Onboarding">
  <img src="docs/screenshots/3-destinations.png" width="200" alt="Destinations">
  <img src="docs/screenshots/4-sync-log.png" width="200" alt="Sync log">
  <img src="docs/screenshots/6-tip-jar.png" width="200" alt="About and tip jar">
</p>

## What it does

- **Pick what to export**, one type or a whole group at a time: workouts (with GPS routes if you turn them on),
  heart rate, HRV (SDNN and RMSSD, kept apart), ECG, sleep, activity rings, body measurements, blood pressure,
  nutrition, mobility, hearing and more. [Every type, with its name and unit](docs/data-types.md).
  A new install starts with nine basic types. Sensitive ones (symptoms, cycle, mental wellbeing, medications,
  profile) are off, and iOS only asks about what you pick.
- **Send it where you want:**
  - **Webhook:** a JSON `POST` to any URL, with your own headers (`Authorization: Bearer …`), batching, retries
    with backoff, and a **Send test** button.
  - **Files / iCloud Drive:** JSON or CSV, written to any folder you pick in the Files app.
  - **Export now:** any date range, as JSON or CSV, through the share sheet (AirDrop, Mail, Save to Files…).
  - **Agent Office preset:** fills in a webhook that matches [Agent Office](#agent-office)'s ingest.
- **Keeps itself in sync:** new Health data is pushed automatically, and each destination only ever gets what it
  hasn't had yet.
- **Works with Shortcuts:** start a sync from a shortcut or a personal automation, as well as the automatic syncs
  or instead of them.
- **Shows its work:** live progress, a sync log with the last success or failure for every destination, and an optional
  reminder when nothing has synced for a while.

### What it doesn't do

No accounts. No analytics. No ads. No third-party SDKs. No server of ours. Your data goes from your phone to the
places *you* typed in, and nowhere else. See [PRIVACY.md](PRIVACY.md).

## How syncing works (and what iOS won't let any app do)

- **Background delivery:** the app registers a HealthKit observer for every type you pick and asks iOS to wake
  it when new data lands.
- **Anchored queries:** each destination remembers HealthKit's anchor per data type. Only samples newer than the
  anchor are sent. The anchor moves **only after a delivery succeeds**, so a failed POST is retried next time and
  a successful one is never sent again.
- **Background refresh:** a `BGAppRefreshTask` runs as a fallback, roughly hourly when iOS allows it.
- **Opening the app syncs immediately.** So does pulling down on the Sync tab.
- **Activity rings, blood pressure and meal groupings, prescriptions, and your profile** can't wake the app. They go along with
  the next sync. Rings are read again for the last 14 days each time, and only days that changed are sent.
- **One sync at a time.** Requests that arrive during a sync share the one that runs right after it.

Honest bit: **iOS throttles all of this.** New workouts usually arrive within minutes. Steps, heart rate and
energy are batched by iOS, often hourly, and less often when the phone is locked, in Low Power Mode, or you
haven't opened the app in a while. Health data is also encrypted while the phone is locked, so nothing can be
read until you unlock it. No exporter can get around this. If you need it now, open the app.

Two settings matter here. **Settings › General › Background App Refresh** must be on for the app. And when iOS asks
how much to share, choose all data if you want your history: with "last 30 days", older samples look to the app as
if they didn't exist. iOS doesn't tell apps which types you declined, so those just stay empty. If you allow a type
later and older data is missing, use **Send everything again** in the destination.

### What starts a sync

Set this on the Sync tab.

| | New data, hourly refresh, opening the app | Shortcuts action | Sync now, pull to refresh, Send everything again |
| --- | --- | --- | --- |
| **Automatic** (default) | yes | yes | yes |
| **Shortcut only** | no | yes | yes, because that's you asking |

### When something doesn't sync

Turn on **About › Debug log** and leave it on for a few days. It records when iOS woke the app, what started each
sync, whether the phone was locked, which types were read, how old the newest record was, how long it took and what
failed. It has no health values, source names, server addresses or passwords, so you can share it. It stays on the
phone until you do, and is capped at about 2 MB. The Sync tab always shows the last 300 results.

### Shortcuts

The action is called **Sync health data** (German: **Gesundheitsdaten synchronisieren**). It runs without opening the
app, returns the number of records sent, and fails with a message you can read if something went wrong. To run it by
itself, make an automation in the Shortcuts app and turn off asking before running.

- **Pick destinations** in the action to sync only those. Left empty, it syncs all enabled ones.
- **Pick a moment when the phone is unlocked**, like opening an app or connecting to CarPlay. On a locked phone the
  action reports that Health data couldn't be read, or, when iOS returns nothing instead of an error, that newer data
  may be missing. It doesn't claim to be up to date.
- **Time limit:** iOS gives such an action about 30 seconds. From iOS 27 on it can take longer while it reports
  progress. If time runs out, what was delivered stays delivered and the next run continues from there. For a big
  first sync, use **Sync now** with the app open.

## Receiver schema

Every webhook `POST` (and every JSON file) is one object, `Content-Type: application/json`:

```json
{
  "schema": "open-health-export/v1",
  "exportedAt": "2026-12-14T15:02:11Z",
  "app": { "name": "Actually Free Health Data", "version": "1.0.0 (1)" },
  "batch": { "index": 1, "count": 1 },
  "workouts": [
    {
      "id": "9F8E7D6C-5B4A-4392-8170-6F5E4D3C2B1A",
      "type": "Running",
      "start": "2026-12-14T14:00:00Z",
      "end": "2026-12-14T14:45:30Z",
      "durationMin": 45.5,
      "activeKcal": 412.3,
      "distanceKm": 8.04,
      "avgHr": 151.2,
      "maxHr": 176,
      "source": "Apple Watch",
      "route": [{ "t": "2026-12-14T14:00:01Z", "lat": 37.774929, "lon": -122.419416, "alt": 16.2 }]
    }
  ],
  "metrics": [
    {
      "name": "heart_rate",
      "units": "count/min",
      "data": [{ "id": "5E3B7F42-…", "date": "2026-12-14T14:58:03Z", "qty": 62, "source": "Apple Watch" }]
    },
    {
      "name": "step_count",
      "units": "count",
      "data": [{ "id": "A1B2C3D4-…", "date": "2026-12-14T07:00:00Z", "end": "2026-12-14T07:10:00Z", "qty": 1204, "source": "iPhone" }]
    }
  ],
  "sleep": [
    { "id": "B7C8D9E0-…", "start": "2026-12-14T06:10:00Z", "end": "2026-12-14T06:45:00Z", "stage": "deep", "source": "Apple Watch" }
  ],
  "deleted": [{ "type": "heart_rate", "id": "0C6B1D0E-…" }]
}
```

A full example is in [docs/sample-payload.json](docs/sample-payload.json).

### Fields

| Field | Type | Notes |
| --- | --- | --- |
| `schema` | string | Always `open-health-export/v1` for this shape. New optional fields may be added; breaking changes get a new version. |
| `exportedAt` | ISO 8601 string | When this body was built. |
| `app` | object | `name` and `version` of the sending app. |
| `test` | `true` or absent | Present only on **Send test**. The body is otherwise empty. Reply 2xx to show success. |
| `batch` | object or absent | `{ index, count }` (1-based) when one sync was split into several POSTs. |
| `workouts` | array | Always present (may be empty). |
| `metrics` | array | Always present. One series per type: `{ name, units, data }`. |
| `sleep` | array | Always present. |
| `deleted` | array | Always present. Samples deleted from Apple Health after they were sent: `{ type, id }`, where `type` is the name from [the type list](docs/data-types.md), like `heart_rate`, `workouts` or `sleep_analysis`. |
| `categories` | array or absent | Alerts, symptoms, stand hours and the like. One series per type: `{ name, data }`. |
| `correlations` | array or absent | Which samples belong together (a blood pressure reading, a meal). |
| `ecg`, `heartbeatSeries`, `activitySummaries`, `stateOfMind`, `assessments`, `audiograms`, `medicationDoses`, `visionPrescriptions`, `characteristics` | array or absent | See below. |

The arrays marked "or absent" are left out when they're empty.

All dates are ISO 8601 in UTC (`2026-12-14T15:02:11Z`). Optional numbers are left out when Health doesn't have them.

**Metadata:** every record except rings and profile can have `metadata`, an object of what the source app saved
with the sample, when **Include metadata** is on. Keys are HealthKit's (`HKFoodType`, `HKHeartRateEventThreshold`) or
the app's own (nutrition apps often add a meal id, which is how you group a meal's nutrients). Values are strings,
numbers or booleans. Dates become ISO 8601 strings and quantities become strings like `"40 count/min"`.

**Workout:** `id` (HealthKit UUID), `type` (as the Fitness app names it, like `Running`, `Traditional Strength
Training`, `HIIT`, `Yoga`), `start`, `end`, `durationMin`, `activeKcal`?, `distanceKm`?, `avgHr`?, `maxHr`?,
`source`? (the app or device that recorded it), `route`? (only when routes are turned on: `{ t, lat, lon, alt? }`).

**Metric sample:** `id`, `date` (start), `end`? (only when it differs from `date`), `qty`, `source`?.

**Sleep sample:** `id`, `start`, `end`, `stage`: `inBed`, `asleep` (unspecified), `core`, `deep`, `rem` or `awake`.

**Workout details**, each left out when Health has nothing: `stats` (`[{ name, units, sum? | avg?, min?, max? }]`,
metric names from the type list, only types you allowed), `zones` (time in heart rate or power zones as Apple
calculated it, iOS 27+: `[{ name, units, setBy, zones: [{ min?, max?, durationMin }] }]`), `events` (`[{ type, start,
end? }]` with `pause`, `resume`, `lap`, `segment`, `marker`, `motionPaused`, `motionResumed`), and `activities` for
workouts with several parts (`[{ id, type, start, end?, durationMin, stats?, zones? }]`). Route points also have
`speed`? (m/s) and `acc`? (accuracy in meters).

**Category sample:** `id`, `start`, `end`, `value` (a name like `moderate`; `event` when the entry itself is the
information), `rawValue` (HealthKit's integer), `source`?.

**Correlation:** `id`, `type` (`blood_pressure` or `food`), `start`, `end`, `samples` (`[{ type, id }]`), `source`?. The
values themselves are in `metrics`, under those ids, if you export those types too.

| Array | Fields besides `id` and `source`? |
| --- | --- |
| `ecg` | `start`, `end`, `classification` (`sinusRhythm`, `atrialFibrillation`, `inconclusiveLowHeartRate`, …), `symptoms` (`none`, `present`, `notSet`), `avgHr`?, `samplingHz`?, `voltageCount`, `microvolts`? (the waveform, only when turned on) |
| `heartbeatSeries` | `start`, `end`, `beats` (seconds since `start`), `gapsBefore` (indexes in `beats` that follow a gap; skip those intervals) |
| `activitySummaries` | `date` (local day), `activeKcal`, `moveMin`, `exerciseMin`, `standHours`, each with a `…Goal`. The `id` is `activity_summary-<date>`, and a day is sent again when it changes. |
| `stateOfMind` | `date`, `kind` (`daily_mood`, `momentary_emotion`), `valence` (−1 to 1), `valenceClassification`, `labels`, `associations` |
| `assessments` | `type` (`gad7`, `phq9`), `date`, `score`, `risk`, `answers` |
| `audiograms` | `start`, `end`, `points` (`[{ hz, leftDb?, rightDb? }]`) |
| `medicationDoses` | `start`, `end`, `medication`?, `nickname`?, `status` (`taken`, `skipped`, …), `schedule`, `scheduledDate`?, `dose`?, `scheduledDose`?, `units` |
| `visionPrescriptions` | `type`, `issued`, `expires`?, `right`?, `left`?, `brand`? |
| `characteristics` | `name`, `value`. The `id` is the name. No `source`. |

The original metrics. [All of them are here](docs/data-types.md).

| `metrics[].name` | Health type | `units` |
| --- | --- | --- |
| `heart_rate` | Heart rate | `count/min` |
| `resting_heart_rate` | Resting heart rate | `count/min` |
| `heart_rate_variability` | HRV (SDNN) | `ms` |
| `heart_rate_variability_rmssd` | HRV (RMSSD), iOS 27+ | `ms` |
| `step_count` | Steps | `count` |
| `active_energy` | Active energy | `kcal` |
| `apple_exercise_time` | Exercise minutes | `min` |
| `weight_body_mass` | Body weight | `kg` |

SDNN and RMSSD are different statistics. They're never merged, and you shouldn't compare them.

Metric names follow Health Auto Export's where it has one, so receivers built for that work too. Percentages are
0–100 (`97`, not `0.97`).

### Writing a receiver

- **Reply 2xx** when you've stored the body. Anything else counts as a failure.
- **Retries:** `408`, `425`, `429` and `5xx` (and network errors) are retried up to 4 times with exponential
  backoff (1s, 2s, 4s, ±20% jitter, capped at 30s). A `Retry-After` header in seconds is honored. Other `4xx`
  codes aren't retried; the sync log shows them and the next sync tries again.
- **Dedupe by `id`.** Each POST is one page of new data, and the anchor moves after each successful page. If
  your server stores a body but the reply never reaches the phone (a timeout, say), that page is sent again.
  Every record has a stable `id`, so upsert on it.
- **Steps and energy are raw samples.** If you have an iPhone and a Watch, both record steps, and Apple Health
  dedupes them when it shows totals. Sum by `source`, or prefer one, to avoid double counting.
- **Batch size** is set per destination (50–5,000 records per POST, default 500).
- **Request size:** a big first sync is sent in pages, so a single body stays small.

### Files

- **JSON:** each sync writes one file per data type, like `heart_rate-20261214T150211Z.json`, in the schema above.
  If a file with that name exists, the next one ends in `-2`.
- **CSV:** one file per type (`workouts.csv`, `heart_rate.csv`, `step_count.csv`, `sleep_analysis.csv`,
  `deleted.csv`, …). New rows are appended, and the header is written once. Metadata has its own file,
  `sample_metadata.csv` (`type`, `id`, `key`, `value`), so the other files keep their columns. ECG waveforms are in
  `ecg_voltages.csv`. Workout details are in `workout_stats.csv`, `workout_zones.csv`, `workout_events.csv` and
  `workout_activities.csv`.

## Agent Office

The **Agent Office** preset makes a webhook that posts to your Agent Office server's
`POST /api/health/ingest` with `Authorization: Bearer <HEALTH_INGEST_TOKEN>`, and sends only what Agent Office
uses: workouts (which become XP), resting heart rate, steps, active energy, and exercise minutes. The payload is
a superset of Agent Office's simple `{ workouts: [{ type, start, end, durationMin, activeKcal, distanceKm, avgHr }] }`
shape. Agent Office ignores the extra fields and dedupes on `id`, and **Send test** is a no-op there.

## Build it yourself

Requires Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Runs on iOS 17+.

```sh
xcodegen generate
open OpenHealthExport.xcodeproj           # or:
xcodebuild -project OpenHealthExport.xcodeproj -scheme OpenHealthExport \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

To run it on your own phone, change `DEVELOPMENT_TEAM` and both `PRODUCT_BUNDLE_IDENTIFIER`s in `project.yml` to your
own, run `xcodegen generate`, then build from Xcode. According to
[Apple's list of capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios/),
HealthKit and background modes also work with a free Apple Account. In-app purchases don't, so for a free account
also set `FMH_TIP_JAR_ENABLED: NO` and delete the `com.apple.InAppPurchase` capability in `project.yml`. Apps signed
with a free account stop opening after about a week, until you build them again.

Sideloading tools must keep the HealthKit entitlement when they sign the app. As of December 2026, SideStore's signing
library doesn't ask Apple for it ([proposed fix](https://github.com/SideStore/SideSign/pull/3), closed without being
merged), and apps inside LiveContainer only have what LiveContainer itself was signed with. Without the entitlement
the app says so when it asks for access.

- The tip jar uses `OpenHealthExport/Resources/TipJar.storekit` when run from Xcode, so purchases work in the
  simulator. To build without it, set `FMH_TIP_JAR_ENABLED: NO` in `project.yml`.
- `scripts/screenshots.sh <sim-udid> <dir>` takes the screenshots above. Demo mode (`-demo`) uses sample data
  and never touches HealthKit.
- `scripts/release.sh` archives and uploads to TestFlight with an App Store Connect API key.

### Layout

```
OpenHealthExport/
  Model/   HealthType and its catalog, records, payload (JSON) and CSV encoding, destinations
  Sync/    HealthKit reader, SyncEngine (anchors), webhook client (batching + retry), file writer,
           sync log, background delivery and BGAppRefreshTask
  Shortcuts/  the "Sync health data" action
  UI/      SwiftUI screens
  Store/   StoreKit 2 tip jar
OpenHealthExportTests/   payload encoding, anchors/dedupe, retry/backoff
```

## Contributing

Yes please. See [CONTRIBUTING.md](CONTRIBUTING.md). Some ideas: daily totals instead of raw samples, an S3 or Google Sheets destination, localization.

## License

[MIT](LICENSE). Actually Free Health Data isn't affiliated with Apple. It works with Apple Health.
