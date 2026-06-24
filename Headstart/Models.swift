import Foundation
import SwiftData
import SwiftUI

// MARK: - Severity

/// How urgent a warning is. Drives the colored dot and the sort order in This Week.
enum Severity: String, CaseIterable, Identifiable, Codable {
    case low, medium, high

    var id: String { rawValue }

    /// Higher = more urgent (used for ranking).
    var rank: Int {
        switch self {
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        }
    }

    var label: String { rawValue.capitalized }

    var tint: Color {
        switch self {
        case .high: return Color(hex: "#FF3B30")     // system red
        case .medium: return Color(hex: "#FF9500")   // system orange
        case .low: return Color.headstartAccent      // Apple blue
        }
    }
}

// MARK: - Warning category

/// The kind of foresight a warning represents — sets its glyph and label.
enum WarningCategory: String, CaseIterable, Identifiable, Codable {
    case overbooked
    case forgottenDeadline = "forgotten-deadline"
    case moneyCollision = "money-collision"
    case noBuffer = "no-buffer"
    case travelConflict = "travel-conflict"
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .overbooked: return "Overbooked"
        case .forgottenDeadline: return "Deadline"
        case .moneyCollision: return "Money"
        case .noBuffer: return "No buffer"
        case .travelConflict: return "Travel"
        case .other: return "Heads-up"
        }
    }

    var symbol: String {
        switch self {
        case .overbooked: return "calendar.badge.exclamationmark"
        case .forgottenDeadline: return "flag.fill"
        case .moneyCollision: return "creditcard.fill"
        case .noBuffer: return "timer"
        case .travelConflict: return "car.fill"
        case .other: return "exclamationmark.bubble.fill"
        }
    }

    /// Tolerant init for whatever string the model returns.
    static func from(_ raw: String?) -> WarningCategory {
        guard let raw = raw?.lowercased().trimmingCharacters(in: .whitespaces) else { return .other }
        if let exact = WarningCategory(rawValue: raw) { return exact }
        switch raw {
        case "overbook", "overbooked", "double-booked", "triple-booked", "conflict": return .overbooked
        case "deadline", "forgotten", "forgotten_deadline": return .forgottenDeadline
        case "money", "bill", "renewal", "payment", "money_collision": return .moneyCollision
        case "buffer", "no_buffer", "back-to-back", "tight": return .noBuffer
        case "travel", "commute", "travel_conflict": return .travelConflict
        default: return .other
        }
    }
}

// MARK: - Warning status

enum WarningStatus: String, CaseIterable, Codable {
    case active, resolved, snoozed, dismissed
}

// MARK: - Source tag

enum SourceTag: String, CaseIterable, Codable {
    case calendar, bill, mail, cross

    var label: String {
        switch self {
        case .calendar: return "Calendar"
        case .bill: return "Bills"
        case .mail: return "Mail"
        case .cross: return "Cross-signal"
        }
    }

    var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .bill: return "creditcard"
        case .mail: return "envelope"
        case .cross: return "arrow.triangle.branch"
        }
    }

    static func from(_ raw: String?) -> SourceTag {
        guard let raw = raw?.lowercased() else { return .cross }
        return SourceTag(rawValue: raw) ?? .cross
    }
}

// MARK: - Bill cadence

enum BillCadence: String, CaseIterable, Identifiable, Codable {
    case weekly, monthly, annual, custom

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Days added to step one cadence forward (custom falls back to monthly behaviour).
    func nextDate(after date: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .weekly: return calendar.date(byAdding: .day, value: 7, to: date) ?? date
        case .monthly, .custom: return calendar.date(byAdding: .month, value: 1, to: date) ?? date
        case .annual: return calendar.date(byAdding: .year, value: 1, to: date) ?? date
        }
    }
}

// MARK: - SwiftData @Models
// Every stored property is defaulted; there are NO unique constraints; the store is LOCAL-only.

/// One generated weekly digest: the ranked Warnings the synthesis produced for a 7-day window.
@Model
final class Week {
    var id: UUID = UUID()
    var weekStartDate: Date = Date.now
    var generatedAt: Date = Date.now
    var toneUsed: String = WarningTone.blunt.rawValue
    var snapshotHash: String = ""

    @Relationship(deleteRule: .cascade, inverse: \Warning.week)
    var warnings: [Warning]? = []

