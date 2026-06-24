import XCTest
import SwiftData
@testable import Headstart

/// Integration tests for the live logic: the rules-based ForesightEngine (the always-on fallback)
/// and the local SwiftData container wiring.
@MainActor
final class HeadstartLogicTests: XCTestCase {

    private func memoryModel() -> ModelContainer {
        let schema = Schema([
            Week.self, Warning.self, Bill.self, Deadline.self,
            SignalSource.self, PaydayAnchor.self, PatternInsight.self, DailySnapshot.self
        ])
        return try! ModelContainer(for: schema,
                                   configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func evt(_ title: String, _ startOffsetMin: Int, _ durMin: Int,
                     day: Int = 0, location: String? = nil) -> CalEvent {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: day, to: cal.startOfDay(for: .now))!
        let start = base.addingTimeInterval(Double(startOffsetMin) * 60)
        let end = start.addingTimeInterval(Double(durMin) * 60)
        return CalEvent(id: UUID().uuidString, title: title, start: start, end: end,
                        isAllDay: false, location: location)
    }

    // MARK: Overlap detection

    func testDetectsOverlappingEvents() {
        let a = evt("Standup", 9 * 60, 60)       // 9:00–10:00
        let b = evt("Client call", 9 * 60 + 30, 60) // 9:30–10:30 overlaps
        let out = ForesightEngine.detect(.init(events: [a, b], bills: [], deadlines: [], paydays: []))
        XCTAssertTrue(out.contains { $0.category == WarningCategory.overbooked.rawValue && $0.severity == Severity.high.rawValue },
                      "overlapping events should produce a high-severity overbooked warning")
    }

    // MARK: Overbooked day (3+ events)

    func testDetectsOverbookedDay() {
        let day1 = 1
        let evs = [evt("A", 9 * 60, 30, day: day1),
                   evt("B", 11 * 60, 30, day: day1),
                   evt("C", 14 * 60, 30, day: day1)]
        let out = ForesightEngine.detect(.init(events: evs, bills: [], deadlines: [], paydays: []))
        XCTAssertTrue(out.contains { $0.headline.contains("overbooked") },
                      "3 events in a day should be flagged as overbooked")
    }

    // MARK: No-buffer back-to-back

    func testDetectsNoBuffer() {
        let a = evt("Sync", 9 * 60, 60, day: 2)          // 9–10
        let b = evt("Review", 10 * 60 + 2, 30, day: 2)   // 10:02 (2 min gap)
        let out = ForesightEngine.detect(.init(events: [a, b], bills: [], deadlines: [], paydays: []))
        XCTAssertTrue(out.contains { $0.category == WarningCategory.noBuffer.rawValue || $0.category == WarningCategory.travelConflict.rawValue },
                      "a 2-minute gap should produce a no-buffer warning")
    }

    // MARK: Money collision near payday

    func testDetectsMoneyCollisionBeforePayday() {
        let cal = Calendar.current
        let billDue = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: .now))!
        let payday = cal.date(byAdding: .day, value: 3, to: cal.startOfDay(for: .now))! // 1 day after bill
        let bill = Bill(name: "Storage", amount: 14, nextDue: billDue)
        let pay = PaydayAnchor(label: "Payday", dayOfMonth: 1, nextDate: payday)
        let out = ForesightEngine.detect(.init(events: [], bills: [bill], deadlines: [], paydays: [pay]))
        XCTAssertTrue(out.contains { $0.category == WarningCategory.moneyCollision.rawValue && $0.headline.contains("before payday") },
                      "a bill landing right before payday should be a money collision")
    }

    // MARK: Deadline crunch

    func testDetectsDeadlineThisWeek() {
        let cal = Calendar.current
        let due = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now))!
        let dl = Deadline(title: "Ship deck", dueDate: due, source: "manual")
        let out = ForesightEngine.detect(.init(events: [], bills: [], deadlines: [dl], paydays: []))
        XCTAssertTrue(out.contains { $0.category == WarningCategory.forgottenDeadline.rawValue },
                      "a deadline this week should be surfaced")
    }

    func testEmptyInputProducesNoWarnings() {
        let out = ForesightEngine.detect(.init(events: [], bills: [], deadlines: [], paydays: []))
        XCTAssertTrue(out.isEmpty)
    }

    // MARK: Ranking (severity desc)

    func testWarningsRankedBySeverity() {
        let a = evt("Standup", 9 * 60, 60)
        let b = evt("Client call", 9 * 60 + 30, 60)   // high (overlap)
        let cal = Calendar.current
        let due = cal.date(byAdding: .day, value: 5, to: cal.startOfDay(for: .now))!
        let bill = Bill(name: "Music", amount: 5, nextDue: due)   // low severity renewal
        let out = ForesightEngine.detect(.init(events: [a, b], bills: [bill], deadlines: [], paydays: []))
        XCTAssertFalse(out.isEmpty)
        let first = Severity(rawValue: out.first!.severity) ?? .low
        let last = Severity(rawValue: out.last!.severity) ?? .high
        XCTAssertGreaterThanOrEqual(first.rank, last.rank, "more severe warnings should sort first")
    }

    // MARK: AppModel container + CRUD

    func testAppModelStoresBillAndDeadline() {
        let model = AppModel(container: memoryModel())
        model.addBill(name: "Cloud", amount: 14, dueDay: 1, cadence: .monthly, nextDue: .now)
        model.addDeadline(title: "Send deck", dueDate: .now)
        XCTAssertEqual(model.bills().count, 1)
        XCTAssertEqual(model.deadlines().count, 1)
        XCTAssertTrue(model.hasAnySignal)
    }

    func testDefaultSourcesSeeded() {
        let model = AppModel(container: memoryModel())
        let kinds = Set(model.sources().map { $0.kind })
        XCTAssertTrue(kinds.contains("calendar"))
        XCTAssertTrue(kinds.contains("bills"))
        XCTAssertTrue(kinds.contains("mail"))
    }

    func testWarningActionsChangeStatus() {
        let model = AppModel(container: memoryModel())
        let week = Week()
        model.context.insert(week)
        let w = Warning(category: .overbooked, severity: .high, headline: "X")
        w.week = week
        model.context.insert(w)
        week.warnings = [w]
        try? model.context.save()

        model.snooze(w, days: 1)
        XCTAssertEqual(w.statusValue, .snoozed)
        XCTAssertNotNil(w.snoozedUntil)
        model.reactivate(w)
        XCTAssertEqual(w.statusValue, .active)
        model.resolve(w)
        XCTAssertEqual(w.statusValue, .resolved)
    }
}
