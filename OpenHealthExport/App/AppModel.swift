import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var destinations: [Destination]
    @Published var log: [SyncLogEntry] = []
    @Published var status: [UUID: DestinationStatus] = [:]
    @Published var isSyncing = false
    /// The reminder is on but iOS doesn't let the app show notifications.
    @Published var notificationsOff = false
    @Published var selectedTab: Int = Launch.initialTab

    private var observers: [NSObjectProtocol] = []
    let demo = Launch.isDemo

    init() {
        if Launch.isDemo {
            let seed = DemoData.make()
            settings = seed.settings
            destinations = seed.destinations
            log = seed.log
            status = seed.status
            if Launch.forceOnboarding { settings.onboarded = false }
            return
        }
        settings = AppSettings.load()
        destinations = DestinationStore.load()
        if Launch.forceOnboarding { settings.onboarded = false }
        reloadLog()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: SyncLog.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadLog() }
        })
        observers.append(nc.addObserver(forName: SyncCoordinator.didStart, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isSyncing = true }
        })
        observers.append(nc.addObserver(forName: SyncCoordinator.didFinish, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isSyncing = false }
        })
    }

    func reloadLog() {
        guard !demo else { return }
        log = SyncLog.shared.entries
        status = Dictionary(uniqueKeysWithValues: destinations.map { ($0.id, SyncLog.shared.status($0.id)) })
    }

    var lastSync: Date? { log.first?.date }

    // MARK: Onboarding & settings

    func completeOnboarding(types: Set<HealthType>, includeRoutes: Bool) async {
        settings.types = types
        settings.includeRoutes = includeRoutes
        if !demo { try? await HealthKitSource.shared.requestAuthorization(types: types, includeRoutes: includeRoutes) }
        settings.onboarded = true
        persistSettings()
        sync(.appOpened)
    }

    func updateTypes(_ types: Set<HealthType>, includeRoutes: Bool) async {
        settings.types = types
        settings.includeRoutes = includeRoutes
        if !demo { try? await HealthKitSource.shared.requestAuthorization(types: types, includeRoutes: includeRoutes) }
        persistSettings()
    }

    private func persistSettings() {
        guard !demo else { return }
        settings.save()
        SyncCoordinator.startObservers()
    }

    // MARK: Destinations

    func save(_ d: Destination) {
        if let i = destinations.firstIndex(where: { $0.id == d.id }) {
            let old = destinations[i]
            destinations[i] = d
            // Moving the start date or the target resets where this destination is up to.
            if old.since != d.since || old.url != d.url || old.folderBookmark != d.folderBookmark || old.format != d.format {
                if !demo { FileAnchorStore.shared.reset(destination: d.id) }
            }
        } else {
            destinations.append(d)
        }
        persistDestinations()
    }

    func delete(_ d: Destination) {
        destinations.removeAll { $0.id == d.id }
        if !demo {
            FileAnchorStore.shared.reset(destination: d.id)
            DestinationStore.deleteSecrets(d.id)
            SyncLog.shared.forget(destination: d.id)
        }
        persistDestinations()
    }

    func resendEverything(_ d: Destination) {
        guard !demo else { return }
        FileAnchorStore.shared.reset(destination: d.id)
        sync(.manual)
    }

    private func persistDestinations() {
        guard !demo else { return }
        DestinationStore.save(destinations)
        reloadLog()
        setReminder(settings.reminder)
    }

    // MARK: Reminder

    /// Also restarts the clock, so a new destination or a shorter time gets the full period.
    func setReminder(_ reminder: SyncReminder?) {
        settings.reminder = reminder
        settings.reminderSince = Date()
        guard !demo else { return }
        settings.save()
        Task {
            await checkNotifications()   // first: iOS rejects a request added before the user allows notifications
            SyncReminder.update()
        }
    }

    private func checkNotifications() async {
        guard !demo, settings.reminder != nil else { notificationsOff = false; return }
        notificationsOff = !(await SyncReminder.askPermission())
    }

    // MARK: Sync

    func appBecameActive() {
        guard settings.onboarded else { return }
        Task { await checkNotifications() }
        sync(.appOpened)
    }

    func sync(_ trigger: SyncTrigger) {
        guard !demo, settings.onboarded, !destinations.isEmpty else { return }
        Task { await SyncCoordinator.shared.syncAll(trigger: trigger) }
    }

    func clearLog() {
        guard !demo else { log = []; return }
        SyncLog.shared.clear()
    }
}
