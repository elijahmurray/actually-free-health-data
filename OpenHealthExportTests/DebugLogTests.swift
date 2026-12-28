import XCTest
@testable import OpenHealthExport

final class DebugLogTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testWritesNothingWhenOff() throws {
        let log = DebugLog(directory: dir) { false }
        log.write("x"); log.woke(.steps)
        XCTAssertEqual(log.text, "")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
    }

    func testCollectsWakeUpsAndClears() {
        let log = DebugLog(directory: dir) { true }
        log.woke(.steps); log.woke(.heartRate); log.woke(.steps)
        log.write("sync started")
        let lines = log.text.split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasSuffix("HealthKit reported changes: step_count, heart_rate"))
        XCTAssertTrue(lines[1].hasSuffix("sync started"))
        log.clear()
        XCTAssertEqual(log.text, "")
    }

    func testStaysSmallAndKeepsTheNewest() {
        let log = DebugLog(directory: dir, limit: 2_000) { true }
        for i in 0..<200 { log.write("line \(i)") }
        XCTAssertLessThanOrEqual(log.text.utf8.count, 4_000)
        XCTAssertTrue(log.text.hasSuffix("line 199\n"))
    }

    func testErrorsDontCarryServerTextOrAddresses() {
        XCTAssertEqual(DebugLog.describe(DeliveryError.http(status: 500, body: "weight 80 token abc", retryAfter: nil)), "HTTP 500")
        XCTAssertFalse(DebugLog.describe(DeliveryError.transport("https://home.example", retryable: true)).contains("example"))
        let e = NSError(domain: "com.apple.healthkit", code: 6, userInfo: [NSLocalizedDescriptionKey: "secret"])
        XCTAssertEqual(DebugLog.describe(e), "com.apple.healthkit 6")
    }

    func testMissingEntitlementIsExplained() {
        let e = NSError(domain: "com.apple.healthkit", code: 4, userInfo: [NSLocalizedDescriptionKey: "Missing com.apple.developer.healthkit entitlement."])
        XCTAssertTrue(HealthErrors.isMissingEntitlement(e))
        XCTAssertTrue(HealthErrors.describe(e).contains("signed without"))
        XCTAssertFalse(HealthErrors.isMissingEntitlement(NSError(domain: "com.apple.healthkit", code: 5)))
    }
}
