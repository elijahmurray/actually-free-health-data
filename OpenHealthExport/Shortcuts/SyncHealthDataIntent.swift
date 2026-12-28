import AppIntents
import UIKit

/// The "Sync health data" action in the Shortcuts app. Runs without opening the app, so it works in personal
/// automations. Texts are in Shortcuts.xcstrings (English and German).
struct SyncHealthDataIntent: ProgressReportingIntent {
    static let title = LocalizedStringResource("Sync health data", table: "Shortcuts")
    static let description = IntentDescription(
        LocalizedStringResource("Sends new Apple Health data to all your enabled destinations, or only to the ones you pick, and returns how many records were sent. Fails with a message if nothing could be read or a destination didn't accept the data.", table: "Shortcuts"))
    static let openAppWhenRun = false
    /// Runs on a locked phone too, so an automation gets our explanation instead of silently waiting for Face ID.
    static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

    /// iOS gives a background action 30 seconds. Start no new page after `softLimit`, give up waiting at `hardLimit`.
    static let softLimit: TimeInterval = 18
    static let hardLimit: TimeInterval = 25

    @Parameter(title: LocalizedStringResource("Destinations", table: "Shortcuts"),
               description: LocalizedStringResource("Leave empty to sync all enabled destinations.", table: "Shortcuts"))
    var destinations: [DestinationEntity]?

    static var parameterSummary: some ParameterSummary {
        When(\.$destinations, .hasAnyValue) {
            Summary("Sync health data to \(\.$destinations)", table: "Shortcuts")
        } otherwise: {
            Summary("Sync health data to all destinations", table: "Shortcuts") { \.$destinations }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let log = DebugLog.shared
        log.write("shortcut: started")
        let settings = AppSettings.load()
        // Shortcuts made before there was a choice have none, and mean all.
        let only = destinations.flatMap { $0.isEmpty ? nil : Set($0.map(\.id)) }
        let types = DestinationStore.load().filter { $0.enabled && only?.contains($0.id) != false }
            .reduce(0) { $0 + $1.types.intersection(settings.types).count }
        progress.localizedDescription = String(localized: "Syncing health data", table: "Shortcuts")
        let counter = ShortcutProgress(progress, types: types)
        let outcome = await run(only) { counter.report($0) }
        if outcome.status == .ran {
            // iOS puts its checkmark up the moment the progress is complete, so let it draw the last count first.
            counter.showLast()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        counter.finish()

        let unlocked = await MainActor.run { UIApplication.shared.isProtectedDataAvailable }
        log.write("shortcut: \(outcome.status), \(outcome.recordCount) records, failed destinations \(outcome.failures.count), locked \(outcome.locked), incomplete \(outcome.incomplete), phone \(unlocked ? "unlocked" : "locked")")
        let reply = try ShortcutReply(outcome, phoneUnlocked: unlocked, picked: only != nil)
        return .result(value: reply.records, dialog: IntentDialog("\(String(localized: reply.message))"))
    }

    private func run(_ only: Set<UUID>?, onProgress: @escaping @Sendable (SyncProgress) -> Void) async -> SyncOutcome {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            // iOS 27 lets an action run longer than 30 seconds as long as it reports progress.
            let work = Task { await SyncCoordinator.shared.syncAll(trigger: .shortcut, only: only, onProgress: onProgress) }
            do {
                return try await performBackgroundTask {
                    await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                } onCancel: { _ in
                    DebugLog.shared.write("shortcut: iOS ended the extra time")
                    work.cancel()
                }
            } catch {
                DebugLog.shared.write("shortcut: no extra time from iOS (\(DebugLog.describe(error)))")
            }
            // iOS refused the extra time, but the sync is already under way: finish it within the normal limit.
            return await Self.wait(for: work, atMost: Self.softLimit)
        }
        #endif
        let deadline = Date(timeIntervalSinceNow: Self.softLimit)
        let work = Task { await SyncCoordinator.shared.syncAll(trigger: .shortcut, only: only, deadline: deadline, onProgress: onProgress) }
        return await Self.wait(for: work, atMost: Self.hardLimit)
    }

    /// Waits for the sync, but tells it to stop when time is up (a server that doesn't answer, say).
    static func wait(for work: Task<SyncOutcome, Never>, atMost seconds: TimeInterval) async -> SyncOutcome {
        let timer = Task {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            DebugLog.shared.write("shortcut: time is up after \(Int(seconds)) s")
            work.cancel()
        }
        defer { timer.cancel() }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }
}

#if compiler(>=6.4)
@available(iOS 27.0, *)
extension SyncHealthDataIntent: LongRunningIntent, CancellableIntent {}
#endif

/// A destination as the Shortcuts app shows it: only its name.
struct DestinationEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Destination", table: "Shortcuts"))
    static let defaultQuery = DestinationQuery()

    var id: UUID
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DestinationQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [DestinationEntity] {
        let all = DestinationStore.load()
        // Keep deleted ones. If they just vanished, the choice would become empty, and empty means "all".
        return identifiers.map { id in
            DestinationEntity(id: id, name: all.first { $0.id == id }?.name ?? String(localized: "Deleted destination", table: "Shortcuts"))
        }
    }

