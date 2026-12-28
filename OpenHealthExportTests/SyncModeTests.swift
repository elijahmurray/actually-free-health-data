import XCTest
@testable import OpenHealthExport

/// Blocks each fetch until the test lets it go, so tests can act in the middle of a sync.
private final class GatedSource: HealthDataSource, @unchecked Sendable {
    let base = FakeSource()
    private let lock = NSLock()
    private var isOpen = false
    private var started = 0
    var fetchesStarted: Int { lock.withLock { started } }
    func open() { lock.withLock { isOpen = true } }

    func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage {
        lock.withLock { started += 1 }
        while !lock.withLock({ isOpen }) { try await Task.sleep(nanoseconds: 2_000_000) }
        return try await base.fetch(type, anchor: anchor, since: since, limit: limit, includeRoutes: includeRoutes)
    }
}

private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T { get { lock.withLock { stored } } set { lock.withLock { stored = newValue } } }
}

final class SyncModeTests: XCTestCase {
    private let anchors = MemoryAnchorStore()
    private let log = SyncLog(filename: "test.json", persist: false)
    private let target = RecordingTarget()
    private let settings = Box(AppSettings())
    private let dest = Destination(name: "Test", kind: .webhook, types: [.steps], since: Date(timeIntervalSince1970: 0))

    override func setUp() {
        settings.value.onboarded = true
        settings.value.types = [.steps]
    }

    private func coordinator(_ source: HealthDataSource, destinations: [Destination]? = nil) -> SyncCoordinator {
        let settings = settings, target = target, list = destinations ?? [dest]
        return SyncCoordinator(environment: .init(settings: { settings.value }, destinations: { list }, source: { _ in source },
                                                  anchors: anchors, log: log, target: { _ in target }))
    }

    private func wait(_ what: String, until condition: @escaping () -> Bool) async throws {
        for _ in 0..<2000 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out: \(what)")
    }

    func testWhichTriggerMayStartASync() async {
        let automatic: [SyncTrigger] = [.appOpened, .healthKit, .backgroundRefresh]
        let expected: [SyncMode: Set<SyncTrigger>] = [
            .automatic: Set(automatic + [.manual, .shortcut]),
            .shortcutOnly: [.manual, .shortcut],
        ]
        for mode in SyncMode.allCases {
            settings.value.syncMode = mode
            for trigger in automatic + [.manual, .shortcut] {
                let source = FakeSource()
                let outcome = await coordinator(source).syncAll(trigger: trigger)
                let allowed = expected[mode]!.contains(trigger)
                XCTAssertEqual(outcome.status, allowed ? .ran : .notAllowed, "\(mode) \(trigger)")
                XCTAssertEqual(source.fetches, allowed ? 1 : 0, "\(mode) \(trigger)")
            }
        }
    }

    func testNothingRunsBeforeSetupOrWithoutDestinations() async {
        let source = FakeSource()
        let none = await coordinator(source, destinations: []).syncAll(trigger: .shortcut)
        XCTAssertEqual(none.status, .noDestinations)
        settings.value.onboarded = false
        let early = await coordinator(source).syncAll(trigger: .shortcut)
        XCTAssertEqual(early.status, .notOnboarded)
        XCTAssertEqual(source.fetches, 0)
    }

    func testRequestsDuringASyncShareTheNextOne() async throws {
        let source = GatedSource(); source.base.add(.steps, ["a", "b"])
        let c = coordinator(source)
        async let first = c.syncAll(trigger: .healthKit)
        try await wait("first sync") { source.fetchesStarted == 1 }
        async let second = c.syncAll(trigger: .shortcut)
        async let third = c.syncAll(trigger: .appOpened)
        try await Task.sleep(nanoseconds: 50_000_000)
        source.open()
        let outcomes = await [first, second, third]
        XCTAssertEqual(outcomes.map(\.status), [.ran, .ran, .ran])
        XCTAssertEqual(target.delivered, ["a", "b"], "nothing twice")
        XCTAssertEqual(outcomes[0].recordCount, 2)
        XCTAssertEqual(source.fetchesStarted, 2, "the two waiting requests share one sync")
        XCTAssertEqual(log.entries.map(\.trigger), [.shortcut, .healthKit])
    }

