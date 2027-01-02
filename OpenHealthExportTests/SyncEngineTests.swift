import XCTest
@testable import OpenHealthExport

/// A fake Health store: an append-only list of samples per type. The anchor is the index of the next unsent one,
/// like HealthKit's opaque anchor.
final class FakeSource: HealthDataSource, @unchecked Sendable {
    var samples: [HealthType: [MetricSample]] = [:]
    var deletions: [HealthType: [(afterIndex: Int, id: String)]] = [:]
    var fetches = 0
    var requestedRoutes = false
    var failWith: Error?

    func add(_ type: HealthType, _ ids: [String]) {
        samples[type, default: []] += ids.map { MetricSample(id: $0, date: Date(timeIntervalSince1970: 0), end: nil, qty: 1, source: nil) }
    }

    func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage {
        fetches += 1
        requestedRoutes = requestedRoutes || includeRoutes
        if let failWith { throw failWith }
        let start = anchor.map { Int(String(decoding: $0, as: UTF8.self))! } ?? 0
        let all = samples[type] ?? []
        let end = min(all.count, start + limit)
        var batch = HealthBatch()
        if end > start { batch.metrics[type] = Array(all[start..<end]) }
        batch.deleted = (deletions[type] ?? []).filter { $0.afterIndex >= start && $0.afterIndex < max(end, start + 1) }
            .map { DeletedRecord(type: type.metricName, id: $0.id) }
        return FetchPage(records: batch, anchor: Data(String(end).utf8), hasMore: end - start >= limit)
    }
}

final class RecordingTarget: DeliveryTarget, @unchecked Sendable {
    var pageSize: Int
    var delivered: [String] = []
    var calls = 0
    /// Fail on these call numbers (1-based).
    var failOnCalls: Set<Int> = []

    init(pageSize: Int = 100) { self.pageSize = pageSize }

    func deliver(_ records: HealthBatch, type: HealthType) async throws {
        calls += 1
        if failOnCalls.contains(calls) { throw DeliveryError.http(status: 503, body: "down", retryAfter: nil) }
        delivered += records.metrics.values.flatMap { $0.map(\.id) } + records.deleted.map { "-" + $0.id }
    }
}

final class SyncEngineTests: XCTestCase {
    let dest = Destination(name: "Test", kind: .webhook, types: [.heartRate, .steps], since: Date(timeIntervalSince1970: 0))

    func testFirstSyncSendsEverythingSecondSendsNothing() async {
        let source = FakeSource(); source.add(.heartRate, ["a", "b", "c"]); source.add(.steps, ["s1"])
        let engine = SyncEngine(source: source, anchors: MemoryAnchorStore())
        let target = RecordingTarget()

        let r1 = await engine.sync(destination: dest, types: Set(HealthType.allCases), target: target, includeRoutes: false)
        XCTAssertTrue(r1.success)
        XCTAssertEqual(target.delivered, ["a", "b", "c", "s1"])
        XCTAssertEqual(r1.sent.recordCount, 4)

        let r2 = await engine.sync(destination: dest, types: Set(HealthType.allCases), target: target, includeRoutes: false)
        XCTAssertTrue(r2.success)
        XCTAssertEqual(r2.sent.recordCount, 0)
        XCTAssertEqual(target.delivered, ["a", "b", "c", "s1"], "nothing is sent twice")
        XCTAssertEqual(target.calls, 2, "no empty posts")
    }

    func testOnlyNewDataAfterAnchor() async {
        let source = FakeSource(); source.add(.heartRate, ["a", "b"])
        let engine = SyncEngine(source: source, anchors: MemoryAnchorStore())
        let target = RecordingTarget()
        _ = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        source.add(.heartRate, ["c"])
        _ = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertEqual(target.delivered, ["a", "b", "c"])
    }

