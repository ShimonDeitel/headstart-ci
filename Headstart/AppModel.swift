import Foundation
import SwiftData
import SwiftUI

/// App state: owns the LOCAL-ONLY SwiftData store, assembles the compact week snapshot, runs the
/// single daily synthesis pass (snapshot -> AIClient -> Warnings) with a robust local rules-based
/// fallback, and exposes the rollups the tabs render. Pro is always read from `store` (StoreKit),
/// never persisted here.
@MainActor
final class AppModel: ObservableObject {
    let container: ModelContainer
    weak var store: Store?
    let calendar = CalendarService.shared

    @Published private(set) var isSynthesizing = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastGeneratedAt: Date?
    /// True when the most recent generation used the local fallback (AI was unavailable).
    @Published private(set) var usedFallback = false
    /// One-line "what changed since yesterday" surfaced on the Today tab.
    @Published var whatChanged: String = ""

    init(container: ModelContainer) {
        self.container = container
        ensureDefaultSources()
        #if DEBUG
        seedIfRequested()
        #endif
    }

    // MARK: Container (LOCAL-ONLY — no CloudKit, no iCloud entitlement)

    static func makeContainer() -> ModelContainer {
        let schema = Schema([
            Week.self, Warning.self, Bill.self, Deadline.self,
            SignalSource.self, PaydayAnchor.self, PatternInsight.self, DailySnapshot.self
        ])
        let local = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        if let c = try? ModelContainer(for: schema, configurations: local) { return c }
        let mem = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: mem)
    }

    var context: ModelContext { container.mainContext }

    private var tone: WarningTone {
        WarningTone(rawValue: UserDefaults.standard.string(forKey: "headstart.tone") ?? "blunt") ?? .blunt
    }

    // MARK: Default signal sources (one row each so Signals tab is populated)

    private func ensureDefaultSources() {
        let existing = (try? context.fetch(FetchDescriptor<SignalSource>())) ?? []
        let kinds = Set(existing.map { $0.kind })
        func add(_ kind: String, _ name: String, enabled: Bool) {
            guard !kinds.contains(kind) else { return }
            context.insert(SignalSource(kind: kind, isEnabled: enabled, displayName: name))
        }
        add("calendar", "Calendars", enabled: true)
        add("bills", "Bills & Renewals", enabled: true)
        add("mail", "Mail keywords", enabled: false)
        try? context.save()
    }

    // MARK: Fetches

    func currentWeek() -> Week? {
        let d = FetchDescriptor<Week>(sortBy: [SortDescriptor(\.generatedAt, order: .reverse)])
        return (try? context.fetch(d))?.first
    }

    func allWeeks() -> [Week] {
        let d = FetchDescriptor<Week>(sortBy: [SortDescriptor(\.generatedAt, order: .reverse)])
        return (try? context.fetch(d)) ?? []
    }

    func bills() -> [Bill] {
        let d = FetchDescriptor<Bill>(sortBy: [SortDescriptor(\.nextDue, order: .forward)])
        return (try? context.fetch(d)) ?? []
    }

    func deadlines() -> [Deadline] {
        let d = FetchDescriptor<Deadline>(sortBy: [SortDescriptor(\.dueDate, order: .forward)])
        return (try? context.fetch(d)) ?? []
    }

    func paydays() -> [PaydayAnchor] {
        let d = FetchDescriptor<PaydayAnchor>(sortBy: [SortDescriptor(\.nextDate, order: .forward)])
        return (try? context.fetch(d)) ?? []
    }

    func sources() -> [SignalSource] {
        let d = FetchDescriptor<SignalSource>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        return (try? context.fetch(d)) ?? []
    }

    func source(kind: String) -> SignalSource? { sources().first { $0.kind == kind } }

    func patternInsights() -> [PatternInsight] {
        let d = FetchDescriptor<PatternInsight>(sortBy: [SortDescriptor(\.lastConfirmed, order: .reverse)])
        return ((try? context.fetch(d)) ?? []).filter { !$0.dismissed }
    }

    // MARK: CRUD for user-entered signals

    func addBill(name: String, amount: Double, dueDay: Int, cadence: BillCadence, nextDue: Date) {
        let b = Bill(name: name, amount: amount, dueDay: dueDay, cadence: cadence, nextDue: nextDue)
        context.insert(b)
        try? context.save()
    }

    func deleteBill(_ bill: Bill) { context.delete(bill); try? context.save() }

    func addDeadline(title: String, dueDate: Date) {
        let d = Deadline(title: title, dueDate: dueDate, source: "manual")
        context.insert(d)
        try? context.save()
    }

    func deleteDeadline(_ dl: Deadline) { context.delete(dl); try? context.save() }
    func toggleDeadline(_ dl: Deadline) { dl.isDone.toggle(); try? context.save() }

    func setPayday(dayOfMonth: Int, next: Date) {
        for p in paydays() { context.delete(p) }
        context.insert(PaydayAnchor(label: "Payday", dayOfMonth: dayOfMonth, nextDate: next))
        try? context.save()
    }

    func toggleSource(_ source: SignalSource) {
        source.isEnabled.toggle()
        source.lastSyncedAt = .now
        try? context.save()
    }

    // MARK: Snapshot assembly

    private func calendarEnabled() -> Bool { source(kind: "calendar")?.isEnabled ?? true }
    private func billsEnabled() -> Bool { source(kind: "bills")?.isEnabled ?? true }

    func buildSnapshot() -> (payload: WeekSnapshotPayload, input: ForesightEngine.Input) {
        let isoDay: (Date) -> String = ForesightEngine.isoDay
        let hm: (Date) -> String = { d in
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"
            return f.string(from: d)
        }

        let evs = calendarEnabled() ? calendar.events : []
        let bs = billsEnabled() ? bills() : []
        let dls = deadlines().filter { !$0.isDone }
        let pds = paydays()

        let snapEvents = evs.filter { !$0.isAllDay }.map {
            SnapshotEvent(title: $0.title, day: isoDay($0.start),
                          start: hm($0.start), end: hm($0.end), durationMin: $0.durationMinutes)
        }
        let snapBills = bs.map {
            SnapshotBill(name: $0.name, amount: $0.amount, currency: $0.currencyCode,
                         due: isoDay($0.nextDue), cadence: $0.cadenceValue.rawValue)
        }
        let snapDeadlines = dls.map {
            SnapshotDeadline(title: $0.title, due: isoDay($0.dueDate), source: $0.source)
        }
        let snapPaydays = pds.map { SnapshotPayday(label: $0.label, date: isoDay($0.nextDate)) }

        let f = ISO8601DateFormatter()
        let payload = WeekSnapshotPayload(
            generatedAt: f.string(from: .now),
            tone: tone.rawValue,
            events: snapEvents,
            bills: snapBills,
            deadlines: snapDeadlines,
            paydays: snapPaydays)

        let input = ForesightEngine.Input(events: evs, bills: bs, deadlines: dls, paydays: pds)
        return (payload, input)
    }

    /// Whether there's anything at all to synthesize from.
    var hasAnySignal: Bool {
        !calendar.events.isEmpty || !bills().isEmpty || !deadlines().filter { !$0.isDone }.isEmpty
    }

    // MARK: The single daily synthesis pass

    /// Refresh calendar, assemble the snapshot, call the synthesis (one call), and persist a fresh
    /// Week of ranked warnings. Falls back to the local rules engine on any AI failure so the week
    /// view is never blank.
    func generate(force: Bool = false) async {
        if isSynthesizing { return }
        isSynthesizing = true
        lastError = nil
        defer { isSynthesizing = false }

        await calendar.loadNext7Days()

        let (payload, input) = buildSnapshot()
        let priorWarnings = currentWeek()?.activeWarnings.map { $0.headline } ?? []

        // Persist the snapshot into the rolling history (Patterns reasons over it).
        recordSnapshot(payload)

        var risks: [WireWarning] = []
        usedFallback = false

        do {
            let result = try await AIClient.shared.synthesize(payload)
            risks = result.risks
            if risks.isEmpty {
                // Model returned nothing usable — fall back so we never go blank.
                risks = ForesightEngine.detect(input)
                usedFallback = true
            }
        } catch {
            risks = ForesightEngine.detect(input)
            usedFallback = true
            lastError = "Using on-device foresight — couldn't reach the synthesis service."
        }

        persistWeek(risks, snapshotHash: payload.hash)
        lastGeneratedAt = .now
        computeWhatChanged(newHeadlines: risks.map { $0.headline }, priorHeadlines: priorWarnings)

        // Prune history for free users (current week only); Pro keeps everything.
        if store?.isPro != true { pruneHistoryForFree() }
    }

    private func persistWeek(_ wires: [WireWarning], snapshotHash: String) {
        // Replace the most-recent week so This Week always reflects the latest generation.
        if let existing = currentWeek(),
           Calendar.current.isDateInToday(existing.generatedAt) {
            for w in (existing.warnings ?? []) { context.delete(w) }
            existing.generatedAt = .now
            existing.snapshotHash = snapshotHash
            existing.toneUsed = tone.rawValue
            attach(wires, to: existing)
        } else {
            let week = Week(weekStartDate: Calendar.current.startOfDay(for: .now),
                            generatedAt: .now, toneUsed: tone.rawValue, snapshotHash: snapshotHash)
            context.insert(week)
            attach(wires, to: week)
        }
        try? context.save()
    }

    private func attach(_ wires: [WireWarning], to week: Week) {
        var made: [Warning] = []
        for wire in wires {
            let w = Warning(
                category: WarningCategory.from(wire.category),
                severity: Severity(rawValue: wire.severity.lowercased()) ?? .medium,
                headline: wire.headline,
                explanation: wire.explanation,
                suggestedFix: wire.suggestedFix,
                relatedDates: wire.relatedDates.compactMap { parseISODay($0) },
                sourceTag: SourceTag.from(wire.sourceTag),
                status: .active)
            w.week = week
            context.insert(w)
            made.append(w)
        }
        week.warnings = made
    }

    private func computeWhatChanged(newHeadlines: [String], priorHeadlines: [String]) {
        let priorSet = Set(priorHeadlines)
        let fresh = newHeadlines.filter { !priorSet.contains($0) }
        if priorHeadlines.isEmpty {
            whatChanged = newHeadlines.isEmpty ? "Your week looks clear — nothing flagged." : "First read of your week is ready."
        } else if fresh.isEmpty {
            whatChanged = "No new risks since yesterday."
        } else if fresh.count == 1 {
            whatChanged = "New since yesterday: \(fresh[0])"
        } else {
            whatChanged = "\(fresh.count) new risks since yesterday."
        }
    }

    // MARK: Warning actions (one-tap resolve / snooze / dismiss)

    func resolve(_ warning: Warning) {
        warning.statusValue = .resolved
        try? context.save()
    }

    func dismiss(_ warning: Warning) {
        warning.statusValue = .dismissed
        try? context.save()
    }

    func snooze(_ warning: Warning, days: Int = 1) {
        warning.statusValue = .snoozed
        warning.snoozedUntil = Calendar.current.date(byAdding: .day, value: days, to: .now)
        try? context.save()
    }

    func reactivate(_ warning: Warning) {
        warning.statusValue = .active
        warning.snoozedUntil = nil
        try? context.save()
    }

    // MARK: Today helpers

    /// The single "next hard edge" — the soonest timed event today, else the soonest deadline.
    func nextHardEdge() -> (title: String, when: Date)? {
        let now = Date.now
        let todayEvent = calendar.events
            .filter { !$0.isAllDay && $0.start > now && Calendar.current.isDateInToday($0.start) }
            .sorted { $0.start < $1.start }
            .first
        if let e = todayEvent { return (e.title, e.start) }
        let dl = deadlines().filter { !$0.isDone && $0.dueDate >= now }.sorted { $0.dueDate < $1.dueDate }.first
        if let d = dl { return (d.title, d.dueDate) }
        return nil
    }

    /// Today's free/busy load: count of timed events + total busy minutes.
    func todayLoad() -> (count: Int, busyMinutes: Int) {
        let today = calendar.events.filter {
            !$0.isAllDay && Calendar.current.isDateInToday($0.start)
        }
        return (today.count, today.reduce(0) { $0 + $1.durationMinutes })
    }

    /// The single most important active warning that touches today (the "don't forget" line).
    func topTodayWarning() -> Warning? {
        guard let week = currentWeek() else { return nil }
        let today = Calendar.current.startOfDay(for: .now)
        return week.activeWarnings.first {
            ($0.relatedDates.map { Calendar.current.startOfDay(for: $0) }).contains(today)
        } ?? week.activeWarnings.first
    }

    // MARK: Rolling snapshot history (Patterns)

    private func recordSnapshot(_ payload: WeekSnapshotPayload) {
        guard let json = try? JSONEncoder().encode(payload),
              let str = String(data: json, encoding: .utf8) else { return }
        context.insert(DailySnapshot(date: .now, jsonPayload: str, usedInSynthesis: false))
        try? context.save()
    }

    func snapshotHistory(limit: Int = 42) -> [DailySnapshot] {
        let d = FetchDescriptor<DailySnapshot>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return Array(((try? context.fetch(d)) ?? []).prefix(limit))
    }

    /// Pro-only: ask the synthesis to name recurring failure modes over the rolling history.
    func refreshPatterns() async {
        guard store?.isPro == true else { return }
        let history = snapshotHistory().map { $0.jsonPayload }
        guard history.count >= 2 else { return }
        do {
            let result = try await AIClient.shared.patterns(history: history, tone: tone.rawValue)
            for wp in result.patterns where !wp.title.isEmpty {
                if let existing = patternInsights().first(where: { $0.title == wp.title }) {
                    existing.lastConfirmed = .now
                    existing.body = wp.body
                } else {
                    context.insert(PatternInsight(title: wp.title, body: wp.body,
                                                  firstSeen: .now, lastConfirmed: .now))
                }
            }
            try? context.save()
        } catch {
            // Patterns are best-effort; the locally-derived ones below still show.
            deriveLocalPatterns()
        }
    }

    /// A small deterministic pattern derivation so Patterns isn't empty when AI is down.
    func deriveLocalPatterns() {
        let weeks = allWeeks()
        guard weeks.count >= 1 else { return }
        let allWarnings = weeks.flatMap { $0.warnings ?? [] }
        guard !allWarnings.isEmpty else { return }

        // Which weekday gets overbooked most?
        let overbooked = allWarnings.filter { $0.categoryValue == .overbooked }
        let dayCounts = Dictionary(grouping: overbooked.compactMap { $0.firstRelatedDate }) {
            Calendar.current.component(.weekday, from: $0)
        }.mapValues { $0.count }
        if let (weekday, count) = dayCounts.max(by: { $0.value < $1.value }), count >= 2 {
            let name = Calendar.current.weekdaySymbols[weekday - 1]
            upsertLocalPattern(title: "You overbook \(name)s",
                               body: "Across your recent weeks, \(name) is the day that keeps getting stacked. Consider protecting it.")
        }

        // Do money collisions cluster?
        let money = allWarnings.filter { $0.categoryValue == .moneyCollision }
        if money.count >= 2 {
            upsertLocalPattern(title: "Renewals cluster together",
                               body: "Several of your charges land close together. Spreading their dates out would smooth your cash flow.")
        }
        try? context.save()
    }

    private func upsertLocalPattern(title: String, body: String) {
        if let existing = patternInsights().first(where: { $0.title == title }) {
            existing.lastConfirmed = .now; existing.body = body
        } else {
            context.insert(PatternInsight(title: title, body: body, firstSeen: .now, lastConfirmed: .now))
        }
    }

    func dismissPattern(_ p: PatternInsight) { p.dismissed = true; try? context.save() }

    // MARK: History pruning (free tier keeps current week only)

    private func pruneHistoryForFree() {
        let weeks = allWeeks()
        for old in weeks.dropFirst() {
            for w in (old.warnings ?? []) { context.delete(w) }
            context.delete(old)
        }
        // Keep snapshots short for free users too.
        let snaps = snapshotHistory(limit: 1000)
        for s in snaps.dropFirst(7) { context.delete(s) }
        try? context.save()
    }

    // MARK: Date parsing

    private func parseISODay(_ raw: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss"] {
            f.dateFormat = fmt
            if let d = f.date(from: raw) { return d }
        }
        let iso = ISO8601DateFormatter()
        return iso.date(from: raw)
    }

    // MARK: Delete all

    func deleteAllData() {
        try? context.delete(model: Warning.self)
        try? context.delete(model: Week.self)
        try? context.delete(model: Bill.self)
        try? context.delete(model: Deadline.self)
        try? context.delete(model: PaydayAnchor.self)
        try? context.delete(model: PatternInsight.self)
        try? context.delete(model: DailySnapshot.self)
        try? context.save()
        ensureDefaultSources()
    }

    // MARK: Stats

    var totalWarningsSurfaced: Int {
        allWeeks().reduce(0) { $0 + ($1.warnings?.count ?? 0) }
    }

    // MARK: DEBUG seeding (compiled out of Release)

    #if DEBUG
    private func seedIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard env["HEADSTART_SEED"] == "1" else { return }
        guard ((try? context.fetch(FetchDescriptor<Week>()))?.isEmpty ?? true) else { return }

        let cal = Calendar.current
        // A few bills + a payday + a deadline so the rules engine and views have data.
        let tue = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: .now)) ?? .now
        context.insert(Bill(name: "Cloud Storage", amount: 14, dueDay: cal.component(.day, from: tue),
                            cadence: .monthly, nextDue: tue))
        let thu = cal.date(byAdding: .day, value: 4, to: cal.startOfDay(for: .now)) ?? .now
        context.insert(PaydayAnchor(label: "Payday", dayOfMonth: cal.component(.day, from: thu), nextDate: thu))
        context.insert(Deadline(title: "Send the Q3 deck", dueDate: thu, source: "manual"))

        let week = Week(weekStartDate: cal.startOfDay(for: .now), generatedAt: .now)
        context.insert(week)
        let w1 = Warning(category: .overbooked, severity: .high,
                         headline: "Thursday is overbooked",
                         explanation: "3 back-to-back meetings plus your dentist at 4 — there's no slack on Thursday.",
                         suggestedFix: "Move one meeting to Friday.",
                         relatedDates: [thu], sourceTag: .calendar)
        let w2 = Warning(category: .moneyCollision, severity: .medium,
                         headline: "Cloud Storage hits before payday",
                         explanation: "Your $14 Cloud Storage charge lands Tuesday, 2 days before payday.",
                         suggestedFix: "Set the cash aside now.",
                         relatedDates: [tue], sourceTag: .cross)
        let w3 = Warning(category: .forgottenDeadline, severity: .medium,
                         headline: "“Send the Q3 deck” is due Thursday",
                         explanation: "You said yes to this over email but it's on an already-packed day.",
                         suggestedFix: "Block focus time Wednesday.",
                         relatedDates: [thu], sourceTag: .cross)
        for w in [w1, w2, w3] { w.week = week; context.insert(w) }
        week.warnings = [w1, w2, w3]

        context.insert(PatternInsight(title: "You overbook Thursdays",
                                      body: "Thursday keeps getting stacked across your recent weeks."))
        try? context.save()
    }
    #endif
}
