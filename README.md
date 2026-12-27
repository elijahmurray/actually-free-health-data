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

- **Pick what to export:** workouts (type, start, end, duration, active kcal, distance, average and max heart rate,
  plus GPS routes if you turn them on), heart rate, resting heart rate, HRV, steps, active energy, exercise
  minutes, sleep, and body weight.
- **Send it where you want:**
  - **Webhook:** a JSON `POST` to any URL, with your own headers (`Authorization: Bearer …`), batching, retries
    with backoff, and a **Send test** button.
  - **Files / iCloud Drive:** JSON or CSV, written to any folder you pick in the Files app.
  - **Export now:** any date range, as JSON or CSV, through the share sheet (AirDrop, Mail, Save to Files…).
  - **Agent Office preset:** fills in a webhook that matches [Agent Office](#agent-office)'s ingest.
- **Keeps itself in sync:** new Health data is pushed automatically, and each destination only ever gets what it
  hasn't had yet.
- **Shows its work:** a sync log with the last success or failure for every destination.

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

Honest bit: **iOS throttles all of this.** New workouts usually arrive within minutes. Steps, heart rate and
energy are batched by iOS, often hourly, and less often when the phone is locked, in Low Power Mode, or you
haven't opened the app in a while. Health data is also encrypted while the phone is locked, so nothing can be
read until you unlock it. No exporter can get around this. If you need it now, open the app.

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
| `deleted` | array | Always present. Samples deleted from Apple Health after they were sent: `{ type, id }`, where `type` is a metric name, `workouts` or `sleep_analysis`. |

All dates are ISO 8601 in UTC (`2026-12-14T15:02:11Z`). Optional numbers are left out when Health doesn't have them.

**Workout:** `id` (HealthKit UUID), `type` (as the Fitness app names it, like `Running`, `Traditional Strength
Training`, `HIIT`, `Yoga`), `start`, `end`, `durationMin`, `activeKcal`?, `distanceKm`?, `avgHr`?, `maxHr`?,
`source`? (the app or device that recorded it), `route`? (only when routes are turned on: `{ t, lat, lon, alt? }`).

**Metric sample:** `id`, `date` (start), `end`? (only when it differs from `date`), `qty`, `source`?.

**Sleep sample:** `id`, `start`, `end`, `stage`: `inBed`, `asleep` (unspecified), `core`, `deep`, `rem` or `awake`.

| `metrics[].name` | Health type | `units` |
| --- | --- | --- |
| `heart_rate` | Heart rate | `count/min` |
| `resting_heart_rate` | Resting heart rate | `count/min` |
| `heart_rate_variability` | HRV (SDNN) | `ms` |
| `step_count` | Steps | `count` |
| `active_energy` | Active energy | `kcal` |
| `apple_exercise_time` | Exercise minutes | `min` |
| `weight_body_mass` | Body weight | `kg` |

The Nutrition switch covers all 39 dietary types. Each permitted type exports as a separate metric.

| `metrics[].name` | `units` |
| --- | --- |
| `dietary_energy` | `kcal` |
| `protein`, `carbohydrates`, `fiber`, `dietary_sugar`, `total_fat`, `saturated_fat`, `monosaturated_fat`, `polyunsaturated_fat` | `g` |
| `cholesterol`, `caffeine`, `sodium`, `potassium`, `calcium`, `iron`, `magnesium`, `phosphorus`, `zinc`, `chloride`, `copper`, `manganese`, `thiamin`, `riboflavin`, `niacin`, `pantothenic_acid`, `vitamin_b6`, `vitamin_c`, `vitamin_e` | `mg` |
| `chromium`, `iodine`, `molybdenum`, `selenium`, `vitamin_a`, `biotin`, `folate`, `vitamin_b12`, `vitamin_d`, `vitamin_k` | `mcg` |
| `dietary_water` | `mL` |

Metric names follow Health Auto Export conventions.

### Writing a receiver

- **Reply 2xx** when you've stored the body. Anything else counts as a failure.
- **Retries:** `408`, `425`, `429` and `5xx` (and network errors) are retried up to 4 times with exponential
  backoff (1s, 2s, 4s, ±20% jitter, capped at 30s). A `Retry-After` header in seconds is honored. Other `4xx`
  codes aren't retried; the sync log shows them and the next sync tries again.
- **Dedupe by `id`.** Each POST is one page of new data, and the anchor moves after each successful page. If
  your server stores a body but the reply never reaches the phone (a timeout, say), that page is sent again.
  Every record has a stable HealthKit `id`, so upsert on it.
- **Steps and energy are raw samples.** If you have an iPhone and a Watch, both record steps, and Apple Health
  dedupes them when it shows totals. Sum by `source`, or prefer one, to avoid double counting.
- **Batch size** is set per destination (50–5,000 records per POST, default 500).
- **Request size:** a big first sync is sent in pages, so a single body stays small.

### Files

- **JSON:** each sync writes one file per data type, like `heart_rate-20261214T150211Z.json`, in the schema above.
- **CSV:** one file per type (`workouts.csv`, `heart_rate.csv`, `step_count.csv`, `sleep_analysis.csv`,
  `deleted.csv`, …). New rows are appended, and the header is written once.

## Agent Office

The **Agent Office** preset makes a webhook that posts to your Agent Office server's
`POST /api/health/ingest` with `Authorization: Bearer <HEALTH_INGEST_TOKEN>`, and sends only what Agent Office
uses: workouts (which become XP), resting heart rate, steps, active energy, and exercise minutes. The payload is
a superset of Agent Office's simple `{ workouts: [{ type, start, end, durationMin, activeKcal, distanceKm, avgHr }] }`
shape. Agent Office ignores the extra fields and dedupes on `id`, and **Send test** is a no-op there.

## Build it yourself

Requires Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Runs on iOS 17+.

```sh
xcodegen generate
open OpenHealthExport.xcodeproj           # or:
xcodebuild -project OpenHealthExport.xcodeproj -scheme OpenHealthExport \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

To run it on your own phone, change `DEVELOPMENT_TEAM` and the bundle id in `project.yml`, then build from
Xcode. The HealthKit capability needs a paid developer account.

- The tip jar uses `OpenHealthExport/Resources/TipJar.storekit` when run from Xcode, so purchases work in the
  simulator. To build without it, set `FMH_TIP_JAR_ENABLED: NO` in `project.yml`.
- `scripts/screenshots.sh <sim-udid> <dir>` takes the screenshots above. Demo mode (`-demo`) uses sample data
  and never touches HealthKit.
- `scripts/release.sh` archives and uploads to TestFlight with an App Store Connect API key.

### Layout

```
OpenHealthExport/
  Model/   HealthType, records, payload (JSON) and CSV encoding, destinations
  Sync/    HealthKit reader, SyncEngine (anchors), webhook client (batching + retry), file writer,
           sync log, background delivery and BGAppRefreshTask
  UI/      SwiftUI screens
  Store/   StoreKit 2 tip jar
OpenHealthExportTests/   payload encoding, anchors/dedupe, retry/backoff
```

## Contributing

Yes please. See [CONTRIBUTING.md](CONTRIBUTING.md). Some ideas: more Health types (blood pressure, VO2 max,
mindful minutes, nutrition), daily totals instead of raw samples, an S3 or Google Sheets destination, localization.

## License

[MIT](LICENSE). Actually Free Health Data isn't affiliated with Apple. It works with Apple Health.
