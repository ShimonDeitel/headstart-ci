import XCTest
@testable import Headstart

final class HeadstartTests: XCTestCase {

    // MARK: Category & severity mapping

    func testCategoryFromTolerantStrings() {
        XCTAssertEqual(WarningCategory.from("overbooked"), .overbooked)
        XCTAssertEqual(WarningCategory.from("double-booked"), .overbooked)
        XCTAssertEqual(WarningCategory.from("money-collision"), .moneyCollision)
        XCTAssertEqual(WarningCategory.from("renewal"), .moneyCollision)
        XCTAssertEqual(WarningCategory.from("no-buffer"), .noBuffer)
        XCTAssertEqual(WarningCategory.from("travel-conflict"), .travelConflict)
        XCTAssertEqual(WarningCategory.from("forgotten-deadline"), .forgottenDeadline)
        XCTAssertEqual(WarningCategory.from("something weird"), .other)
        XCTAssertEqual(WarningCategory.from(nil), .other)
    }

    func testSeverityRanking() {
        XCTAssertGreaterThan(Severity.high.rank, Severity.medium.rank)
        XCTAssertGreaterThan(Severity.medium.rank, Severity.low.rank)
    }

    func testSourceTagFrom() {
        XCTAssertEqual(SourceTag.from("calendar"), .calendar)
        XCTAssertEqual(SourceTag.from("bill"), .bill)
        XCTAssertEqual(SourceTag.from("mail"), .mail)
        XCTAssertEqual(SourceTag.from("anything"), .cross)
    }

    // MARK: Bill cadence stepping

    func testCadenceNextDate() {
        let cal = Calendar.current
        let base = cal.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        XCTAssertEqual(cal.dateComponents([.day], from: base, to: BillCadence.weekly.nextDate(after: base, calendar: cal)).day, 7)
        XCTAssertEqual(cal.dateComponents([.month], from: base, to: BillCadence.monthly.nextDate(after: base, calendar: cal)).month, 1)
        XCTAssertEqual(cal.dateComponents([.year], from: base, to: BillCadence.annual.nextDate(after: base, calendar: cal)).year, 1)
    }

    func testBillAmountText() {
        let b = Bill(name: "Cloud", amount: 14, currencyCode: "USD")
        XCTAssertTrue(b.amountText.contains("14"))
    }

    // MARK: WireWarning decoding tolerates the {day, what, why} shape

    func testWireWarningDecodesCompactShape() throws {
        let json = """
        {"day":"2026-06-30","what":"Thursday is overbooked","why":"3 back-to-back meetings","severity":"high","category":"overbooked","fix":"Move one"}
        """.data(using: .utf8)!
        let w = try JSONDecoder().decode(WireWarning.self, from: json)
        XCTAssertEqual(w.headline, "Thursday is overbooked")
        XCTAssertEqual(w.explanation, "3 back-to-back meetings")
        XCTAssertEqual(w.suggestedFix, "Move one")
        XCTAssertEqual(w.relatedDates, ["2026-06-30"])
        XCTAssertEqual(w.severity, "high")
    }

    func testSynthesisResultDecodesRisksOrWarnings() throws {
        let a = #"{"risks":[],"suggestions":["x"]}"#.data(using: .utf8)!
        let ra = try JSONDecoder().decode(SynthesisResult.self, from: a)
        XCTAssertEqual(ra.suggestions, ["x"])
        let b = #"{"warnings":[{"headline":"h","explanation":"e","severity":"low"}]}"#.data(using: .utf8)!
        let rb = try JSONDecoder().decode(SynthesisResult.self, from: b)
        XCTAssertEqual(rb.risks.count, 1)
        XCTAssertEqual(rb.risks.first?.headline, "h")
    }

    // MARK: Store

    @MainActor
    func testProductID() {
        XCTAssertEqual(Store.productID, "headstart_pro_monthly")
    }
}