    func suggestedEntities() async throws -> [DestinationEntity] {
        DestinationStore.load().filter(\.enabled).map { DestinationEntity(id: $0.id, name: $0.name) }
    }
}

struct HealthDataShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SyncHealthDataIntent(),
                    phrases: ["Sync health data with \(.applicationName)", "Sync \(.applicationName)"],
                    shortTitle: LocalizedStringResource("Sync health data", table: "Shortcuts"),
                    systemImageName: "arrow.triangle.2.circlepath")
    }
}

/// What the action says about a sync. Throws `ShortcutError` for everything that shouldn't look like a success.
struct ShortcutReply {
    var records: Int
    var message: LocalizedStringResource

    init(_ outcome: SyncOutcome, phoneUnlocked: Bool, picked: Bool = false) throws {
        switch outcome.status {
        case .notOnboarded: throw ShortcutError.notSetUp
        case .noDestinations: throw picked ? ShortcutError.pickedUnavailable : ShortcutError.noDestinations
        // Every mode allows shortcuts, so `.notAllowed` can't happen here.
        case .cancelled, .notAllowed: throw ShortcutError.outOfTime
        case .ran: break
        }
        records = outcome.recordCount
        if outcome.locked { throw ShortcutError.locked(sent: records) }
        if !outcome.failures.isEmpty {
            let details = outcome.failures.map { "\($0.name): \($0.result.error ?? "")" }.joined(separator: "\n")
            throw ShortcutError.failed(details: details, sent: records)
        }
        if outcome.incomplete {
            message = LocalizedStringResource("Sent \(records) records, but there is more. Run the shortcut again to continue.", table: "Shortcuts")
        } else if records > 0 {
            message = LocalizedStringResource("Sent \(records) records.", table: "Shortcuts")
        } else if phoneUnlocked {
            message = LocalizedStringResource("Everything is up to date. There was no new Health data.", table: "Shortcuts")
        } else {
            message = LocalizedStringResource("No new Health data was found. The iPhone is locked, so newer data may be missing.", table: "Shortcuts")
        }
    }
}

/// The count iOS shows while the action runs: one step per data type. A type with many pages moves the bar within its
/// step, because iOS only gives an action more time while there is progress.
final class ShortcutProgress: @unchecked Sendable {
    private let lock = NSLock()
    private let progress: Progress
    private var step: Progress?
    private var current: String?

    init(_ progress: Progress, types: Int) {
        self.progress = progress
        progress.totalUnitCount = Int64(max(1, types))
    }

    func report(_ p: SyncProgress) {
        lock.withLock {
            let key = "\(p.destination) \(p.type.metricName)"
            if key == current, let step {
                step.completedUnitCount += (step.totalUnitCount - step.completedUnitCount) / 10   // never quite there
                return
            }
            current = key
            endStep()
            // A shared sync can cover more destinations than this action asked for.
            guard progress.completedUnitCount < progress.totalUnitCount else { return }
            let next = Progress(totalUnitCount: 1_000_000)
            progress.addChild(next, withPendingUnitCount: 1)
            step = next
            show(progress.completedUnitCount + 1)
        }
    }

    func showLast() { lock.withLock { show(progress.totalUnitCount) } }

    /// Counts the type being read, not the finished ones: "210 of 210" while the last one runs.
    private func show(_ n: Int64) {
        progress.localizedAdditionalDescription = String(localized: "\(n) of \(progress.totalUnitCount) data types", table: "Shortcuts")
    }

    func finish() {
        lock.withLock {
            endStep()
            progress.completedUnitCount = progress.totalUnitCount
        }
    }

    private func endStep() {
        step.map { $0.completedUnitCount = $0.totalUnitCount }
        step = nil
    }
}

enum ShortcutError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case notSetUp, noDestinations, pickedUnavailable, outOfTime
    case locked(sent: Int)
    case failed(details: String, sent: Int)

    /// Translated here, in the app. iOS turns a resource into text outside the app and can end up with English on
    /// a German phone. The same goes for the dialog in `perform()`.
    var localizedStringResource: LocalizedStringResource { "\(String(localized: message))" }

    var message: LocalizedStringResource {
        switch self {
        case .notSetUp:
            LocalizedStringResource("Open Actually Free Health Data once and finish the setup first.", table: "Shortcuts")
        case .noDestinations:
            LocalizedStringResource("There is no enabled destination. Add a webhook or a folder in the app.", table: "Shortcuts")
        case .pickedUnavailable:
            LocalizedStringResource("The destinations picked in this shortcut are paused or deleted. Pick others, or turn them on in the app.", table: "Shortcuts")
        case .outOfTime:
            LocalizedStringResource("The sync didn't finish in the time iOS allows. Nothing is lost: the rest goes with the next sync.", table: "Shortcuts")
        case let .locked(sent):
            LocalizedStringResource("The iPhone is locked, so iOS doesn't let apps read Health data. Records sent before that: \(sent). Nothing is lost: run the shortcut again after unlocking.", table: "Shortcuts")
        case let .failed(details, sent):
            LocalizedStringResource("The sync had errors. Records sent: \(sent).\n\(details)", table: "Shortcuts")
        }
    }
}
