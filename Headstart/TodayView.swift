import SwiftUI

/// The daily-open anchor: a calm one-screen brief of just today.
struct TodayView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var calendar: CalendarService

    private var load: (count: Int, busyMinutes: Int) { appModel.todayLoad() }
    private var edge: (title: String, when: Date)? { appModel.nextHardEdge() }
    private var topWarning: Warning? { appModel.topTodayWarning() }

    var body: some View {
        NavigationStack {
            ZStack {
                HeadstartBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        dateHeader
                        whatChangedCard
                        dontForgetCard
                        loadCard
                        nextEdgeCard
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
                .refreshable { await appModel.generate(force: true) }
            }
            .navigationTitle("Today")
        }
    }

    private var dateHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(weekday).font(.title2.weight(.bold))
                Text(longDate).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // "What changed since yesterday" — always pays off to open.
    private var whatChangedCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
                .font(.headline)
                .foregroundStyle(Color.headstartAccent)
            VStack(alignment: .leading, spacing: 3) {
                Text("Since yesterday")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.headstartAccent)
                Text(appModel.whatChanged.isEmpty ? "Pull to refresh your daily read." : appModel.whatChanged)
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.headstartAccent.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // The one thing to not forget.
    private var dontForgetCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HeadstartSectionHeader(title: "Don't forget", symbol: "exclamationmark.circle")
            if let w = topWarning {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: w.categoryValue.symbol)
                        .font(.headline).foregroundStyle(w.severityValue.tint).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(w.headline).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        if !w.suggestedFix.isEmpty {
                            Text(w.suggestedFix).font(.footnote).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text("Nothing flagged for today. Enjoy the clear run.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // Free/busy load.
    private var loadCard: some View {
        HStack(spacing: 14) {
            statBlock(value: "\(load.count)", label: load.count == 1 ? "event" : "events",
                      symbol: "calendar")
            Divider().frame(height: 38)
            statBlock(value: busyText, label: "booked", symbol: "hourglass")
            Divider().frame(height: 38)
            statBlock(value: loadWord, label: "load", symbol: loadSymbol, tint: loadTint)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func statBlock(value: String, label: String, symbol: String, tint: Color = .primary) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(tint == .primary ? .secondary : tint)
            Text(value).font(.title3.weight(.bold)).foregroundStyle(tint)
            Text(label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // Next hard edge.
    private var nextEdgeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HeadstartSectionHeader(title: "Next hard edge", symbol: "flag.checkered")
            if let e = edge {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.title).font(.headline).lineLimit(2)
                        Text(edgeWhen(e.when)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(TimeFmt.time(e.when))
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.headstartAccent)
                }
            } else {
                Text("No fixed commitments left today.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Derived text

    private var weekday: String {
        let f = DateFormatter(); f.dateFormat = "EEEE"; return f.string(from: .now)
    }
    private var longDate: String {
        let f = DateFormatter(); f.dateFormat = "MMMM d"; return f.string(from: .now)
    }
    private var busyText: String {
        let h = load.busyMinutes / 60, m = load.busyMinutes % 60
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }
    private var loadWord: String {
        switch load.busyMinutes {
        case 0..<120: return "Light"
        case 120..<300: return "Full"
        default: return "Heavy"
        }
    }
    private var loadSymbol: String {
        switch load.busyMinutes {
        case 0..<120: return "leaf"
        case 120..<300: return "gauge.medium"
        default: return "gauge.high"
        }
    }
    private var loadTint: Color {
        switch load.busyMinutes {
        case 0..<120: return Color(hex: "#34C759")
        case 120..<300: return Color(hex: "#FF9500")
        default: return Color(hex: "#FF3B30")
        }
    }
    private func edgeWhen(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Today" }
        return TimeFmt.dueText(d)
    }
}
