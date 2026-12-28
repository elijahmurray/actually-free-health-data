# Contributing

Thanks for helping keep health data free. A few ground rules keep the app small and trustworthy.

## The non-negotiables

1. **No third-party SDKs, analytics, telemetry, or crash reporters.** Apple frameworks only.
2. **No server of ours.** Data goes only to destinations the user configures.
3. **Free forever.** No paywalls, no "pro" features. The tip jar unlocks nothing.
4. **Don't break receivers.** The JSON in the README (`open-health-export/v1`) is a contract. You can add optional
   fields. Renaming or removing a field means a new schema version.

## Getting set up

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project OpenHealthExport.xcodeproj -scheme OpenHealthExport \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

`project.yml` is the source of truth. Don't commit hand edits to the `.xcodeproj`; regenerate it instead.

To run on a device, change `DEVELOPMENT_TEAM` (and the bundle id, if you don't have access to it) in `project.yml`.

## Where things live

- `Model/`: data types, payload and CSV encoding. Add a Health type as one line in
  `HealthTypeCatalog.swift`. Never change an existing id: it's on people's phones. After a new Xcode, run
  `python3 scripts/check_healthkit_types.py` to see what's missing. Types that aren't a number or a category also
  need a record in `Records.swift` and a mapping in `Sync/HealthKitRecords.swift`.
- `Sync/SyncEngine.swift`: the anchor loop. It moves an anchor only after a successful delivery, and it's tested.
  Keep it that way.
- `Sync/Webhook.swift` and `Sync/Retry.swift`: batching, retry and backoff.
- `Sync/SyncCoordinator.swift` and `Sync/AppSettings.swift`: who may start a sync, and one sync at a time.
- `Shortcuts/`: the Shortcuts action. Its texts are in `Resources/Shortcuts.xcstrings`.
- `UI/`: SwiftUI screens. `-demo` launch mode feeds them sample data for screenshots.

## Pull requests

- Add or update tests for anything in `Model/` or `Sync/`.
- Run the tests before you open the PR.
- If the payload changes, update the README schema and `docs/sample-payload.json`.
- Keep the UI native and simple. If a setting needs a paragraph to explain, it probably shouldn't be a setting.

By contributing you agree your work is released under the MIT license.