    func testFailedDeliveryKeepsAnchorSoItResends() async {
        let source = FakeSource(); source.add(.heartRate, ["a", "b"])
        let anchors = MemoryAnchorStore()
        let engine = SyncEngine(source: source, anchors: anchors)
        let target = RecordingTarget()
        target.failOnCalls = [1]

        let r1 = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertFalse(r1.success)
        XCTAssertEqual(r1.error, "HTTP 503: down")
        XCTAssertNil(anchors.anchor(destination: dest.id, type: .heartRate), "anchor must not move on failure")

        let r2 = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertTrue(r2.success)
        XCTAssertEqual(target.delivered, ["a", "b"], "the same records go again, nothing skipped")
    }

    func testPagesCommitAnchorAfterEachPage() async {
        let source = FakeSource(); source.add(.heartRate, (1...5).map { "h\($0)" })
        let anchors = MemoryAnchorStore()
        let engine = SyncEngine(source: source, anchors: anchors)
        let target = RecordingTarget(pageSize: 2)
        target.failOnCalls = [3] // pages: [h1,h2] ok, [h3,h4] ok, [h5] fails

        let r1 = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertFalse(r1.success)
        XCTAssertEqual(target.delivered, ["h1", "h2", "h3", "h4"])
        XCTAssertEqual(anchors.anchor(destination: dest.id, type: .heartRate), Data("4".utf8))

        _ = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertEqual(target.delivered, ["h1", "h2", "h3", "h4", "h5"], "resumes after the last good page")
    }

    func testDestinationsHaveIndependentAnchors() async {
        let source = FakeSource(); source.add(.heartRate, ["a"])
        let anchors = MemoryAnchorStore()
        let engine = SyncEngine(source: source, anchors: anchors)
        var other = dest; other.id = UUID()
        let t1 = RecordingTarget(), t2 = RecordingTarget()
        t2.failOnCalls = [1]
        _ = await engine.sync(destination: dest, types: [.heartRate], target: t1, includeRoutes: false)
        _ = await engine.sync(destination: other, types: [.heartRate], target: t2, includeRoutes: false)
        _ = await engine.sync(destination: other, types: [.heartRate], target: t2, includeRoutes: false)
        XCTAssertEqual(t1.delivered, ["a"])
        XCTAssertEqual(t2.delivered, ["a"])
    }

    func testOnlyDestinationAndGlobalTypes() async {
        let source = FakeSource(); source.add(.heartRate, ["a"]); source.add(.steps, ["s"])
        let engine = SyncEngine(source: source, anchors: MemoryAnchorStore())
        let target = RecordingTarget()
        // Global settings turned steps off; destination wants both.
        _ = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertEqual(target.delivered, ["a"])
    }

    func testDeletionsPassThrough() async {
        let source = FakeSource(); source.add(.heartRate, ["a"])
        source.deletions[.heartRate] = [(afterIndex: 0, id: "gone")]
        let engine = SyncEngine(source: source, anchors: MemoryAnchorStore())
        let target = RecordingTarget()
        _ = await engine.sync(destination: dest, types: [.heartRate], target: target, includeRoutes: false)
        XCTAssertEqual(target.delivered, ["a", "-gone"])
    }

    func testReadErrorIsReportedAndAnchorUntouched() async {
        let source = FakeSource(); source.add(.heartRate, ["a"])
        source.failWith = NSError(domain: "com.apple.healthkit", code: 6)
        let anchors = MemoryAnchorStore()
        let engine = SyncEngine(source: source, anchors: anchors)
        let r = await engine.sync(destination: dest, types: [.heartRate], target: RecordingTarget(), includeRoutes: false)
        XCTAssertEqual(r.error?.contains("locked"), true)
        XCTAssertTrue(anchors.all.isEmpty)
    }
}

extension SyncEngineTests {
    func testPairedScopeCeilingAndNoRoutes() async {
        let source = FakeSource()
        let engine = SyncEngine(source: source, anchors: MemoryAnchorStore())
        var d = Destination.webhook(types: [.steps, .workouts])
        d.pairedTypes = [.workouts]
        _ = await engine.sync(destination: d, types: d.types, target: RecordingTarget(), includeRoutes: true)
        XCTAssertEqual(source.fetches, 1)
        XCTAssertFalse(source.requestedRoutes)
    }
}
