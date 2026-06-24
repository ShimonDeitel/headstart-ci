import Foundation

// MARK: - Local, rules-based foresight (the always-on fallback)

/// A deterministic collision/overlap detector. When the AI synthesis is unavailable this still
/// produces real, specific warnings so the week view is never blank. It is intentionally a subset
/// of what the LLM can do — it cannot connect intent across domains the way the model can — but it
/// catches the obvious, true things: overlaps, triple-booked days, no-buffer back-to-backs and
/// money collisions near payday.
enum ForesightEngine {

    struct Input {
        var events: [CalEvent]
        var bills: [Bill]
        var deadlines: [Deadline]
        var paydays: [PaydayAnchor]
    }

    static func detect(_ input: Input, calendar: Calendar = .current) -> [WireWarning] {
        var out: [WireWarning] = []

        out.append(contentsOf: overlaps(input.events, calendar: calendar))
        out.append(contentsOf: overbookedDays(input.events, calendar: calendar))
        out.append(contentsOf: noBuffer(input.events, calendar: calendar))
        out.append(contentsOf: moneyCollisions(bills: input.bills, paydays: input.paydays, calendar: calendar))
        out.append(contentsOf: deadlineCrunch(deadlines: input.deadlines, events: input.events, calendar: calendar))

        // Rank: severity desc, then soonest related date.
        return out.sorted {
            let a = Severity(rawValue: $0.severity) ?? .medium
            let b = Severity(rawValue: $1.severity) ?? .medium
            if a.rank != b.rank { return a.rank > b.rank }
            return ($0.relatedDates.first ?? "") < ($1.relatedDates.first ?? "")
        }
    }

    // MARK: Overlaps (double-booked)

    private static func overlaps(_ events: [CalEvent], calendar: Calendar) -> [WireWarning] {
        let timed = events.filter { !$0.isAllDay }.sorted { $0.start < $1.start }
        var result: [WireWarning] = []
        for i in 0..<timed.count {
            for j in (i + 1)..<timed.count {
                let a = timed[i], b = timed[j]
                if b.start >= a.end { break }     // sorted: nothing after this overlaps a
                if b.start < a.end {
                    result.append(WireWarning(
                        category: WarningCategory.overbooked.rawValue,
                        severity: Severity.high.rawValue,
                        headline: "\(TimeFmt.dayLabel(a.start)): two events overlap",
                        explanation: "“\(a.title)” (\(TimeFmt.time(a.start))–\(TimeFmt.time(a.end))) runs straight into “\(b.title)” (\(TimeFmt.time(b.start))). You can't be in both.",
                        suggestedFix: "Move or shorten one of them so they don't collide.",
                        relatedDates: [isoDay(a.start)],
                        sourceTag: SourceTag.calendar.rawValue))
                }
            }
        }
        return result
    }

    // MARK: Overbooked days (3+ events back-to-back-ish)

    private static func overbookedDays(_ events: [CalEvent], calendar: Calendar) -> [WireWarning] {
        let byDay = Dictionary(grouping: events.filter { !$0.isAllDay }) {
            calendar.startOfDay(for: $0.start)
        }
        var result: [WireWarning] = []
        for (day, dayEvents) in byDay where dayEvents.count >= 3 {
            let sorted = dayEvents.sorted { $0.start < $1.start }
            let names = sorted.prefix(3).map { $0.title }.joined(separator: ", ")
            result.append(WireWarning(
                category: WarningCategory.overbooked.rawValue,
                severity: dayEvents.count >= 4 ? Severity.high.rawValue : Severity.medium.rawValue,
                headline: "\(TimeFmt.dayLabel(day)) is overbooked",
                explanation: "\(dayEvents.count) events stacked on \(TimeFmt.dayLabel(day)) — \(names)\(dayEvents.count > 3 ? " and more" : ""). It'll feel relentless.",
                suggestedFix: "Protect a gap or push one thing to a lighter day.",
                relatedDates: [isoDay(day)],
                sourceTag: SourceTag.calendar.rawValue))
        }
        return result
    }

    // MARK: No buffer (tight back-to-backs, esp. with travel)

    private static func noBuffer(_ events: [CalEvent], calendar: Calendar) -> [WireWarning] {
        let timed = events.filter { !$0.isAllDay }.sorted { $0.start < $1.start }
        var result: [WireWarning] = []
        for i in 0..<max(0, timed.count - 1) {
            let a = timed[i], b = timed[i + 1]
            guard calendar.isDate(a.start, inSameDayAs: b.start) else { continue }
            let gap = b.start.timeIntervalSince(a.end) / 60
            if gap >= 0 && gap < 10 {
                let hasTravel = (a.location?.isEmpty == false) || (b.location?.isEmpty == false)
                result.append(WireWarning(
                    category: hasTravel ? WarningCategory.travelConflict.rawValue : WarningCategory.noBuffer.rawValue,
                    severity: hasTravel ? Severity.high.rawValue : Severity.medium.rawValue,
                    headline: "\(TimeFmt.dayLabel(a.start)): no gap between \(short(a.title)) and \(short(b.title))",
                    explanation: hasTravel
                        ? "“\(a.title)” ends at \(TimeFmt.time(a.end)) and “\(b.title)” starts at \(TimeFmt.time(b.start)) — with a location change, you can't make it."
                        : "“\(a.title)” ends at \(TimeFmt.time(a.end)) and “\(b.title)” starts \(Int(gap)) min later. No room to breathe.",
                    suggestedFix: "Add a 10–15 min buffer between them.",
                    relatedDates: [isoDay(a.start)],
                    sourceTag: SourceTag.calendar.rawValue))
            }
        }
        return result
    }