    func testOnlyThePickedDestinationsSync() async throws {
        let source = FakeSource(); source.add(.steps, ["a"])
        let other = Destination(name: "Other", kind: .webhook, types: [.steps], since: Date(timeIntervalSince1970: 0))
        var paused = other; paused.id = UUID(); paused.enabled = false
        let c = coordinator(source, destinations: [dest, other, paused])
        let one = await c.syncAll(trigger: .shortcut, only: [other.id])
        XCTAssertEqual(one.entries.map(\.name), ["Other"])
        XCTAssertNil(anchors.anchor(destination: dest.id, type: .steps))
        for gone in [paused.id, UUID()] {
            let none = await c.syncAll(trigger: .shortcut, only: [gone])
            XCTAssertEqual(none.status, .noDestinations, "never falls back to all")
        }
        XCTAssertEqual(target.delivered, ["a"])
    }

    func testSharedSyncAnswersEachWithItsOwnDestinations() async throws {
        let source = GatedSource(); source.base.add(.steps, ["a"])
        let other = Destination(name: "Other", kind: .webhook, types: [.steps], since: Date(timeIntervalSince1970: 0))
        let c = coordinator(source, destinations: [dest, other])
        let blocker = Task { await c.syncAll(trigger: .shortcut, only: [dest.id]) }
        try await wait("blocker") { source.fetchesStarted == 1 }
        let picked = Task { await c.syncAll(trigger: .shortcut, only: [other.id]) }
        let all = Task { await c.syncAll(trigger: .healthKit) }
        try await Task.sleep(nanoseconds: 50_000_000)
        source.open()
        let names = [await blocker.value, await picked.value, await all.value].map { $0.entries.map(\.name) }
        XCTAssertEqual(names, [["Test"], ["Other"], ["Test", "Other"]])
    }

    func testProgressCountsTypesAndRecords() async {
        let source = FakeSource(); source.add(.heartRate, ["h1", "h2", "h3"]); source.add(.steps, ["s"])
        var d = dest; d.types = [.heartRate, .steps]
        target.pageSize = 2
        let seen = Box<[SyncProgress]>([])
        _ = await SyncEngine(source: source, anchors: anchors)
            .sync(destination: d, types: [.heartRate, .steps], target: target, includeRoutes: false) { p in seen.value += [p] }
        XCTAssertEqual(seen.value.map(\.type), [.heartRate, .heartRate, .heartRate, .steps, .steps])
        XCTAssertEqual(seen.value.map(\.finishedTypes), [0, 0, 0, 1, 1])
        XCTAssertEqual(seen.value.map(\.records), [0, 2, 3, 3, 4])
    }

    func testShortcutCountsEachTypeOnce() {
        let progress = Progress(), counter = ShortcutProgress(progress, types: 3)
        func report(_ type: HealthType, _ destination: String = "A") {
            counter.report(SyncProgress(type: type, finishedTypes: 0, totalTypes: 2, records: 0, destination: destination))
        }
        report(.heartRate)
        XCTAssertEqual(progress.completedUnitCount, 0)
        XCTAssertTrue(progress.localizedAdditionalDescription.hasPrefix("1 "), progress.localizedAdditionalDescription)
        let before = progress.fractionCompleted
        for _ in 0..<50 { report(.heartRate) }
        XCTAssertGreaterThan(progress.fractionCompleted, before, "many pages still count as progress")
        XCTAssertEqual(progress.completedUnitCount, 0)
        report(.steps); report(.steps)
        XCTAssertEqual(progress.completedUnitCount, 1)
        report(.steps, "B")
        XCTAssertEqual(progress.completedUnitCount, 2)
        XCTAssertTrue(progress.localizedAdditionalDescription.hasPrefix("3 "), "the last one counts while it runs")
        XCTAssertLessThan(progress.fractionCompleted, 1)
        report(.sleep, "B"); report(.workouts, "B")
        XCTAssertEqual(progress.completedUnitCount, 3)
        counter.finish()
        XCTAssertEqual(progress.completedUnitCount, 3)
        XCTAssertEqual(progress.fractionCompleted, 1)
    }

