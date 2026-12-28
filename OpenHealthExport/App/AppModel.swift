import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var destinations: [Destination]
    @Published var log: [SyncLogEntry] = []
    @Published var status: [UUID: DestinationStatus] = [:]
    /// Health data can't be read on a locked phone, so the screen stays on while a sync or an export runs in the open app.
    @Published var isSyncing = false { didSet { keepScreenOn() } }
    /// Set once a sync takes longer than a moment.
    @Published var progress: SyncProgress?
    @Published var isExporting = false { didSet { keepScreenOn() } }
    private func keepScreenOn() { UIApplication.shared.isIdleTimerDisabled = isSyncing || isExporting }
    /// Why asking for Health access failed, shown once as an alert.
    @Published var healthError: String?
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
            MainActor.assumeIsolated { self?.isSyncing = false; self?.progress = nil }
        })
        observers.append(nc.addObserver(forName: SyncCoordinator.didProgress, object: nil, queue: .main) { [weak self] note in
            let progress = note.object as? SyncProgress
            MainActor.assumeIsolated { if self?.isSyncing == true { self?.progress = progress } }
        })
    }

    func reloadLog() {
        guard !demo else { return }
        log = SyncLog.shared.entries
        status = Dictionary(uniqueKeysWithValues: destinations.map { ($0.id, SyncLog.shared.status($0.id)) })
    }

    var lastSync: Date? { log.first?.date }

    // MARK: Onboarding & settings

    func completeOnboarding(types: Set<HealthType>, extras: AppSettings) async {
        await apply(types: types, extras: extras)
        settings.onboarded = true
        persistSettings()
        sync(.appOpened)
        askForPicks(types)
    }

    /// Asks for medications and prescriptions. Nothing waits for the answer.
    private func askForPicks(_ new: Set<HealthType>) {
        guard !demo else { return }
        Task { await HealthKitSource.shared.requestPerObjectAuthorization(for: new) }
    }

    /// Only the "include…" switches of `extras` are used.
    func updateTypes(_ types: Set<HealthType>, extras: AppSettings, addToDestinations: Bool) async {
        let new = types.subtracting(settings.types)
        await apply(types: types, extras: extras)
        if addToDestinations && !new.isEmpty {
            for i in destinations.indices where destinations[i].preset != .agentOffice { destinations[i].types.formUnion(new) }
            persistDestinations()
        }
        persistSettings()
        askForPicks(new)
    }

    private func apply(types: Set<HealthType>, extras: AppSettings) async {
        settings.types = types
        settings.includeRoutes = extras.includeRoutes
        settings.includeMetadata = extras.includeMetadata
        settings.includeECGVoltages = extras.includeECGVoltages
        if !demo {
            do {
                try await HealthKitSource.shared.requestAuthorization(types: types, includeRoutes: extras.includeRoutes)
                DebugLog.shared.write("asked iOS for access to \(types.count) types")
            } catch {
                DebugLog.shared.write("asking iOS for access failed, \(DebugLog.describe(error)), missing entitlement \(HealthErrors.isMissingEntitlement(error))")
                if HealthErrors.isMissingEntitlement(error) { healthError = HealthErrors.describe(error) }
            }
        }
    }

    func setSyncMode(_ mode: SyncMode) {
        settings.syncMode = mode
        persistSettings()
        if !demo { SyncCoordinator.scheduleRefresh() }
    }

    /// Returns false when iOS doesn't let the app show notifications.
    func setReminder(hours: Int?) async -> Bool {
        if hours != nil, !demo, !(await SyncReminder.askPermission()) { return false }
        settings.reminderSince = hours == nil ? nil : settings.reminderSince ?? Date()
        settings.reminderHours = hours
        if !demo { settings.save(); SyncReminder.update() }
        return true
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
        SyncReminder.update()
    }

    // MARK: Sync

    func appBecameActive() {
        // SwiftUI also says "active" for a moment while the phone is being locked.
        guard settings.onboarded, UIApplication.shared.applicationState != .background else { return }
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
