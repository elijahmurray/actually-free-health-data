import XCTest
@testable import OpenHealthExport

final class ManualExportTests: XCTestCase {
    /// Hands out prepared pages; the anchor is the index of the next one.
    private struct PagedSource: HealthDataSource {
        var pages: [HealthType: [HealthBatch]] = [:]
        var failing: [HealthType: NSError] = [:]

        func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage {
            let i = anchor.map { Int(String(decoding: $0, as: UTF8.self))! } ?? 0
            let all = pages[type] ?? []
            if let error = failing[type], i == all.count { throw error }
            let more = i + 1 < all.count || failing[type] != nil
            return FetchPage(records: i < all.count ? all[i] : HealthBatch(), anchor: Data(String(i + 1).utf8), hasMore: more)
        }
    }

    private let t0 = Date(timeIntervalSince1970: 1_797_062_400)
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("manual-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func type(_ id: String) -> HealthType { HealthType(rawValue: id)! }

    private func samples(_ prefix: String, _ n: Int) -> [MetricSample] {
        (0..<n).map { MetricSample(id: "\(prefix)\($0)", date: t0, end: nil, qty: Double($0) + 0.5, source: "Watch \"é\", left", metadata: ["k": .string("v")]) }
    }

    /// Every list the payload knows, spread over pages.
    private func everything() -> PagedSource {
        func one(_ edit: (inout HealthBatch) -> Void) -> HealthBatch { var b = HealthBatch(); edit(&b); return b }
        let protein = type("dietaryProtein"), alert = type("lowHeartRateEvent")
        var s = PagedSource()
        s.pages[.heartRate] = [one { $0.metrics[.heartRate] = samples("a", 3) }, one { $0.metrics[.heartRate] = samples("b", 2) }]
        s.pages[.steps] = [one { $0.metrics[.steps] = samples("s", 2); $0.deleted = [DeletedRecord(type: "step_count", id: "x")] }]
        s.pages[protein] = [one { $0.metrics[protein] = samples("p", 1) }]
        s.pages[alert] = [one { $0.categories[alert] = [CategorySample(id: "L", start: t0, end: t0, value: "event", rawValue: 0)] },
                          one { $0.categories[alert] = [CategorySample(id: "M", start: t0, end: t0, value: "event", rawValue: 0)] }]
        // Which type a list comes from doesn't matter to the writer.
        s.pages[.workouts] = (1...2).map { i in one {
            $0.workouts = [WorkoutRecord(id: "W\(i)", type: "Running", start: t0, end: t0, durationMin: 45, source: "Watch")]
            $0.correlations = [CorrelationRecord(id: "C\(i)", type: "food", start: t0, end: t0, samples: [.init(type: "protein", id: "p0")])]
            $0.ecg = [ECGRecord(id: "E\(i)", start: t0, end: t0, classification: "sinusRhythm", symptoms: "none", avgHr: 60, samplingHz: 512, voltageCount: 0, source: "ECG")]
            $0.heartbeatSeries = [HeartbeatSeriesRecord(id: "H\(i)", start: t0, end: t0, beats: [0, 0.9], gapsBefore: [])]
            $0.activitySummaries = [ActivitySummaryRecord(id: "R\(i)", date: "2026-12-12", activeKcal: 1, activeKcalGoal: 2, moveMin: 0, moveMinGoal: 0,
                                                          exerciseMin: 3, exerciseMinGoal: 4, standHours: 5, standHoursGoal: 6)]
            $0.stateOfMind = [StateOfMindRecord(id: "O\(i)", date: t0, kind: "dailyMood", valence: 0.5, valenceClassification: "pleasant", labels: ["calm"], associations: [])]
            $0.assessments = [AssessmentRecord(id: "Q\(i)", type: "gad7", date: t0, score: 1, risk: "none", answers: [0, 1])]
            $0.audiograms = [AudiogramRecord(id: "A\(i)", start: t0, end: t0, points: [.init(hz: 1000, leftDb: 10, rightDb: nil)])]
            $0.medicationDoses = [MedicationDoseRecord(id: "D\(i)", start: t0, end: t0, status: "taken", schedule: "asNeeded", units: "count")]
            $0.visionPrescriptions = [VisionPrescriptionRecord(id: "V\(i)", type: "glasses", issued: t0, right: .init(sphere: -1))]
            $0.characteristics = [CharacteristicRecord(id: "c\(i)", name: "blood_type", value: "O+")]
        } }
        s.pages[.sleep] = [one { $0.sleep = [SleepSample(id: "Z", start: t0, end: t0, stage: "deep", source: nil)] }]
        return s
    }

    private func merged(_ s: PagedSource) -> HealthBatch {
        var all = HealthBatch()
        for t in HealthType.sorted(s.pages.keys) { s.pages[t]!.forEach { all.append($0) } }
        all.deleted = []
        return all
    }

    private func run(_ s: PagedSource, _ format: Destination.FileFormat) async throws -> ManualExport.Output {
        try await ManualExport(source: s, format: format, parent: folder)
            .run(types: Set(s.pages.keys).union(s.failing.keys), from: .distantPast, to: t0, now: t0)
    }

    func testJSONFileHoldsTheSameAsOnePayload() async throws {
        let source = everything()
        let out = try await run(source, .json)
        XCTAssertEqual(out.files.map(\.lastPathComponent), ["health-export-20261212T080000Z.json"], "no working files left")
        XCTAssertEqual(out.records, merged(source).recordCount)
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: out.files[0])) as! NSDictionary
        let whole = try JSONSerialization.jsonObject(with: ExportPayload(batch: merged(source), exportedAt: t0).encoded()) as! NSDictionary
        XCTAssertEqual(written.count, 18, "every list is there")
        XCTAssertEqual(written, whole)
    }

    func testEmptyJSONIsStillValid() async throws {
        let out = try await run(PagedSource(pages: [.steps: []]), .json)
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: out.files[0])) as! NSDictionary
        XCTAssertEqual(written, try JSONSerialization.jsonObject(with: ExportPayload(batch: HealthBatch(), exportedAt: t0).encoded()) as! NSDictionary)
        XCTAssertEqual(out.records, 0)
    }

    func testCSVFilesHoldTheSameRows() async throws {
        let source = everything()
        let out = try await run(source, .csv)
        let tables = CSVExport.tables(for: merged(source))
        XCTAssertEqual(out.files.map(\.lastPathComponent), tables.map(\.filename).sorted())
        for t in tables {
            let lines = try String(contentsOf: XCTUnwrap(out.files.first { $0.lastPathComponent == t.filename }), encoding: .utf8).components(separatedBy: "\r\n")
            XCTAssertEqual(lines.first, t.header.joined(separator: ","))
            XCTAssertEqual(lines.sorted(), t.text.components(separatedBy: "\r\n").sorted(), t.filename)
        }
    }

    func testRecordsAfterTheEndAreLeftOut() async throws {
        var b = HealthBatch()
        b.metrics[.steps] = [MetricSample(id: "now", date: t0, end: nil, qty: 1, source: nil),
                             MetricSample(id: "later", date: t0.addingTimeInterval(1), end: nil, qty: 1, source: nil)]
        let out = try await run(PagedSource(pages: [.steps: [b]]), .json)
        XCTAssertEqual(out.records, 1)
    }

    func testOneUnreadableTypeIsLeftOut() async throws {
        var source = everything()
        source.failing[.bodyMass] = NSError(domain: "com.apple.healthkit", code: 5)
        let out = try await run(source, .json)
        XCTAssertEqual(out.unreadable, [.bodyMass])
        XCTAssertEqual(out.records, merged(source).recordCount)
    }

    func testLockedPhoneStopsAndCleansUp() async throws {
        var source = everything()
        source.failing[.heartRate] = NSError(domain: "com.apple.healthkit", code: 6)
        do { _ = try await run(source, .json); XCTFail("should throw") } catch { XCTAssertTrue(HealthErrors.isLocked(error)) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func testCancellingCleansUpAndTheNextExportReplacesTheLast() async throws {
        let source = everything(), folder = folder!, t0 = t0
        let task = Task {
            try await ManualExport(source: source, format: .csv, parent: folder)
                .run(types: Set(source.pages.keys), from: .distantPast, to: t0, now: t0) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        do { _ = try await task.value; XCTFail("should throw") } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])

        _ = try await run(source, .csv)
        _ = try await ManualExport(source: source, format: .json, parent: folder).run(types: [.steps], from: .distantPast, to: t0, now: t0.addingTimeInterval(60))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["export-20261212T080100Z"])
    }
}
