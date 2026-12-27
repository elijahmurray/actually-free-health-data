import HealthKit
import XCTest
@testable import OpenHealthExport

final class PayloadTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_797_062_400) // 2026-12-12T08:00:00Z

    func sampleBatch() -> HealthBatch {
        var b = HealthBatch()
        b.workouts = [WorkoutRecord(id: "W1", type: "Running", start: t0, end: t0.addingTimeInterval(45 * 60),
                                    durationMin: 45, activeKcal: 400, distanceKm: 8.1, avgHr: 150, maxHr: 172, source: "Watch")]
        b.metrics[.heartRate] = [MetricSample(id: "H1", date: t0, end: nil, qty: 61, source: "Watch")]
        b.metrics[.steps] = [MetricSample(id: "S1", date: t0, end: t0.addingTimeInterval(600), qty: 1200, source: nil)]
        b.sleep = [SleepSample(id: "Z1", start: t0, end: t0.addingTimeInterval(3600), stage: "deep", source: nil)]
        b.deleted = [DeletedRecord(type: "heart_rate", id: "OLD")]
        return b
    }

    func json(_ p: ExportPayload) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: p.encoded()) as! [String: Any]
    }

    func testPayloadShapeMatchesAgentOfficeSimpleShape() throws {
        let obj = try json(ExportPayload(batch: sampleBatch(), exportedAt: t0, appVersion: "1.0 (1)"))
        XCTAssertEqual(obj["schema"] as? String, "open-health-export/v1")
        let workouts = obj["workouts"] as! [[String: Any]]
        XCTAssertEqual(workouts.count, 1)
        let w = workouts[0]
        // Agent Office reads exactly these keys.
        XCTAssertEqual(w["type"] as? String, "Running")
        XCTAssertEqual(w["start"] as? String, "2026-12-12T08:00:00Z")
        XCTAssertEqual(w["end"] as? String, "2026-12-12T08:45:00Z")
        XCTAssertEqual(w["durationMin"] as? Double, 45)
        XCTAssertEqual(w["activeKcal"] as? Double, 400)
        XCTAssertEqual(w["distanceKm"] as? Double, 8.1)
        XCTAssertEqual(w["avgHr"] as? Double, 150)
        XCTAssertEqual(w["id"] as? String, "W1")
        XCTAssertNil(w["route"], "route is omitted unless enabled")
    }

    func testMetricsUseHealthAutoExportNamesAndUnits() throws {
        let obj = try json(ExportPayload(batch: sampleBatch(), exportedAt: t0, appVersion: "1"))
        let metrics = obj["metrics"] as! [[String: Any]]
        XCTAssertEqual(metrics.map { $0["name"] as! String }, ["heart_rate", "step_count"]) // stable order
        XCTAssertEqual(metrics[0]["units"] as? String, "count/min")
        let point = (metrics[1]["data"] as! [[String: Any]])[0]
        XCTAssertEqual(point["qty"] as? Double, 1200)
        XCTAssertEqual(point["date"] as? String, "2026-12-12T08:00:00Z")
        XCTAssertEqual(point["end"] as? String, "2026-12-12T08:10:00Z")
        XCTAssertEqual((obj["sleep"] as! [[String: Any]])[0]["stage"] as? String, "deep")
        XCTAssertEqual((obj["deleted"] as! [[String: Any]])[0]["id"] as? String, "OLD")
    }

    func testEmptyArraysAlwaysPresentAndTestFlag() throws {
        let obj = try json(.test(appVersion: "1", now: t0))
        XCTAssertEqual(obj["test"] as? Bool, true)
        for key in ["workouts", "metrics", "sleep", "deleted"] {
            XCTAssertEqual((obj[key] as? [Any])?.count, 0, key)
        }
        XCTAssertNil(obj["batch"])
    }

    func testSplitKeepsOrderAndLimit() {
        var b = sampleBatch()
        b.metrics[.heartRate] = (0..<7).map { MetricSample(id: "H\($0)", date: t0, end: nil, qty: Double($0), source: nil) }
        let parts = b.split(maxRecords: 3)
        XCTAssertEqual(parts.map(\.recordCount).reduce(0, +), b.recordCount)
        XCTAssertTrue(parts.allSatisfy { $0.recordCount <= 3 })
        XCTAssertEqual(parts.first?.workouts.first?.id, "W1")
        XCTAssertEqual(parts.flatMap { $0.metrics[.heartRate] ?? [] }.map(\.id), (0..<7).map { "H\($0)" })
        XCTAssertEqual(parts.last?.deleted.first?.id, "OLD")
        XCTAssertEqual(HealthBatch().split(maxRecords: 3).count, 0)
        XCTAssertEqual(sampleBatch().split(maxRecords: 100).count, 1)
    }

    func testVO2MaxExport() {
        let type = HealthType.vo2Max
        XCTAssertFalse(HealthType.agentOfficeTypes.contains(type))
        XCTAssertEqual(HealthKitSource.sampleType(type), HKQuantityType(.vo2Max))
        XCTAssertEqual(HealthKitSource.unit(type), HKUnit(from: "mL/(kg*min)"))
        var batch = HealthBatch()
        batch.metrics[type] = [MetricSample(id: "M", date: t0, qty: 42.5)]
        let metric = ExportPayload(batch: batch).metrics.first
        XCTAssertEqual(metric?.name, "vo2_max")
        XCTAssertEqual(metric?.units, "mL/kg/min")
        XCTAssertEqual(CSVExport.tables(for: batch).first?.filename, "vo2_max.csv")
    }

    func testCSV() {
        let tables = CSVExport.tables(for: sampleBatch())
        XCTAssertEqual(tables.map(\.filename), ["workouts.csv", "heart_rate.csv", "step_count.csv", "sleep_analysis.csv", "deleted.csv"])
        let w = tables[0].text
        XCTAssertTrue(w.hasPrefix("id,type,start,end,durationMin,activeKcal,distanceKm,avgHr,maxHr,source,routePoints\r\n"))
        XCTAssertTrue(w.contains("W1,Running,2026-12-12T08:00:00Z,2026-12-12T08:45:00Z,45,400,8.1,150,172,Watch,\r\n"))
        XCTAssertEqual(CSVExport.escape("a,\"b\""), "\"a,\"\"b\"\"\"")
        XCTAssertEqual(CSVExport.escape("plain"), "plain")
    }

    func testRounding() {
        XCTAssertEqual(rounded(1.23456, 2), 1.23)
        XCTAssertNil(rounded(.nan))
        XCTAssertNil(rounded(nil))
    }
}
