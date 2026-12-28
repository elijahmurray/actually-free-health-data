import Foundation

/// What is allowed to start a sync. The raw value is stored on disk.
enum SyncMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic, shortcutOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .shortcutOnly: "Shortcut only"
        }
    }

    var explanation: String {
        switch self {
        case .automatic:
            "Syncs when new Health data lands, about hourly, and when you open the app. A shortcut can start a sync too, if you set one up."
        case .shortcutOnly:
            "Nothing syncs by itself: not in the background, not when you open the app. Only the Shortcuts action starts a sync. The Sync now button still works, because that's you asking."
        }
    }

    var runsAutomatically: Bool { self == .automatic }

    func allows(_ trigger: SyncTrigger) -> Bool {
        switch trigger {
        case .manual, .test, .shortcut: true
        case .appOpened, .healthKit, .backgroundRefresh: runsAutomatically
        }
    }
}

/// App-wide settings, kept small.
struct AppSettings: Codable, Equatable, Sendable {
    var onboarded = false
    var types: Set<HealthType> = HealthType.defaultTypes
    var includeRoutes = false
    var includeMetadata = true
    var includeECGVoltages = false
    var syncMode = SyncMode.automatic
    /// Remind when a destination had no successful sync for this long. Nil: never.
    var reminderHours: Int?
    /// When the reminder was turned on, so an old gap doesn't count.
    var reminderSince: Date?

    init() {}

    /// Files from older versions lack the newer keys, so every key has a fallback. Without this, an update would
    /// throw the whole file away and start over with onboarding.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        types = try c.decodeIfPresent([String].self, forKey: .types).map(HealthType.lossySet) ?? HealthType.defaultTypes
        includeRoutes = try c.decodeIfPresent(Bool.self, forKey: .includeRoutes) ?? false
        // Metadata wasn't sent before, so an existing setup has to opt in.
        includeMetadata = try c.decodeIfPresent(Bool.self, forKey: .includeMetadata) ?? false
        includeECGVoltages = try c.decodeIfPresent(Bool.self, forKey: .includeECGVoltages) ?? false
        syncMode = (try? c.decodeIfPresent(SyncMode.self, forKey: .syncMode)) ?? .automatic
        reminderHours = try c.decodeIfPresent(Int.self, forKey: .reminderHours)
        reminderSince = try c.decodeIfPresent(Date.self, forKey: .reminderSince)
    }

    var fetchOptions: FetchOptions {
        FetchOptions(includeRoutes: includeRoutes, includeMetadata: includeMetadata, includeECGVoltages: includeECGVoltages)
    }

    static func load() -> AppSettings { AppFiles.load(AppSettings.self, from: "settings.json") ?? AppSettings() }
    func save() { AppFiles.save(self, to: "settings.json") }
}