    init(id: UUID = UUID(),
         weekStartDate: Date = .now,
         generatedAt: Date = .now,
         toneUsed: String = WarningTone.blunt.rawValue,
         snapshotHash: String = "") {
        self.id = id
        self.weekStartDate = weekStartDate
        self.generatedAt = generatedAt
        self.toneUsed = toneUsed
        self.snapshotHash = snapshotHash
    }

    /// Active warnings, ranked by severity then soonest related date.
    var activeWarnings: [Warning] {
        (warnings ?? [])
            .filter { $0.statusValue == .active }
            .sorted {
                if $0.severityValue.rank != $1.severityValue.rank {
                    return $0.severityValue.rank > $1.severityValue.rank
                }
                return ($0.firstRelatedDate ?? .distantFuture) < ($1.firstRelatedDate ?? .distantFuture)
            }
    }

    var orderedWarnings: [Warning] {
        (warnings ?? []).sorted {
            if $0.severityValue.rank != $1.severityValue.rank {
                return $0.severityValue.rank > $1.severityValue.rank
            }
            return $0.createdAt < $1.createdAt
        }
    }
}

/// A single plain-English heads-up about the week — the heart of the app.
@Model
final class Warning {
    var id: UUID = UUID()
    var categoryRaw: String = WarningCategory.other.rawValue
    var severityRaw: String = Severity.medium.rawValue
    var headline: String = ""
    var explanation: String = ""
    var suggestedFix: String = ""
    var relatedDates: [Date] = []
    var sourceTagRaw: String = SourceTag.cross.rawValue
    var statusRaw: String = WarningStatus.active.rawValue
    var snoozedUntil: Date? = nil
    var createdAt: Date = Date.now

    var week: Week? = nil

    init(id: UUID = UUID(),
         category: WarningCategory = .other,
         severity: Severity = .medium,
         headline: String = "",
         explanation: String = "",
         suggestedFix: String = "",
         relatedDates: [Date] = [],
         sourceTag: SourceTag = .cross,
         status: WarningStatus = .active,
         snoozedUntil: Date? = nil,
         createdAt: Date = .now) {
        self.id = id
        self.categoryRaw = category.rawValue
        self.severityRaw = severity.rawValue
        self.headline = headline
        self.explanation = explanation
        self.suggestedFix = suggestedFix
        self.relatedDates = relatedDates
        self.sourceTagRaw = sourceTag.rawValue
        self.statusRaw = status.rawValue
        self.snoozedUntil = snoozedUntil
        self.createdAt = createdAt
    }

    var categoryValue: WarningCategory { WarningCategory(rawValue: categoryRaw) ?? .other }
    var severityValue: Severity { Severity(rawValue: severityRaw) ?? .medium }
    var sourceTagValue: SourceTag { SourceTag(rawValue: sourceTagRaw) ?? .cross }
    var statusValue: WarningStatus {
        get { WarningStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    var firstRelatedDate: Date? { relatedDates.sorted().first }

    var dayText: String {
        guard let d = firstRelatedDate else { return "" }
        let f = DateFormatter(); f.dateFormat = "EEEE"
        return f.string(from: d)
    }
}

/// A recurring bill / subscription / renewal the user tracks (or that detection finds).
@Model
final class Bill {
    var id: UUID = UUID()
    var name: String = ""
    var amount: Double = 0
    var currencyCode: String = "USD"
    var dueDay: Int = 1
    var cadenceRaw: String = BillCadence.monthly.rawValue
    var nextDue: Date = Date.now
    var isDetected: Bool = false
    var lastSeen: Date = Date.now
    var createdAt: Date = Date.now

    init(id: UUID = UUID(),
         name: String = "",
         amount: Double = 0,
         currencyCode: String = "USD",
         dueDay: Int = 1,
         cadence: BillCadence = .monthly,
         nextDue: Date = .now,
         isDetected: Bool = false,
         lastSeen: Date = .now,
         createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.amount = amount
        self.currencyCode = currencyCode
        self.dueDay = dueDay
        self.cadenceRaw = cadence.rawValue
        self.nextDue = nextDue
        self.isDetected = isDetected
        self.lastSeen = lastSeen
        self.createdAt = createdAt
    }

    var cadenceValue: BillCadence { BillCadence(rawValue: cadenceRaw) ?? .monthly }

    var amountText: String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currencyCode
        f.maximumFractionDigits = amount.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        return f.string(from: NSNumber(value: amount)) ?? "$\(amount)"
    }
}

/// A deadline the user entered (or that the optional Mail source detected).
@Model
final class Deadline {
    var id: UUID = UUID()
    var title: String = ""
    var dueDate: Date = Date.now
    var source: String = "manual"        // manual / mail
    var confidence: Double = 1.0
    var linkedEventID: String? = nil
    var isDone: Bool = false
    var createdAt: Date = Date.now

