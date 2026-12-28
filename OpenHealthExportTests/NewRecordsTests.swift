import HealthKit
import XCTest
@testable import OpenHealthExport

/// Everything that was added after payload version 1.0 of the app: optional arrays, metadata, extra CSV tables.
final class NewRecordsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_797_062_400)

    private func fullBatch() -> HealthBatch {
        var b = HealthBatch()
        b.metrics[HealthType(rawValue: "dietaryProtein")!] =
            [MetricSample(id: "P", date: t0, end: nil, qty: 20, source: "Food app", metadata: ["ExampleFoodLogId": .string("meal-1")])]
        b.categories[HealthType(rawValue: "lowHeartRateEvent")!] =
            [CategorySample(id: "L", start: t0, end: t0, value: "event", rawValue: 0, source: "Watch")]
        b.correlations = [CorrelationRecord(id: "C", type: "blood_pressure", start: t0, end: t0, samples: [.init(type: "blood_pressure_systolic", id: "S")])]
        b.ecg = [ECGRecord(id: "E", start: t0, end: t0, classification: "sinusRhythm", symptoms: "none", avgHr: 60, samplingHz: 512,
                           voltageCount: 2, microvolts: [1.5, -2], source: "ECG")]
        b.heartbeatSeries = [HeartbeatSeriesRecord(id: "H", start: t0, end: t0, beats: [0, 0.9, 2.8], gapsBefore: [2])]
        b.activitySummaries = [ActivitySummaryRecord(id: "activity_summary-2026-12-12", date: "2026-12-12", activeKcal: 500, activeKcalGoal: 600,
                                                     moveMin: 0, moveMinGoal: 0, exerciseMin: 30, exerciseMinGoal: 30, standHours: 11, standHoursGoal: 12)]
        b.audiograms = [AudiogramRecord(id: "A", start: t0, end: t0, points: [.init(hz: 1000, leftDb: 10, rightDb: nil)])]
        b.characteristics = [CharacteristicRecord(id: "blood_type", name: "blood_type", value: "O+")]
        return b
    }

    private func json(_ b: HealthBatch) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: ExportPayload(batch: b, exportedAt: t0, appVersion: "1").encoded()) as! [String: Any]
    }

    func testNewArraysOnlyAppearWhenUsed() throws {
        var old = HealthBatch()
        old.metrics[.steps] = [MetricSample(id: "S", date: t0, end: nil, qty: 1, source: nil)]
        let plain = try json(old)
        XCTAssertEqual(Set(plain.keys).intersection(["categories", "correlations", "ecg", "heartbeatSeries", "activitySummaries", "stateOfMind",
                                                     "assessments", "audiograms", "medicationDoses", "visionPrescriptions", "characteristics"]), [])
        let sample = ((plain["metrics"] as! [[String: Any]])[0]["data"] as! [[String: Any]])[0]
        XCTAssertNil(sample["metadata"])

        let full = try json(fullBatch())
        XCTAssertEqual(full["schema"] as? String, "open-health-export/v1")
        for key in ["categories", "correlations", "ecg", "heartbeatSeries", "activitySummaries", "audiograms", "characteristics"] {
            XCTAssertEqual((full[key] as? [Any])?.count, 1, key)
        }
        let protein = ((full["metrics"] as! [[String: Any]])[0]["data"] as! [[String: Any]])[0]
        XCTAssertEqual(protein["metadata"] as? [String: String], ["ExampleFoodLogId": "meal-1"])
        XCTAssertEqual(protein["source"] as? String, "Food app")
    }

    func testCSVTables() {
        let tables = Dictionary(uniqueKeysWithValues: CSVExport.tables(for: fullBatch()).map { ($0.filename, $0) })
        XCTAssertEqual(Set(tables.keys), ["protein.csv", "low_heart_rate_event.csv", "correlations.csv", "ecg.csv", "ecg_voltages.csv", "heartbeat_series.csv",
                                          "activity_summary.csv", "audiogram.csv", "characteristics.csv", "sample_metadata.csv"])
        for t in tables.values { XCTAssertTrue(t.rows.allSatisfy { $0.count == t.header.count }, t.filename) }
        XCTAssertEqual(tables["protein.csv"]?.header, ["id", "date", "end", "qty", "units", "source"], "the old layout stays")
        XCTAssertEqual(tables["sample_metadata.csv"]?.rows, [["protein", "P", "ExampleFoodLogId", "meal-1"]])
        XCTAssertEqual(tables["ecg_voltages.csv"]?.rows.map(\.last), ["1.5", "-2"])
        XCTAssertEqual(tables["heartbeat_series.csv"]?.rows.map { $0[4] }, ["false", "false", "true"])
        XCTAssertEqual(tables["audiogram.csv"]?.rows.first?[5], "", "a missing ear stays empty")
    }

    private func detailedWorkout() -> WorkoutRecord {
        let hr = WorkoutStat(name: "heart_rate", units: "count/min", avg: 150, min: 90, max: 176)
        let zones = WorkoutZones(name: "heart_rate", units: "count/min", setBy: "system",
                                 zones: [.init(max: 130, durationMin: 5), .init(min: 130, durationMin: 40)])
        let end = t0.addingTimeInterval(2700)
        return WorkoutRecord(id: "W", type: "Running", start: t0, end: end, durationMin: 45,
                             route: [RoutePoint(t: t0, lat: 1, lon: 2, alt: 3, speed: 2.9, acc: 4)],
                             stats: [WorkoutStat(name: "step_count", units: "count", sum: 7000), hr], zones: [zones],
                             events: [WorkoutEvent(type: "lap", start: t0, end: end), WorkoutEvent(type: "pause", start: t0)],
                             activities: [WorkoutPart(id: "P", type: "Running", start: t0, end: end, durationMin: 45, stats: [hr], zones: [zones])])
    }

    func testWorkoutDetailsInJSONMatchTheDocs() throws {
        var b = HealthBatch(); b.workouts = [detailedWorkout()]
        let ours = (try json(b)["workouts"] as! [[String: Any]])[0]
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample-payload", withExtension: "json"))
        let doc = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let shown = try XCTUnwrap((doc["workouts"] as! [[String: Any]]).first { $0["activities"] != nil })
        for key in ["stats", "zones", "events", "activities", "route"] {
            let keys = { (w: [String: Any]) in Set((w[key] as? [[String: Any]] ?? []).flatMap(\.keys)) }
            XCTAssertEqual(keys(ours), keys(shown), key)
        }
        b.workouts[0] = WorkoutRecord(id: "W", type: "Running", start: t0, end: t0, durationMin: 0)
        XCTAssertEqual(Set((try json(b)["workouts"] as! [[String: Any]])[0].keys), ["id", "type", "start", "end", "durationMin"], "nothing new when there's nothing to say")
    }

    func testWorkoutDetailsInCSV() {
        var b = HealthBatch(); b.workouts = [detailedWorkout()]
        let tables = Dictionary(uniqueKeysWithValues: CSVExport.tables(for: b).map { ($0.filename, $0) })
        XCTAssertEqual(Set(tables.keys), ["workouts.csv", "workout_stats.csv", "workout_zones.csv", "workout_events.csv", "workout_activities.csv"])
        for t in tables.values { XCTAssertTrue(t.rows.allSatisfy { $0.count == t.header.count }, t.filename) }
        XCTAssertEqual(tables["workout_stats.csv"]?.rows.map { $0[1] }, ["", "", "P"])
        XCTAssertEqual(tables["workout_zones.csv"]?.rows[0], ["W", "", "heart_rate", "count/min", "system", "1", "", "130", "5"])
    }

    func testCountAppendAndSplitCoverEveryField() {
        let b = fullBatch()
        XCTAssertEqual(b.recordCount, 8)
        var merged = HealthBatch()
        let parts = b.split(maxRecords: 1)
        XCTAssertEqual(parts.map(\.recordCount), Array(repeating: 1, count: 8))
        parts.forEach { merged.append($0) }
        XCTAssertEqual(merged, b)
    }

    func testMetadataValuesRoundTrip() throws {
        let m: Metadata = ["a": .bool(true), "b": .number(1), "c": .string("x"), "d": .number(0)]
        XCTAssertEqual(try JSONDecoder().decode(Metadata.self, from: JSONEncoder().encode(m)), m)
    }

    func testSamplePayloadInDocsUsesRealNamesUnitsAndKeys() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample-payload", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let doc = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let known = Dictionary(uniqueKeysWithValues: HealthType.allCases.map { ($0.metricName, $0) })
        for m in doc["metrics"] as! [[String: Any]] {
            let name = m["name"] as! String
            XCTAssertEqual(known[name]?.units, m["units"] as? String, name)
        }
        for c in doc["categories"] as? [[String: Any]] ?? [] { XCTAssertNotNil(known[c["name"] as! String]) }
        // Every array we can write is shown in the sample, with the same keys.
        let real = try json(fullBatch())
        XCTAssertEqual(Set(real.keys).subtracting(doc.keys), [])
        for key in ["ecg", "heartbeatSeries", "activitySummaries", "correlations", "audiograms", "characteristics"] {
            let ours = Set((real[key] as! [[String: Any]])[0].keys), theirs = Set((doc[key] as? [[String: Any]])?.first?.keys.map { $0 } ?? [])
            XCTAssertEqual(ours.subtracting(theirs), [], key)
        }
    }

    func testJSONFilesFromTheSameSecondDontReplaceEachOther() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = t0
        let target = FileTarget(folder: dir, format: .json, now: { time })
        for _ in 0..<3 { try target.write(fullBatch(), type: .steps) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 3)
    }

    // MARK: Files from version 1.0

    func testOldSettingsSurvive() throws {
        let old = #"{"includeRoutes":true,"onboarded":true,"types":["steps","heartRate","typeFromTheFuture"]}"#
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        XCTAssertTrue(s.onboarded)
        XCTAssertTrue(s.includeRoutes)
        XCTAssertEqual(s.types, [.steps, .heartRate])
        XCTAssertFalse(s.includeMetadata, "an existing setup doesn't suddenly send more")
        XCTAssertEqual(s.syncMode, .automatic)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)), s)
    }

    func testOldDestinationSurvives() throws {
        let new = Destination(name: "Server", kind: .webhook, types: [.steps, .sleep], since: t0, url: "https://example.com/health")
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(new)) as! [String: Any]
        obj["types"] = ["steps", "sleep", "typeFromTheFuture"]
        let d = try JSONDecoder().decode(Destination.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertEqual(d, new)
    }

    func testAnchorKeysAreUnchanged() {
        let id = UUID()
        XCTAssertEqual(MemoryAnchorStore.key(id, .heartRate), "\(id.uuidString).heartRate")
        XCTAssertEqual(MemoryAnchorStore.key(id, .workouts), "\(id.uuidString).workouts")
    }

    func testDistanceFitsTheActivity() {
        func first(_ a: HKWorkoutActivityType) -> HKQuantityType? { HealthKitSource.orderedDistanceTypes(for: a).first }
        XCTAssertEqual(first(.downhillSkiing), HKQuantityType(.distanceDownhillSnowSports))
        XCTAssertEqual(first(.cycling), HKQuantityType(.distanceCycling))
        XCTAssertEqual(first(.swimming), HKQuantityType(.distanceSwimming))
        XCTAssertEqual(first(.running), HKQuantityType(.distanceWalkingRunning))
        XCTAssertEqual(Set(HealthKitSource.orderedDistanceTypes(for: .cycling)), Set(HealthKitSource.workoutDistanceTypes), "the others stay as a fallback")
    }
}