    func testReminderIsForTheNextDestinationToRunOut() {
        let now = Date(timeIntervalSince1970: 1_797_062_400), hour = 3600.0
        var a = dest, b = dest, never = dest, paused = dest
        a.name = "A"; b.id = UUID(); b.name = "B"; never.id = UUID(); never.name = "Never"; paused.id = UUID(); paused.enabled = false
        let last = [a.id: now - 30 * hour, b.id: now - 2 * hour]
        func next(_ list: [Destination], since: Date) -> SyncReminder.Due? {
            SyncReminder.next(hours: 24, since: since, destinations: list, lastSuccess: { last[$0] }, now: now)
        }
        let old = now - 100 * hour
        XCTAssertEqual(next([a, b, paused], since: old), .init(date: now + 22 * hour, name: "B"), "A had its reminder")
        XCTAssertEqual(next([a, b], since: now - 10 * hour), .init(date: now + 14 * hour, name: "A"), "a gap from before it was on doesn't count")
        XCTAssertEqual(next([never], since: now), .init(date: now + 24 * hour, name: "Never"))
        XCTAssertNil(next([paused], since: now))
        XCTAssertEqual([12, 24, 72].map(SyncReminder.title), ["12 hours", "1 day", "3 days"])
    }

    func testResettingDuringASyncStartsOver() async throws {
        let source = GatedSource(); source.base.add(.steps, ["a", "b"])
        anchors.setAnchor(Data("1".utf8), destination: dest.id, type: .steps)
        let c = coordinator(source)
        let work = Task { await c.syncAll(trigger: .manual) }
        try await wait("start") { source.fetchesStarted == 1 }
        anchors.reset(destination: dest.id)
        source.open()
        _ = await work.value
        _ = await c.syncAll(trigger: .manual)
        XCTAssertEqual(target.delivered, ["b", "a", "b"], "everything goes again, not just what's left")
    }

    func testCancellingOneWaiterKeepsTheSyncForTheOther() async throws {
        let source = GatedSource(); source.base.add(.steps, ["a"])
        let c = coordinator(source)
        let blocker = Task { await c.syncAll(trigger: .manual) }
        try await wait("blocker") { source.fetchesStarted == 1 }
        let shortcut = Task { await c.syncAll(trigger: .shortcut) }
        let app = Task { await c.syncAll(trigger: .appOpened) }
        try await Task.sleep(nanoseconds: 50_000_000)
        shortcut.cancel()
        let cancelled = await shortcut.value
        XCTAssertEqual(cancelled.status, .cancelled)
        source.open()
        let a = await blocker.value, b = await app.value
        XCTAssertEqual([a.status, b.status], [.ran, .ran])
        XCTAssertEqual(target.delivered, ["a"])
    }

    func testCancellingTheOnlyWaiterStopsAndLosesNothing() async throws {
        let source = GatedSource(); source.base.add(.steps, ["a", "b"])
        let c = coordinator(source)
        let work = Task { await c.syncAll(trigger: .shortcut) }
        try await wait("start") { source.fetchesStarted == 1 }
        work.cancel()
        let outcome = await work.value
        XCTAssertEqual(outcome.status, .cancelled)
        XCTAssertNil(anchors.anchor(destination: dest.id, type: .steps))
        source.open()
        let next = await c.syncAll(trigger: .shortcut)
        XCTAssertEqual(next.recordCount, 2)
        XCTAssertEqual(target.delivered, ["a", "b"])
    }

    func testDeadlineStopsBetweenPagesAndTheNextSyncContinues() async {
        let source = FakeSource(); source.add(.steps, ["a", "b", "c"])
        target.pageSize = 1
        let engine = SyncEngine(source: source, anchors: anchors)
        let deadline = Date(timeIntervalSinceNow: 0.2)
        let r1 = await engine.sync(destination: dest, types: [.steps], target: target, includeRoutes: false, deadline: deadline) { p in
            if p.records > 0 { Thread.sleep(forTimeInterval: 0.25) }
        }
        XCTAssertTrue(r1.success)
        XCTAssertTrue(r1.incomplete)
        XCTAssertEqual(target.delivered, ["a"])
        let r2 = await engine.sync(destination: dest, types: [.steps], target: target, includeRoutes: false)
        XCTAssertFalse(r2.incomplete)
        XCTAssertEqual(target.delivered, ["a", "b", "c"])
    }

