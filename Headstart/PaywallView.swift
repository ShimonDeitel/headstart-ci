import SwiftUI

struct PaywallView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var restoreMessage: String?

    private let benefits: [(String, String, String)] = [
        ("chart.line.uptrend.xyaxis", "Patterns over time", "Headstart names your recurring failure modes — the day you always overbook, the renewals that cluster — turning foresight into permanent self-knowledge."),
        ("clock.arrow.circlepath", "Unlimited history", "Keep every week you've ever generated, not just the current one, so the patterns get sharper the longer you own it."),
        ("creditcard.viewfinder", "Auto bill detection", "Recurring charges get detected from your signals instead of being entered by hand."),
        ("envelope.badge", "Mail-keyword deadlines", "Catch the deadline you said yes to over email but never put on the calendar."),
        ("slider.horizontal.3", "Tone & profiles", "Choose blunt or gentle warnings and run multiple calendar/source profiles.")
    ]

    var body: some View {
        ZStack {
            HeadstartBackground()
            ScrollView {
                VStack(spacing: 22) {
                    header
                    benefitList
                    purchaseButton
                    disclosure
                    legalLinks
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "sunrise.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.headstartAccent)
            Text("Headstart Pro").font(.largeTitle.weight(.heavy))
            Text("Turn weekly foresight into permanent self-knowledge.")
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 28)
    }

    private var benefitList: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(benefits, id: \.1) { item in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: item.0)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.headstartAccent)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.1).font(.headline)
                        Text(item.2).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var purchaseButton: some View {
        VStack(spacing: 10) {
            Button(action: buy) {
                if working {
                    ProgressView().tint(.white)
                } else {
                    Text("Subscribe — \(store.pricePerMonth)")
                }
            }
            .prominentButton()
            .disabled(working || store.purchaseInFlight)

            Button("Restore Purchases") {
                Task {
                    await store.restore()
                    restoreMessage = store.isPro ? "Pro restored." : "No purchase found."
                    if store.isPro { dismiss() }
                }
            }
            .font(.footnote)
            .tint(.headstartAccent)

            if let restoreMessage {
                Text(restoreMessage).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Guideline 3.1.2 disclosure

    private var disclosure: some View {
        Text("Headstart Pro is \(store.pricePerMonth), billed monthly. Your subscription automatically renews unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in your App Store account settings.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 6)
    }

    private var legalLinks: some View {
        HStack(spacing: 18) {
            Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
            Text("·").foregroundStyle(.tertiary)
            Link("Privacy Policy", destination: URL(string: "https://shimondeitel.github.io/cool-apps-legal/headstart/privacy.html")!)
        }
        .font(.caption.weight(.medium))
        .tint(.headstartAccent)
    }

    private func buy() {
        working = true
        Task {
            let ok = await store.purchase()
            working = false
            if ok { Haptics.success(); dismiss() }
        }
    }
}
