import UIKit

/// Asks iOS not to freeze the app while a sync runs. Without this, a sync in the background can stop in the middle of
/// a request and only go on when the app is opened. iOS gives about 30 seconds.
@MainActor final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    static func begin() -> BackgroundTime {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask(withName: "sync") {
            // Not ending it in time would get the app killed. The sync goes on where it stopped when iOS wakes the app.
            MainActor.assumeIsolated {
                DebugLog.shared.write("sync: iOS ended the background time")
                time.end()
            }
        }
        return time
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
