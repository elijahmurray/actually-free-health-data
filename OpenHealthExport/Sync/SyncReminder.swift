import UserNotifications

/// A local notification for when a destination hasn't had a successful sync for a while. It is scheduled ahead after
/// every sync, so it also comes when iOS has closed the app or never wakes it.
enum SyncReminder {
    static let choices = [6, 12, 24, 48, 72, 168]   // hours
    private static let id = "sync-reminder"

    struct Due: Equatable { var date: Date; var name: String }

    /// The next destination to run out of time. One reminder per gap: those already past had theirs.
    static func next(hours: Int, since: Date, destinations: [Destination], lastSuccess: (UUID) -> Date?, now: Date = Date()) -> Due? {
        destinations.filter(\.enabled)
            .map { Due(date: max(lastSuccess($0.id) ?? since, since).addingTimeInterval(Double(hours) * 3600), name: $0.name) }
            .filter { $0.date > now }
            .min { $0.date < $1.date }
    }

    static func title(hours: Int) -> String {
        if hours < 24 { return "\(hours) hours" }
        return hours == 24 ? "1 day" : "\(hours / 24) days"
    }

    /// Call after a sync and after changing settings or destinations.
    static func update() {
        let center = UNUserNotificationCenter.current(), settings = AppSettings.load()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard settings.onboarded, let hours = settings.reminderHours, let since = settings.reminderSince else { return }
        let destinations = DestinationStore.load()
        let late = destinations.contains { d in
            d.enabled && (SyncLog.shared.status(d.id).lastSuccess ?? since).addingTimeInterval(Double(hours) * 3600) < Date()
        }
        if !late { center.removeDeliveredNotifications(withIdentifiers: [id]) }
        guard let due = next(hours: hours, since: since, destinations: destinations, lastSuccess: { SyncLog.shared.status($0).lastSuccess }) else { return }
        let content = UNMutableNotificationContent()
        content.title = "No sync for \(title(hours: hours))"
        content.body = "\(due.name) hasn't received any Health data. Open the app to sync."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, due.date.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { error in
            if let error { DebugLog.shared.write("reminder: couldn't be scheduled, \(DebugLog.describe(error))") }
        }
    }

    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}
