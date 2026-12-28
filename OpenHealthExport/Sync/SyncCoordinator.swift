import Foundation
import BackgroundTasks

/// Destinations on disk, with their header values in the Keychain.
enum DestinationStore {
    static func load() -> [Destination] {
        var list = AppFiles.load([Destination].self, from: "destinations.json") ?? []
        for i in list.indices {
            if let data = Keychain.get(list[i].id.uuidString),
               let headers = try? JSONDecoder().decode([HTTPHeader].self, from: data) {
                list[i].headers = headers
            }
        }
        return list
    }

    static func save(_ list: [Destination]) {
        AppFiles.save(list, to: "destinations.json")
        for d in list {
            Keychain.set(d.headers.isEmpty ? nil : try? JSONEncoder().encode(d.headers), for: d.id.uuidString)
        }
    }

    static func deleteSecrets(_ id: UUID) { Keychain.set(nil, for: id.uuidString) }
}

/// What came of one request to sync, for whoever asked.
struct SyncOutcome: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case ran
        /// Setup isn't finished.
        case notOnboarded
        case noDestinations
        /// The sync mode doesn't let this trigger start a sync.
        case notAllowed
        /// The caller gave up before its turn finished.
        case cancelled
    }

    struct Entry: Equatable, Sendable {
        var id = UUID()
        var name: String
        var result: DestinationSyncResult
    }

    var status: Status
    var entries: [Entry] = []

    var recordCount: Int { entries.reduce(0) { $0 + $1.result.sent.recordCount } }
    var failures: [Entry] { entries.filter { !$0.result.success } }
    var locked: Bool { entries.contains { $0.result.locked } }
    var incomplete: Bool { entries.contains { $0.result.incomplete } }

    /// Without the destinations that others in the same sync asked for.
    func limited(to ids: Set<UUID>?) -> SyncOutcome {
        guard let ids, status == .ran else { return self }
        var out = self
        out.entries.removeAll { !ids.contains($0.id) }
        if out.entries.isEmpty { out.status = .noDestinations }
        return out
    }
}

/// Tells the open app how far a sync is. Quick ones finish without a word, so the screen doesn't flicker.
private final class ProgressReporter: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date(timeIntervalSinceNow: 0.7)   // first report after a second

    func report(_ progress: SyncProgress) {
        let due = lock.withLock { () -> Bool in
            guard Date().timeIntervalSince(last) > 0.3 else { return false }
            last = Date()
            return true
        }
        guard due else { return }
        DispatchQueue.main.async { NotificationCenter.default.post(name: SyncCoordinator.didProgress, object: progress) }
    }
}

