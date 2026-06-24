import Foundation
import EventKit

// MARK: - A lightweight, value-type calendar event

/// A de-identified-friendly event the rest of the app reasons over. We keep the title locally but
/// only ever send a trimmed snapshot to the Worker.
struct CalEvent: Identifiable, Hashable {
    let id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?

    var durationMinutes: Int { max(0, Int(end.timeIntervalSince(start) / 60)) }

    var dayKey: Date { Calendar.current.startOfDay(for: start) }
}

// MARK: - Calendar permission state

enum CalendarAccess: Equatable {
    case notDetermined
    case denied
    case granted
}

// MARK: - EventKit wrapper

/// Reads the next 7 days of events. Degrades gracefully: if access is denied the rest of the app
/// keeps working on manually-entered bills/deadlines alone.
@MainActor
final class CalendarService: ObservableObject {
    static let shared = CalendarService()

    private let store = EKEventStore()

    @Published private(set) var access: CalendarAccess = .notDetermined
    @Published private(set) var events: [CalEvent] = []
    @Published private(set) var lastSynced: Date?

    init() { refreshAccessStatus() }

    func refreshAccessStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .authorized, .fullAccess:
            access = .granted
        case .denied, .restricted, .writeOnly:
            // write-only can't READ events, so for our read-only purpose it's effectively denied.
            access = .denied
        case .notDetermined:
            access = .notDetermined
        @unknown default:
            access = .notDetermined
        }
    }

    /// Ask for calendar permission. Returns whether access ended up granted.
    @discardableResult
    func requestAccess() async -> Bool {
        do {
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = try await store.requestFullAccessToEvents()
            } else {
                granted = try await store.requestAccess(to: .event)
            }
            access = granted ? .granted : .denied
            if granted { await loadNext7Days() }
            return granted
        } catch {
            access = .denied
            return false
        }
    }

    /// Fetch and cache events for the upcoming 7 days. No-op (clears) when access isn't granted.
    func loadNext7Days() async {
        refreshAccessStatus()
        guard access == .granted else { events = []; return }

        let cal = Calendar.current
        let start = cal.startOfDay(for: .now)
        guard let end = cal.date(byAdding: .day, value: 7, to: start) else { events = []; return }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ekEvents = store.events(matching: predicate)

        let mapped: [CalEvent] = ekEvents.compactMap { ev in
            guard let s = ev.startDate, let e = ev.endDate else { return nil }
            return CalEvent(
                id: ev.eventIdentifier ?? UUID().uuidString,
                title: ev.title ?? "(untitled)",
                start: s,
                end: e,
                isAllDay: ev.isAllDay,
                location: ev.location)
        }
        .sorted { $0.start < $1.start }

        events = mapped
        lastSynced = .now
    }

    /// Events grouped by calendar day, in chronological order.
    func eventsByDay() -> [(day: Date, events: [CalEvent])] {
        let groups = Dictionary(grouping: events.filter { !$0.isAllDay }) { $0.dayKey }
        return groups.keys.sorted().map { ($0, (groups[$0] ?? []).sorted { $0.start < $1.start }) }
    }
}