    func testLockedPhoneIsAFailureAndKeepsTheAnchor() async throws {
        let source = FakeSource(); source.add(.steps, ["a"])
        source.failWith = NSError(domain: "com.apple.healthkit", code: 6)
        let c = coordinator(source)
        let locked = await c.syncAll(trigger: .shortcut)
        XCTAssertTrue(locked.locked)
        XCTAssertEqual(locked.failures.count, 1)
        XCTAssertEqual(log.entries.first?.success, false)
        XCTAssertThrowsError(try ShortcutReply(locked, phoneUnlocked: false)) { XCTAssertEqual($0 as? ShortcutError, .locked(sent: 0)) }
        source.failWith = nil
        let after = await c.syncAll(trigger: .shortcut)
        XCTAssertEqual(try ShortcutReply(after, phoneUnlocked: true).records, 1)
    }

    func testOneUnreadableTypeDoesntHoldUpTheOthers() async {
        struct Picky: HealthDataSource {
            let base: FakeSource
            func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage {
                if type == .heartRate { throw NSError(domain: "com.apple.healthkit", code: 5) }
                return try await base.fetch(type, anchor: anchor, since: since, limit: limit, includeRoutes: includeRoutes)
            }
        }
        let source = FakeSource(); source.add(.steps, ["s"])
        var d = dest; d.types = [.heartRate, .steps]
        let r = await SyncEngine(source: Picky(base: source), anchors: anchors)
            .sync(destination: d, types: [.heartRate, .steps], target: target, includeRoutes: false)
        XCTAssertEqual(target.delivered, ["s"])
        XCTAssertFalse(r.success)
        XCTAssertTrue(r.error?.contains("permission") == true)
    }

    // MARK: What the Shortcuts action says

    private func outcome(_ edit: (inout DestinationSyncResult) -> Void) -> SyncOutcome {
        var r = DestinationSyncResult()
        edit(&r)
        return SyncOutcome(status: .ran, entries: [.init(name: "Server", result: r)])
    }

    func testShortcutReplies() throws {
        func text(_ r: LocalizedStringResource, _ language: String = "en") -> String {
            var r = r
            r.locale = Locale(identifier: language)
            return String(localized: r)
        }
        let statuses: [(SyncOutcome.Status, ShortcutError)] = [
            (.notOnboarded, .notSetUp), (.noDestinations, .noDestinations), (.cancelled, .outOfTime),
        ]
        XCTAssertThrowsError(try ShortcutReply(SyncOutcome(status: .noDestinations), phoneUnlocked: true, picked: true)) {
            XCTAssertEqual($0 as? ShortcutError, .pickedUnavailable)
        }
        for (status, error) in statuses {
            XCTAssertThrowsError(try ShortcutReply(SyncOutcome(status: status), phoneUnlocked: true)) { XCTAssertEqual($0 as? ShortcutError, error) }
        }
        XCTAssertThrowsError(try ShortcutReply(outcome { $0.error = "HTTP 503" }, phoneUnlocked: true)) {
            XCTAssertEqual($0 as? ShortcutError, .failed(details: "Server: HTTP 503", sent: 0))
            XCTAssertEqual(text(($0 as! ShortcutError).message), "The sync had errors. Records sent: 0.\nServer: HTTP 503")
        }
        let percent = ShortcutError.failed(details: "100% %@ %d", sent: 0)
        XCTAssertEqual(String(localized: percent.localizedStringResource), String(localized: percent.message), "already translated text isn't a format")
        let two = try ShortcutReply(outcome { $0.sent.deleted = 2 }, phoneUnlocked: true)
        XCTAssertEqual(two.records, 2)
        XCTAssertEqual(text(two.message), "Sent 2 records.")
        XCTAssertEqual(text(two.message, "de"), "2 Datensätze gesendet.")
        let one = try ShortcutReply(outcome { $0.sent.deleted = 1 }, phoneUnlocked: true)
        XCTAssertEqual(text(one.message), "Sent 1 record.")
        XCTAssertEqual(text(one.message, "de"), "1 Datensatz gesendet.")
        let more = try ShortcutReply(outcome { $0.incomplete = true }, phoneUnlocked: true)
        XCTAssertTrue(text(more.message).contains("Run the shortcut again"))
        XCTAssertTrue(text(try ShortcutReply(outcome { _ in }, phoneUnlocked: true).message).contains("up to date"))
        XCTAssertTrue(text(try ShortcutReply(outcome { _ in }, phoneUnlocked: false).message).contains("locked"), "never claims to be up to date")
        XCTAssertEqual(text(SyncHealthDataIntent.title, "de"), "Gesundheitsdaten synchronisieren")
    }
}
