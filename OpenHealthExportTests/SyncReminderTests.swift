import XCTest
@testable import OpenHealthExport

final class SyncReminderTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func hours(_ h: Double) -> Date { now.addingTimeInterval(h * 3600) }

    func destination(_ name: String, enabled: Bool = true) -> Destination {
        Destination(name: name, kind: .webhook, enabled: enabled, types: [.steps], since: Date(timeIntervalSince1970: 0))
    }

    func testEachEnabledDestinationGetsItsOwnDate() {
        let a = destination("A"), b = destination("B"), paused = destination("Paused", enabled: false)
        let successes = [a.id: hours(-1), b.id: hours(-4), paused.id: hours(-1)]
        let due = SyncReminder.hours6.due([a, b, paused], since: hours(-10), now: now) { successes[$0] }
        XCTAssertEqual(due.map(\.destination.name), ["A", "B"])
        XCTAssertEqual(due.map(\.date), [hours(5), hours(2)])
    }

    func testDestinationPastItsTimeIsLeftOutWhileTheOtherStays() {
        let a = destination("A"), b = destination("B")
        let successes = [a.id: hours(-7), b.id: hours(-1)]
        let due = SyncReminder.hours6.due([a, b], since: hours(-10), now: now) { successes[$0] }
        XCTAssertEqual(due.map(\.destination.name), ["B"])
    }

    func testCountsFromSinceWhenThatIsLaterOrNothingEverSynced() {
        let never = SyncReminder.day1.due([destination("A")], since: hours(-2), now: now) { _ in nil }
        XCTAssertEqual(never.map(\.date), [hours(22)])
        // Changing the setting moves `since` to now, so an overdue destination gets a full period.
        let overdue = SyncReminder.hours6.due([destination("A")], since: now, now: now) { _ in self.hours(-48) }
        XCTAssertEqual(overdue.map(\.date), [hours(6)])
    }

    func testSettingsSavedByEarlierVersionsStillDecode() throws {
        let old = Data(#"{"includeRoutes":false,"onboarded":true,"types":["steps"]}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: old)
        XCTAssertTrue(settings.onboarded)
        XCTAssertNil(settings.reminder)
    }
}
