import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var store: Store
    @EnvironmentObject var calendar: CalendarService

    @AppStorage("headstart.theme") private var themeRaw = AppTheme.system.rawValue
    @AppStorage("headstart.tone") private var toneRaw = WarningTone.blunt.rawValue
    @AppStorage("headstart.notificationsEnabled") private var notificationsEnabled = false
    @AppStorage("headstart.briefHour") private var briefHour = 8

    @State private var showPaywall = false
    @State private var showDeleteConfirm = false
    @State private var restoreMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                proSection
                briefSection
                toneSection
                appearanceSection
                privacySection
                aboutSection
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .alert("Delete all data?", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) { appModel.deleteAllData() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes every warning, bill, deadline and pattern from this device. This can't be undone.")
            }
        }
    }

    // MARK: Pro

    private var proSection: some View {
        Section {
            if store.isPro {
                Label("Headstart Pro is active", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.headstartAccent)
            } else {
                Button { showPaywall = true } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Headstart Pro").font(.headline)
                            Text("Patterns · unlimited history · tone control")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(store.pricePerMonth).font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.headstartAccent)
                    }
                }
            }
            Button("Restore Purchases") {
                Task {
                    await store.restore()
                    restoreMessage = store.isPro ? "Pro restored." : "No purchase found to restore."
                }
            }
            if let restoreMessage {
                Text(restoreMessage).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Daily brief

    private var briefSection: some View {
        Section {
            Toggle("Daily brief notification", isOn: $notificationsEnabled)
                .tint(.headstartAccent)
                .onChange(of: notificationsEnabled) { _, on in
                    if on { NotificationManager.requestAndSchedule(hour: briefHour) }
                    else { NotificationManager.cancel() }
                }
            if notificationsEnabled {
                Picker("Brief time", selection: $briefHour) {
                    ForEach(5..<12, id: \.self) { h in
                        Text(hourLabel(h)).tag(h)
                    }
                }
                .onChange(of: briefHour) { _, h in
                    NotificationManager.requestAndSchedule(hour: h)
                }
            }
        } header: {
            Text("Daily brief")
        } footer: {
            Text("Get a nudge each morning to open Headstart and see what's coming.")
        }
    }

    // MARK: Tone (Pro)

    private var toneSection: some View {
        Section {
            if store.isPro {
                Picker("Warning tone", selection: $toneRaw) {
                    ForEach(WarningTone.allCases) { t in Text(t.label).tag(t.rawValue) }
                }
            } else {
                Button { showPaywall = true } label: {
                    HStack {
                        Text("Warning tone")
                        Spacer()
                        Text("Blunt").foregroundStyle(.secondary)
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(Color.headstartAccent)
                    }
                }
                .tint(.primary)
            }
        } header: {
            Text("Tone")
        } footer: {
            Text(store.isPro
                 ? "Blunt is direct and short; Gentle softens the wording."
                 : "Free warnings use the Blunt tone. Pro unlocks Gentle.")
        }
    }

    // MARK: Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: Binding(
                get: { themeRaw },
                set: { themeRaw = $0 })) {
                ForEach(AppTheme.allCases) { t in Text(t.label).tag(t.rawValue) }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Privacy

    private var privacySection: some View {
        Section {
            Button(role: .destructive) { showDeleteConfirm = true } label: {
                Label("Delete all data", systemImage: "trash")
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Everything stays on your device. Only a compact, de-identified summary of the next 7 days — event times, bill amounts and due dates — is sent to generate your heads-up. Your raw calendar never leaves the device.")
        }
    }

    // MARK: About

    private var aboutSection: some View {
        Section("About") {
            HStack { Text("Warnings surfaced"); Spacer(); Text("\(appModel.totalWarningsSurfaced)").foregroundStyle(.secondary) }
            Link(destination: URL(string: "https://shimondeitel.github.io/headstart-site/terms")!) {
                Label("Terms of Use", systemImage: "doc.text")
            }
            Link(destination: URL(string: "https://shimondeitel.github.io/headstart-site/privacy")!) {
                Label("Privacy Policy", systemImage: "hand.raised")
            }
            HStack { Text("Version"); Spacer(); Text("1.0").foregroundStyle(.secondary) }
        }
    }

    private func hourLabel(_ h: Int) -> String {
        var c = DateComponents(); c.hour = h
        let d = Calendar.current.date(from: c) ?? .now
        let f = DateFormatter(); f.dateFormat = "h a"
        return f.string(from: d)
    }
}
