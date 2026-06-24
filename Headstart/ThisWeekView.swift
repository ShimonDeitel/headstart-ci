import SwiftUI
import SwiftData

/// The flagship view: a ranked list of what's likely to break in the next 7 days.
struct ThisWeekView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var calendar: CalendarService
    @Environment(\.modelContext) private var modelContext

    // Live query so resolve/snooze/dismiss update instantly.
    @Query(sort: \Week.generatedAt, order: .reverse) private var weeks: [Week]

    @State private var showSnoozed = false

    private var week: Week? { weeks.first }

    private var active: [Warning] { week?.activeWarnings ?? [] }
    private var snoozed: [Warning] {
        (week?.warnings ?? []).filter { $0.statusValue == .snoozed }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                HeadstartBackground()
                content
            }
            .navigationTitle("This Week")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await appModel.generate(force: true) }
                    } label: {
                        if appModel.isSynthesizing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(appModel.isSynthesizing)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if calendar.access != .granted && !appModel.hasAnySignal {
            permissionPrompt
        } else if active.isEmpty && snoozed.isEmpty {
            clearOrEmpty
        } else {
            list
        }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 14) {
                header

                ForEach(active) { w in
                    WarningCard(warning: w,
                                onResolve: { appModel.resolve(w) },
                                onSnooze: { appModel.snooze(w) },
                                onDismiss: { appModel.dismiss(w) })
                }

                if !snoozed.isEmpty {
                    DisclosureGroup(isExpanded: $showSnoozed) {
                        VStack(spacing: 12) {
                            ForEach(snoozed) { w in
                                snoozedRow(w)
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        HeadstartSectionHeader(title: "Snoozed (\(snoozed.count))", symbol: "clock")
                    }
                    .tint(.headstartAccent)
                    .padding(.horizontal, 4)
                }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .refreshable { await appModel.generate(force: true) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(active.isEmpty ? "Nothing urgent" : "\(active.count) thing\(active.count == 1 ? "" : "s") to get ahead of")
                    .font(.title3.weight(.bold))
                Spacer()
            }
            if let when = appModel.lastGeneratedAt ?? week?.generatedAt {
                HStack(spacing: 6) {
                    Image(systemName: appModel.usedFallback ? "iphone" : "sparkles")
                        .font(.caption2)
                    Text(appModel.usedFallback
                         ? "On-device foresight · updated \(TimeFmt.relative(when))"
                         : "Synthesized \(TimeFmt.relative(when))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func snoozedRow(_ w: Warning) -> some View {
        HStack(spacing: 10) {
            SeverityDot(severity: w.severityValue)
            VStack(alignment: .leading, spacing: 2) {
                Text(w.headline).font(.subheadline.weight(.medium)).lineLimit(1)
                if let until = w.snoozedUntil {
                    Text("Back \(TimeFmt.dueText(until))").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Unsnooze") { appModel.reactivate(w) }
                .font(.caption.weight(.semibold))
                .tint(.headstartAccent)
        }
        .padding(12)
        .background(Color.headstartCard2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var clearOrEmpty: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                EmptyStateView(
                    symbol: "checkmark.circle",
                    title: appModel.hasAnySignal ? "Your week looks clear" : "Add a signal to begin",
                    message: appModel.hasAnySignal
                        ? "Nothing's flagged for the next 7 days. Check back tomorrow — Headstart re-reads your week every day."
                        : "Connect your calendar or add a bill in Signals, then Headstart will tell you what's about to break.")
                if !appModel.hasAnySignal {
                    Button("Refresh now") { Task { await appModel.generate(force: true) } }
                        .prominentButton()
                }
            }
            .padding(16)
        }
        .refreshable { await appModel.generate(force: true) }
    }

    private var permissionPrompt: some View {
        VStack(spacing: 18) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 50))
                .foregroundStyle(Color.headstartAccent)
            Text("See your week coming")
                .font(.title2.weight(.bold))
            Text("Headstart reads the next 7 days of your calendar — on device — to spot overbooked days, tight back-to-backs and clashes with your bills before they happen.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button("Connect Calendar") {
                Task {
                    await calendar.requestAccess()
                    await appModel.generate(force: true)
                }
            }
            .prominentButton()
            Text("You can also just add bills and deadlines manually in Signals.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .padding()
    }
}
