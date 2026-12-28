import Foundation

enum SyncTrigger: String, Codable, Sendable {
    case appOpened, manual, shortcut, healthKit, backgroundRefresh, test

    var title: String {
        switch self {
        case .appOpened: "App opened"
        case .manual: "Sync now"
        case .shortcut: "Shortcut"
        case .healthKit: "New Health data"
        case .backgroundRefresh: "Background refresh"
        case .test: "Send test"
        }
    }

    /// Which trigger the log names when several share one sync: lowest first, people before machines.
    var priority: Int {
        switch self {
        case .manual, .test: 0
        case .shortcut: 1
        case .appOpened: 2
        case .healthKit: 3
        case .backgroundRefresh: 4
        }
    }
}

struct SyncLogEntry: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var date: Date
    var destinationID: UUID
    var destinationName: String
    var success: Bool
    var trigger: SyncTrigger
    var message: String
    var records: Int = 0
}

struct DestinationStatus: Codable, Equatable, Sendable {
    var lastSuccess: Date?
    var lastFailure: Date?
    var lastError: String?
    var lastMessage: String?

    /// The most recent outcome was a failure.
    var failing: Bool {
        guard let f = lastFailure else { return false }
        return lastSuccess.map { f > $0 } ?? true
    }
}

/// The visible sync log plus the last success/failure per destination. Kept to the newest 300 entries.
final class SyncLog: @unchecked Sendable {
    static let shared = SyncLog()
    static let didChange = Notification.Name("SyncLogDidChange")

    struct State: Codable { var entries: [SyncLogEntry] = []; var status: [UUID: DestinationStatus] = [:] }

    private let lock = NSLock()
    private var state: State
    private let filename: String
    static let limit = 300

    init(filename: String = "synclog.json", persist: Bool = true) {
        self.filename = filename
        state = persist ? (AppFiles.load(State.self, from: filename) ?? State()) : State()
        self.persist = persist
    }
    private let persist: Bool

    var entries: [SyncLogEntry] { lock.withLock { state.entries } }
    func status(_ id: UUID) -> DestinationStatus { lock.withLock { state.status[id] ?? DestinationStatus() } }

    func record(_ entry: SyncLogEntry) {
        lock.withLock {
            state.entries.insert(entry, at: 0)
            if state.entries.count > Self.limit { state.entries.removeLast(state.entries.count - Self.limit) }
            var s = state.status[entry.destinationID] ?? DestinationStatus()
            if entry.success { s.lastSuccess = entry.date; s.lastMessage = entry.message }
            else { s.lastFailure = entry.date; s.lastError = entry.message }
            state.status[entry.destinationID] = s
            if persist { AppFiles.save(state, to: filename) }
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func forget(destination: UUID) {
        lock.withLock {
            state.status[destination] = nil
            if persist { AppFiles.save(state, to: filename) }
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func clear() {
        lock.withLock {
            state.entries = []
            if persist { AppFiles.save(state, to: filename) }
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