/// Runs syncs one at a time, from the app, the Shortcuts action, HealthKit background delivery, or a background
/// refresh task.
///
/// Requests that arrive during a sync share the one that runs next, so each caller gets the result of a sync that
/// started after it asked. A sync is only cancelled when nobody is waiting for it any more.
actor SyncCoordinator {
    static let shared = SyncCoordinator()
    static let refreshTaskID = "com.elijahmurray.openhealthexport.refresh"
    static let didStart = Notification.Name("SyncDidStart")
    /// The object is a `SyncProgress`.
    static let didProgress = Notification.Name("SyncDidProgress")
    static let didFinish = Notification.Name("SyncDidFinish")

    /// Everything the coordinator touches, so tests can swap it.
    struct Environment: Sendable {
        var settings: @Sendable () -> AppSettings = { AppSettings.load() }
        var destinations: @Sendable () -> [Destination] = { DestinationStore.load() }
        var source: @Sendable (AppSettings) -> HealthDataSource = { HealthKitSession(options: $0.fetchOptions) }
        var anchors: AnchorStore = FileAnchorStore.shared
        var log: SyncLog = .shared
        /// Nil: pick the real target for the destination.
        var target: (@Sendable (Destination) -> DeliveryTarget)?
    }

    private struct Waiter {
        var trigger: SyncTrigger
        /// Nil: every enabled destination.
        var only: Set<UUID>?
        var deadline: Date?
        var onProgress: (@Sendable (SyncProgress) -> Void)?
        var continuation: CheckedContinuation<SyncOutcome, Never>
    }

    private let env: Environment
    private var next: [UUID: Waiter] = [:]
    private var current: [UUID: Waiter] = [:]
    private var pass: Task<SyncOutcome, Never>?
    private var looping = false

    init(environment: Environment = Environment()) { env = environment }

    /// Syncs every enabled destination, or those in `only`, and returns what happened. With a `deadline`, no new page is started after it
    /// (unless someone without a deadline is waiting for the same sync). Cancelling the calling task returns
    /// `.cancelled` right away; whatever was delivered stays delivered.
    @discardableResult
    func syncAll(trigger: SyncTrigger, only: Set<UUID>? = nil, deadline: Date? = nil, onProgress: (@Sendable (SyncProgress) -> Void)? = nil) async -> SyncOutcome {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume(returning: SyncOutcome(status: .cancelled)); return }
                // Refused triggers don't get to start, extend or repeat a sync.
                if let refusal = refusal(trigger) {
                    DebugLog.shared.write("\(trigger.rawValue): not started, \(refusal)")
                    continuation.resume(returning: SyncOutcome(status: refusal))
                    return
                }
                next[id] = Waiter(trigger: trigger, only: only, deadline: deadline, onProgress: onProgress, continuation: continuation)
                if !looping {
                    looping = true
                    Task { await self.loop() }
                }
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    private func refusal(_ trigger: SyncTrigger) -> SyncOutcome.Status? {
        let settings = env.settings()
        if !settings.onboarded { return .notOnboarded }
        return settings.syncMode.allows(trigger) ? nil : .notAllowed
    }

    private func abandon(_ id: UUID) {
        if let w = next.removeValue(forKey: id) {
            w.continuation.resume(returning: SyncOutcome(status: .cancelled))
        } else if let w = current.removeValue(forKey: id) {
            w.continuation.resume(returning: SyncOutcome(status: .cancelled))
            if current.isEmpty { pass?.cancel() }
        }
    }

    private func loop() async {
        let time = await BackgroundTime.begin()
        await post(Self.didStart)
        while !next.isEmpty {
            current = next
            next = [:]
            let waiters = Array(current.values)
            // The log names the trigger that a person started, if there is one.
            let trigger = waiters.map(\.trigger).min { $0.priority < $1.priority } ?? .healthKit
            let deadlines = waiters.map(\.deadline)
            let deadline = deadlines.contains { $0 == nil } ? nil : deadlines.compactMap { $0 }.max()
            let progress = waiters.compactMap(\.onProgress)
            let only = waiters.contains { $0.only == nil } ? nil : waiters.reduce(into: Set<UUID>()) { $0.formUnion($1.only ?? []) }
            let task = Task { await self.runOnce(trigger, only: only, deadline: deadline) { p in progress.forEach { $0(p) } } }
            pass = task
            let outcome = await task.value
            pass = nil
            let done = current
            current = [:]
            done.values.forEach { $0.continuation.resume(returning: outcome.limited(to: $0.only)) }
        }
        looping = false   // same actor turn as the `next` check, so no request is lost in between
        await post(Self.didFinish)
        await time.end()
    }

    private func post(_ name: Notification.Name) async {
        await MainActor.run { NotificationCenter.default.post(name: name, object: nil) }
    }

    private func runOnce(_ trigger: SyncTrigger, only: Set<UUID>?, deadline: Date?, onProgress: @escaping @Sendable (SyncProgress) -> Void) async -> SyncOutcome {
        // Checked again here: the mode may have changed while this request was waiting its turn.
        if let refusal = refusal(trigger) { return SyncOutcome(status: refusal) }
        let settings = env.settings()
        let destinations = env.destinations().filter { $0.enabled && only?.contains($0.id) != false }
        guard !destinations.isEmpty else { return SyncOutcome(status: .noDestinations) }
        if DebugLog.shared.isOn {
            let state = await DebugLog.deviceState()
            DebugLog.shared.write("sync started by \(trigger.rawValue), \(state)")
        }
        let reporter = ProgressReporter()
        var outcome = SyncOutcome(status: .ran)
        for (i, d) in destinations.enumerated() {
            let began = Date()
            defer {
                if let r = outcome.entries.last?.result {
                    DebugLog.shared.write("destination \(i + 1) (\(d.kind.rawValue)): \(r.success ? "ok" : "failed"), \(r.sent.recordCount) records, \(Self.seconds(since: began))\(r.locked ? ", Health data locked" : "")\(r.incomplete ? ", stopped early" : "")")
                }
            }
            let result = await sync(d, settings: settings, trigger: trigger, deadline: deadline) { progress in
                var progress = progress
                progress.destination = d.name
                onProgress(progress)
                reporter.report(progress)
            }
            outcome.entries.append(.init(id: d.id, name: d.name, result: result))
        }
        return outcome
    }

    private static func seconds(since date: Date) -> String { String(format: "%.1f s", Date().timeIntervalSince(date)) }

    private func sync(_ d: Destination, settings: AppSettings, trigger: SyncTrigger, deadline: Date?,
                      onProgress: @escaping @Sendable (SyncProgress) -> Void) async -> DestinationSyncResult {
        let engine = SyncEngine(source: env.source(settings), anchors: env.anchors)
        @Sendable func run(_ target: DeliveryTarget) async -> DestinationSyncResult {
            await engine.sync(destination: d, types: settings.types, target: target, includeRoutes: settings.includeRoutes,
                              deadline: deadline, onProgress: onProgress)
        }
        let result: DestinationSyncResult
        if let target = env.target?(d) {
            result = await run(target)
        } else {
            switch d.kind {
            case .webhook:
                let client = WebhookClient(url: d.url, headers: d.headers, batchSize: d.batchSize)
                if (try? client.validURL()) == nil {
                    result = DestinationSyncResult(error: DeliveryError.badURL.errorDescription)
                } else {
                    result = await run(WebhookTarget(client: client))
                }
            case .files:
                do {
                    result = try await FolderAccess.withFolder(d.folderBookmark) { await run(FileTarget(folder: $0, format: d.format)) }
                } catch {
                    result = DestinationSyncResult(error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                }
            }
        }
        env.log.record(SyncLogEntry(date: Date(), destinationID: d.id, destinationName: d.name, success: result.success,
                                    trigger: trigger, message: Self.message(result), records: result.sent.recordCount))
        return result
    }

    static func message(_ r: DestinationSyncResult) -> String {
        var parts: [String] = []
        if let error = r.error { parts.append(error) }
        if !r.sent.isEmpty { parts.append("Sent \(r.sent.summary)") }
        if r.incomplete { parts.append("Stopped before the end. The rest goes with the next sync.") }
        return parts.isEmpty ? "Up to date" : parts.joined(separator: ". ")
    }

    // MARK: Background

    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            DebugLog.shared.write("background refresh: started by iOS")
            scheduleRefresh()
            let work = Task {
                await SyncCoordinator.shared.syncAll(trigger: .backgroundRefresh)
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = {
                DebugLog.shared.write("background refresh: iOS ended the time")
                work.cancel()
            }
        }
    }

    /// Asks for the next background refresh, or withdraws it when nothing may sync by itself.
    nonisolated static func scheduleRefresh() {
        guard AppSettings.load().syncMode.runsAutomatically else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskID)
            return
        }
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        do { try BGTaskScheduler.shared.submit(req) } catch {
            DebugLog.shared.write("background refresh: couldn't be scheduled, \(DebugLog.describe(error))")
        }
    }

    /// Registers for new Health data, or stops iOS from waking the app when nothing may sync by itself.
    nonisolated static func startObservers() {
        let settings = AppSettings.load()
        guard settings.onboarded, HealthKitSource.isAvailable else { return }
        guard settings.syncMode.runsAutomatically else {
            HealthKitSource.shared.stopObserving()
            return
        }
        HealthKitSource.shared.startObserving(types: settings.types) { type, completion in
            DebugLog.shared.woke(type)
            Task {
                await SyncCoordinator.shared.syncAll(trigger: .healthKit)
                completion()
            }
        }
    }
}
