import Foundation
import BackgroundTasks

/// App-wide settings, kept small.
struct AppSettings: Codable, Equatable, Sendable {
    var onboarded = false
    var types: Set<HealthType> = Set(HealthType.allCases)
    var includeRoutes = false

    static func load() -> AppSettings { AppFiles.load(AppSettings.self, from: "settings.json") ?? AppSettings() }
    func save() { AppFiles.save(self, to: "settings.json") }
}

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

    // Only touch the new account. Never publish an enabled destination before its secret is available.
    static func appendPaired(_ d: Destination, to list: [Destination]) -> Bool {
        let file = "destinations.json"
        if FileManager.default.fileExists(atPath: AppFiles.url(file).path) {
            guard let saved = AppFiles.load([Destination].self, from: file),
                  saved.map(\.id) == list.map(\.id) else { return false }
        }
        guard let data = try? JSONEncoder().encode(d.headers) else { return false }
        Keychain.set(data, for: d.id.uuidString)
        guard Keychain.get(d.id.uuidString) == data, AppFiles.save(list + [d], to: file) else {
            deleteSecrets(d.id)
            return false
        }
        return true
    }

    static func deleteSecrets(_ id: UUID) { Keychain.set(nil, for: id.uuidString) }
}

/// Runs syncs one at a time, from the app, HealthKit background delivery, or a background refresh task.
actor SyncCoordinator {
    static let shared = SyncCoordinator()
    static let refreshTaskID = "com.elijahmurray.openhealthexport.refresh"
    static let didStart = Notification.Name("SyncDidStart")
    static let didFinish = Notification.Name("SyncDidFinish")

    private var running: Task<Void, Never>?
    private var rerun = false
    private var rerunTrigger: SyncTrigger = .healthKit

    var source: HealthDataSource = HealthKitSource.shared
    var anchors: AnchorStore = FileAnchorStore.shared
    var log: SyncLog = .shared

    /// Syncs every enabled destination. If a sync is already running, waits for it and runs once more after.
    func syncAll(trigger: SyncTrigger) async {
        if let running {
            rerun = true
            rerunTrigger = trigger
            await running.value
            return
        }
        let task = Task { await self.loop(trigger) }
        running = task
        await task.value
    }

    private func loop(_ first: SyncTrigger) async {
        var trigger = first
        repeat {
            rerun = false
            await post(Self.didStart)
            await runOnce(trigger)
            trigger = rerunTrigger
        } while rerun
        running = nil   // same actor turn as the `rerun` check, so no request is lost in between
        await post(Self.didFinish)
    }

    private func post(_ name: Notification.Name) async {
        await MainActor.run { NotificationCenter.default.post(name: name, object: nil) }
    }

    private func runOnce(_ trigger: SyncTrigger) async {
        let settings = AppSettings.load()
        guard settings.onboarded else { return }
        let destinations = DestinationStore.load().filter(\.enabled)
        for d in destinations {
            await sync(d, settings: settings, trigger: trigger)
        }
    }

    func sync(_ d: Destination, settings: AppSettings, trigger: SyncTrigger) async {
        let engine = SyncEngine(source: source, anchors: anchors)
        let result: DestinationSyncResult
        switch d.kind {
        case .webhook:
            let paired = d.pairedTypes != nil
            let client = paired ? WebhookClient.pairedWebhook(d)
                                : WebhookClient(url: d.url, headers: d.headers, batchSize: d.batchSize)
            if paired && d.headers.isEmpty {
                result = DestinationSyncResult(error: "Pairing credentials unavailable. Try unlocking or pair again.")
            } else if (try? client.validURL()) == nil {
                result = DestinationSyncResult(error: DeliveryError.badURL.errorDescription)
            } else {
                result = await engine.sync(destination: d, types: settings.types, target: WebhookTarget(client: client),
                                           includeRoutes: settings.includeRoutes)
            }
        case .files:
            do {
                result = try await FolderAccess.withFolder(d.folderBookmark) { folder in
                    await engine.sync(destination: d, types: settings.types, target: FileTarget(folder: folder, format: d.format),
                                      includeRoutes: settings.includeRoutes)
                }
            } catch {
                result = DestinationSyncResult(error: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
        // Quiet runs (nothing new, no error) only update the status, so the log stays readable.
        let message = result.error ?? "Sent \(result.sent.summary)"
        if result.success && result.sent.isEmpty {
            log.record(SyncLogEntry(date: Date(), destinationID: d.id, destinationName: d.name, success: true,
                                    trigger: trigger, message: "Up to date", records: 0))
        } else {
            log.record(SyncLogEntry(date: Date(), destinationID: d.id, destinationName: d.name, success: result.success,
                                    trigger: trigger, message: message, records: result.sent.recordCount))
        }
    }

    // MARK: Background

    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            scheduleRefresh()
            let work = Task {
                await SyncCoordinator.shared.syncAll(trigger: .backgroundRefresh)
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    nonisolated static func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    nonisolated static func startObservers() {
        let settings = AppSettings.load()
        guard settings.onboarded, HealthKitSource.isAvailable else { return }
        HealthKitSource.shared.startObserving(types: settings.types) { _, completion in
            Task {
                await SyncCoordinator.shared.syncAll(trigger: .healthKit)
                completion()
            }
        }
    }
}
