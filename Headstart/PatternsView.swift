import SwiftUI
import SwiftData

/// The compounding payoff: longitudinal insight that names your recurring failure modes over weeks.
/// This is a Pro feature — free users see a teaser + paywall.
struct PatternsView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var store: Store

    @Query(sort: \PatternInsight.lastConfirmed, order: .reverse) private var allInsights: [PatternInsight]
    @State private var showPaywall = false
    @State private var refreshing = false

    private var insights: [PatternInsight] { allInsights.filter { !$0.dismissed } }

    var body: some View {
        NavigationStack {
            ZStack {
                HeadstartBackground()
                if store.isPro {
                    proContent
                } else {
                    teaser
                }
            }
            .navigationTitle("Patterns")
            .toolbar {
                if store.isPro {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            refreshing = true
                            Task {
                                appModel.deriveLocalPatterns()
                                await appModel.refreshPatterns()
                                refreshing = false
                            }
                        } label: {
                            if refreshing { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                        }
                        .disabled(refreshing)
                    }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
        }
    }

    // MARK: Pro content

    @ViewBuilder
    private var proContent: some View {
        if insights.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    EmptyStateView(
                        symbol: "chart.line.uptrend.xyaxis",
                        title: "Patterns build over time",
                        message: "Keep opening Headstart each day. After a couple of weeks it starts naming your recurring failure modes — like which day you always overbook.")
                    Button("Look for patterns now") {
                        appModel.deriveLocalPatterns()
                        Task { await appModel.refreshPatterns() }
                    }
                    .softButton()
                }
                .padding(16)
            }
        } else {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Text("What keeps happening to you")
                            .font(.title3.weight(.bold))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(insights) { insight in
                        patternCard(insight)
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
        }
    }

    private func patternCard(_ insight: PatternInsight) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.headline).foregroundStyle(Color.headstartAccent).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(insight.title).font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(insight.body).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Text("Seen since \(TimeFmt.shortDate(insight.firstSeen))")
                    .font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                Button("Dismiss") { appModel.dismissPattern(insight) }
                    .font(.caption.weight(.semibold)).tint(.secondary)
            }
        }
        .padding(16)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Free teaser

    private var teaser: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.headstartAccent)
                    Text("Turn weekly foresight into self-knowledge")
                        .font(.title3.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("Headstart Pro watches your weeks over time and names the patterns you can't see yourself.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .padding(.top, 12)

                VStack(spacing: 12) {
                    samplePattern("You overbook Thursdays", "The day that keeps getting stacked.")
                    samplePattern("Meetings eat your deep work", "You schedule focus blocks but they get overwritten.")
                    samplePattern("Renewals cluster mid-month", "Several charges land within days of each other.")
                }

                Button("Unlock Patterns — \(store.pricePerMonth)") { showPaywall = true }
                    .prominentButton()
            }
            .padding(16)
        }
    }

    private func samplePattern(_ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.fill").font(.subheadline).foregroundStyle(Color.headstartAccent)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(body).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
