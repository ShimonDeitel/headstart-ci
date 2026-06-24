import XCTest
@testable import Headstart

/// LIVE proof that the SYNTHESIZE path calls OpenRouter DIRECTLY (no Worker) and returns real risks.
/// This makes a REAL network call to OpenRouter with the embedded key. It builds the exact sample
/// week from the task (a 9am/9:30am overlap and car insurance hitting before payday) and asserts
/// the model finds at least one risk.
///
/// Run with:
///   xcodebuild test ... -only-testing:HeadstartTests/HeadstartLiveAITests/testLiveSynthesizeReturnsAtLeastOneRisk
final class HeadstartLiveAITests: XCTestCase {

    /// The sample week from the spec, expressed in the app's compact snapshot shape.
    private func sampleSnapshot() -> WeekSnapshotPayload {
        // Anchor "today" so the model reasons about 2026-06-24 as the current day.
        let generatedAt = "2026-06-24T08:00:00Z"

        let events = [
            // The two that overlap: dentist 9:00–10:00 vs client review 9:30–10:30.
            SnapshotEvent(title: "Dentist", day: "2026-06-24", start: "09:00", end: "10:00", durationMin: 60),
            SnapshotEvent(title: "Client review", day: "2026-06-24", start: "09:30", end: "10:30", durationMin: 60),
            // Early-morning flight Thursday.
            SnapshotEvent(title: "Flight", day: "2026-06-25", start: "06:00", end: "08:00", durationMin: 120)
        ]
        let bills = [
            // Car insurance lands 2026-06-26, BEFORE payday on 2026-06-30.
            SnapshotBill(name: "Car insurance", amount: 190, currency: "USD", due: "2026-06-26", cadence: "monthly")
        ]
        let deadlines = [
            SnapshotDeadline(title: "Tax form", due: "2026-06-25", source: "manual")
        ]
        let paydays = [
            SnapshotPayday(label: "Payday", date: "2026-06-30")
        ]

        return WeekSnapshotPayload(
            generatedAt: generatedAt,
            tone: "blunt",
            events: events,
            bills: bills,
            deadlines: deadlines,
            paydays: paydays)
    }

    func testLiveSynthesizeReturnsAtLeastOneRisk() async throws {
        // Reset the daily limiter so a previous run can't pre-exhaust the quota in this process.
        let d = UserDefaults.standard
        d.removeObject(forKey: "headstart.ai.daily.count")
        d.removeObject(forKey: "headstart.ai.daily.day")

        let snapshot = sampleSnapshot()
        let result: SynthesisResult
        do {
            result = try await AIClient.shared.synthesize(snapshot)
        } catch {
            XCTFail("Live OpenRouter synthesize call failed: \(error.localizedDescription)")
            return
        }

        // Print the actual risks JSON so the run log PROVES the live result.
        if let data = try? JSONEncoder().encode(result),
           let json = String(data: data, encoding: .utf8) {
            print("LIVE_SYNTHESIS_RESULT_JSON: \(json)")
        }
        for r in result.risks {
            print("RISK day=\(r.relatedDates.first ?? "?") severity=\(r.severity) what=\(r.headline) | why=\(r.explanation) | fix=\(r.suggestedFix)")
        }

        XCTAssertGreaterThanOrEqual(result.risks.count, 1,
            "The live OpenRouter SYNTHESIZE call should return at least one risk for a week with a 9am/9:30am overlap and an insurance charge before payday.")
    }
}