    // MARK: Money collisions (renewal near / before payday)

    private static func moneyCollisions(bills: [Bill], paydays: [PaydayAnchor], calendar: Calendar) -> [WireWarning] {
        let now = calendar.startOfDay(for: .now)
        guard let weekEnd = calendar.date(byAdding: .day, value: 7, to: now) else { return [] }
        var result: [WireWarning] = []

        for bill in bills {
            let due = calendar.startOfDay(for: bill.nextDue)
            guard due >= now && due < weekEnd else { continue }

            // Is a payday close after this bill? (money tight = bill lands before you get paid)
            if let nextPay = paydays
                .map({ calendar.startOfDay(for: $0.nextDate) })
                .filter({ $0 >= due })
                .min() {
                let daysToPay = calendar.dateComponents([.day], from: due, to: nextPay).day ?? 0
                if daysToPay >= 0 && daysToPay <= 3 {
                    result.append(WireWarning(
                        category: WarningCategory.moneyCollision.rawValue,
                        severity: Severity.high.rawValue,
                        headline: "\(bill.name) hits before payday",
                        explanation: "Your \(bill.amountText) \(bill.name) charge lands \(TimeFmt.dueText(due)), \(daysToPay == 0 ? "the same day as" : "\(daysToPay) day\(daysToPay == 1 ? "" : "s") before") payday. Cash could be tight.",
                        suggestedFix: "Move the charge date or set the cash aside now.",
                        relatedDates: [isoDay(due)],
                        sourceTag: SourceTag.cross.rawValue))
                    continue
                }
            }

            // Otherwise just a heads-up that it's about to renew this week.
            result.append(WireWarning(
                category: WarningCategory.moneyCollision.rawValue,
                severity: Severity.low.rawValue,
                headline: "\(bill.name) renews \(TimeFmt.dueText(due))",
                explanation: "Your \(bill.amountText) \(bill.name) \(bill.cadenceValue.label.lowercased()) charge is due \(TimeFmt.dueText(due)).",
                suggestedFix: "Cancel now if you don't still want it.",
                relatedDates: [isoDay(due)],
                sourceTag: SourceTag.bill.rawValue))
        }
        return result
    }

    // MARK: Deadline crunch (deadline lands on an already-busy day)

    private static func deadlineCrunch(deadlines: [Deadline], events: [CalEvent], calendar: Calendar) -> [WireWarning] {
        let now = calendar.startOfDay(for: .now)
        guard let weekEnd = calendar.date(byAdding: .day, value: 7, to: now) else { return [] }
        var result: [WireWarning] = []

        for dl in deadlines where !dl.isDone {
            let due = calendar.startOfDay(for: dl.dueDate)
            guard due >= now && due < weekEnd else { continue }
            let sameDayLoad = events.filter {
                !$0.isAllDay && calendar.isDate($0.start, inSameDayAs: due)
            }.count

            if sameDayLoad >= 2 {
                result.append(WireWarning(
                    category: WarningCategory.forgottenDeadline.rawValue,
                    severity: Severity.high.rawValue,
                    headline: "“\(dl.title)” is due on a packed day",
                    explanation: "\(dl.title) is due \(TimeFmt.dueText(due)), but you already have \(sameDayLoad) meetings that day. There may be no time to finish it.",
                    suggestedFix: "Block focus time earlier in the week.",
                    relatedDates: [isoDay(due)],
                    sourceTag: SourceTag.cross.rawValue))
            } else {
                result.append(WireWarning(
                    category: WarningCategory.forgottenDeadline.rawValue,
                    severity: due == now ? Severity.high.rawValue : Severity.medium.rawValue,
                    headline: "“\(dl.title)” is due \(TimeFmt.dueText(due))",
                    explanation: "Deadline “\(dl.title)” lands \(TimeFmt.dueText(due)). Don't let it sneak up.",
                    suggestedFix: "Schedule the work before then.",
                    relatedDates: [isoDay(due)],
                    sourceTag: dl.source == "mail" ? SourceTag.mail.rawValue : SourceTag.cross.rawValue))
            }
        }
        return result
    }

    // MARK: Helpers

    private static func short(_ s: String) -> String {
        s.count > 22 ? String(s.prefix(20)) + "…" : s
    }

    static func isoDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