    init(id: UUID = UUID(),
         title: String = "",
         dueDate: Date = .now,
         source: String = "manual",
         confidence: Double = 1.0,
         linkedEventID: String? = nil,
         isDone: Bool = false,
         createdAt: Date = .now) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.source = source
        self.confidence = confidence
        self.linkedEventID = linkedEventID
        self.isDone = isDone
        self.createdAt = createdAt
    }
}

/// A toggleable connected signal source (calendar / bills / mail).
@Model
final class SignalSource {
    var id: UUID = UUID()
    var kind: String = "calendar"        // calendar / bills / mail
    var isEnabled: Bool = true
    var lastSyncedAt: Date? = nil
    var displayName: String = ""
    var createdAt: Date = Date.now

    init(id: UUID = UUID(),
         kind: String = "calendar",
         isEnabled: Bool = true,
         lastSyncedAt: Date? = nil,
         displayName: String = "",
         createdAt: Date = .now) {
        self.id = id
        self.kind = kind
        self.isEnabled = isEnabled
        self.lastSyncedAt = lastSyncedAt
        self.displayName = displayName
        self.createdAt = createdAt
    }
}

/// The payday anchor used to flag money collisions ("renewal hits 2 days before payday").
@Model
final class PaydayAnchor {
    var id: UUID = UUID()
    var label: String = "Payday"
    var dayOfMonth: Int = 1
    var nextDate: Date = Date.now
    var createdAt: Date = Date.now

    init(id: UUID = UUID(),
         label: String = "Payday",
         dayOfMonth: Int = 1,
         nextDate: Date = .now,
         createdAt: Date = .now) {
        self.id = id
        self.label = label
        self.dayOfMonth = dayOfMonth
        self.nextDate = nextDate
        self.createdAt = createdAt
    }
}

/// A longitudinal pattern surfaced by the synthesis over weeks (Pro Patterns tab).
@Model
final class PatternInsight {
    var id: UUID = UUID()
    var title: String = ""
    var body: String = ""
    var evidenceWeekIDs: [UUID] = []
    var firstSeen: Date = Date.now
    var lastConfirmed: Date = Date.now
    var dismissed: Bool = false

    init(id: UUID = UUID(),
         title: String = "",
         body: String = "",
         evidenceWeekIDs: [UUID] = [],
         firstSeen: Date = .now,
         lastConfirmed: Date = .now,
         dismissed: Bool = false) {
        self.id = id
        self.title = title
        self.body = body
        self.evidenceWeekIDs = evidenceWeekIDs
        self.firstSeen = firstSeen
        self.lastConfirmed = lastConfirmed
        self.dismissed = dismissed
    }
}

/// The rolling history of compact snapshots the Patterns synthesis reasons over.
@Model
final class DailySnapshot {
    var id: UUID = UUID()
    var date: Date = Date.now
    var jsonPayload: String = ""
    var usedInSynthesis: Bool = false

    init(id: UUID = UUID(),
         date: Date = .now,
         jsonPayload: String = "",
         usedInSynthesis: Bool = false) {
        self.id = id
        self.date = date
        self.jsonPayload = jsonPayload
        self.usedInSynthesis = usedInSynthesis
    }
}

// MARK: - Tone & helpers

/// The voice of the warnings — blunt vs gentle (a Pro setting).
enum WarningTone: String, CaseIterable, Identifiable, Codable {
    case blunt, gentle
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

// MARK: - Time formatting helpers

enum TimeFmt {
    static func dayLabel(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "EEEE"
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInTomorrow(date) { return "Tomorrow" }
        return f.string(from: date)
    }

    static func shortDate(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "EEE, MMM d"
        return f.string(from: date)
    }

    static func time(_ date: Date) -> String {
        let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none
        return f.string(from: date)
    }

    static func dueText(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInTomorrow(date) { return "Tomorrow" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now),
                                      to: cal.startOfDay(for: date)).day ?? 0
        if days < 0 { return "Overdue" }
        if days <= 7 {
            let f = DateFormatter(); f.dateFormat = "EEEE"
            return f.string(from: date)
        }
        let f = DateFormatter(); f.dateFormat = "MMM d"
        return f.string(from: date)
    }

    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: date, relativeTo: .now)
    }
}
