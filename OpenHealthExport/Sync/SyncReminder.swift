import UserNotifications

/// How long a destination may go without a successful sync before a local notification says so. Notifications are
/// scheduled ahead, so they also come when iOS never wakes the app.
enum SyncReminder: Int, Codable, CaseIterable, Identifiable, Sendable {
    case hours6 = 6, hours12 = 12, day1 = 24, days3 = 72, days7 = 168

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .hours6: "6 hours"
        case .hours12: "12 hours"
        case .day1: "1 day"
        case .days3: "3 days"
        case .days7: "7 days"
        }
    }

    /// Every enabled destination with time left, counted from its last success or `since`, whichever is later.
    /// One already past has had its reminder, and gets the next one after it syncs again.
    func due(_ destinations: [Destination], since: Date, now: Date,
             lastSuccess: (UUID) -> Date?) -> [(destination: Destination, date: Date)] {
        let period = Double(rawValue) * 3600
        return destinations.filter(\.enabled)
            .map { (destination: $0, date: max(lastSuccess($0.id) ?? since, since).addingTimeInterval(period)) }
            .filter { $0.date > now }
    }

    /// Replaces the pending notifications. Call after a sync and when the setting or the destinations change.
    /// Synchronous on the main actor, so a sync that finishes late cannot put back a reminder for the old setting.
    @MainActor static func update() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let settings = AppSettings.load()
        guard let reminder = settings.reminder else { return }
        let now = Date()
        let due = reminder.due(DestinationStore.load(), since: settings.reminderSince ?? now, now: now,
                               lastSuccess: { SyncLog.shared.status($0).lastSuccess })
        for (destination, date) in due {
            let content = UNMutableNotificationContent()
            content.title = "\(destination.name) hasn't synced for \(reminder.title)"
            content.body = "Open the app to sync."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSince(now), repeats: false)
            center.add(UNNotificationRequest(identifier: destination.id.uuidString, content: content, trigger: trigger))
        }
    }

    /// Asks the first time; after that returns what the user chose.
    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}
