import SwiftUI
import SwiftData

/// The connected sources and what each contributes. Toggle sources, add bills/deadlines/payday,
/// and see exactly what data fed your warnings — full transparency, on-device first.
struct SignalsView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var store: Store

    @Query(sort: \Bill.nextDue) private var bills: [Bill]
    @Query(sort: \Deadline.dueDate) private var deadlines: [Deadline]
    @Query(sort: \PaydayAnchor.nextDate) private var paydays: [PaydayAnchor]
    @Query(sort: \SignalSource.createdAt) private var sources: [SignalSource]

    @State private var showAddBill = false
    @State private var showAddDeadline = false
    @State private var showPayday = false
    @State private var showPaywall = false

    var body: some View {
        NavigationStack {
            List {
                sourcesSection
                billsSection
                deadlinesSection
                paydaySection
                transparencySection
            }
            .navigationTitle("Signals")
            .sheet(isPresented: $showAddBill) { AddBillSheet() }
            .sheet(isPresented: $showAddDeadline) { AddDeadlineSheet() }
            .sheet(isPresented: $showPayday) { PaydaySheet() }
            .sheet(isPresented: $showPaywall) { PaywallView() }
        }
    }

    // MARK: Sources

    private var sourcesSection: some View {
        Section {
            ForEach(sources) { src in
                sourceRow(src)
            }
        } header: {
            Text("Sources")
        } footer: {
            Text("Calendar reads the next 7 days on device. Bills & deadlines are what you add below. Mail keyword detection is a Pro source.")
        }
    }

    @ViewBuilder
    private func sourceRow(_ src: SignalSource) -> some View {
        if src.kind == "calendar" {
            HStack {
                Label("Calendars", systemImage: "calendar")
                Spacer()
                switch calendar.access {
                case .granted:
                    Text("\(calendar.events.count) events").font(.caption).foregroundStyle(.secondary)
                    Toggle("", isOn: Binding(get: { src.isEnabled }, set: { _ in appModel.toggleSource(src) }))
                        .labelsHidden()
                case .denied:
                    Button("Open Settings") { openSettings() }
                        .font(.caption.weight(.semibold)).tint(.headstartAccent)
                case .notDetermined:
                    Button("Connect") {
                        Task { await calendar.requestAccess(); await appModel.generate(force: true) }
                    }
                    .font(.caption.weight(.semibold)).tint(.headstartAccent)
                }
            }
        } else if src.kind == "mail" {
            Button {
                if store.isPro { appModel.toggleSource(src) } else { showPaywall = true }
            } label: {
                HStack {
                    Label("Mail keywords", systemImage: "envelope")
                        .foregroundStyle(.primary)
                    Spacer()
                    if store.isPro {
                        Toggle("", isOn: Binding(get: { src.isEnabled }, set: { _ in appModel.toggleSource(src) }))
                            .labelsHidden()
                    } else {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(Color.headstartAccent)
                    }
                }
            }
            .tint(.primary)
        } else {
            HStack {
                Label("Bills & Renewals", systemImage: "creditcard")
                Spacer()
                Text("\(bills.count)").font(.caption).foregroundStyle(.secondary)
                Toggle("", isOn: Binding(get: { src.isEnabled }, set: { _ in appModel.toggleSource(src) }))
                    .labelsHidden()
            }
        }
    }

    // MARK: Bills

    private var billsSection: some View {
        Section {
            if bills.isEmpty {
                Text("No bills yet. Add a renewal so Headstart can flag money collisions.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(bills) { bill in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(bill.name).font(.body.weight(.medium))
                            if bill.isDetected {
                                Text("auto").font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.headstartAccent)
                            }
                        }
                        Text("\(bill.amountText) · \(bill.cadenceValue.label) · due \(TimeFmt.dueText(bill.nextDue))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .onDelete { idx in idx.map { bills[$0] }.forEach(appModel.deleteBill) }

            Button { showAddBill = true } label: {
                Label("Add bill or renewal", systemImage: "plus.circle")
            }
            .tint(.headstartAccent)
        } header: {
            Text("Bills & renewals")
        }
    }

    // MARK: Deadlines

    private var deadlinesSection: some View {
        Section {
            if deadlines.isEmpty {
                Text("Add a deadline you said yes to but haven't scheduled yet.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(deadlines) { dl in
                HStack {
                    Button { appModel.toggleDeadline(dl) } label: {
                        Image(systemName: dl.isDone ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(dl.isDone ? Color.headstartAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dl.title).font(.body.weight(.medium))
                            .strikethrough(dl.isDone)
                            .foregroundStyle(dl.isDone ? .secondary : .primary)
                        Text("Due \(TimeFmt.dueText(dl.dueDate))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .onDelete { idx in idx.map { deadlines[$0] }.forEach(appModel.deleteDeadline) }

            Button { showAddDeadline = true } label: {
                Label("Add deadline", systemImage: "plus.circle")
            }
            .tint(.headstartAccent)
        } header: {
            Text("Deadlines")
        }
    }

    // MARK: Payday

    private var paydaySection: some View {
        Section {
            if let p = paydays.first {
                HStack {
                    Label("Payday", systemImage: "dollarsign.circle")
                    Spacer()
                    Text("Next \(TimeFmt.dueText(p.nextDate))").font(.caption).foregroundStyle(.secondary)
                }
                Button("Update payday") { showPayday = true }
                    .tint(.headstartAccent)
            } else {
                Button { showPayday = true } label: {
                    Label("Set your payday", systemImage: "dollarsign.circle")
                }
                .tint(.headstartAccent)
            }
        } header: {
            Text("Payday anchor")
        } footer: {
            Text("Knowing payday lets Headstart warn you when a charge lands before you get paid.")
        }
    }

    // MARK: Transparency

    private var transparencySection: some View {
        Section {
            Button { Task { await appModel.generate(force: true) } } label: {
                HStack {
                    Label("Re-read my week", systemImage: "arrow.clockwise")
                    Spacer()
                    if appModel.isSynthesizing { ProgressView() }
                }
            }
            .tint(.headstartAccent)
        } header: {
            Text("Transparency")
        } footer: {
            Text("Headstart sends only a compact, de-identified summary of the next 7 days — event times, bill amounts and due dates — to generate your heads-up. Your raw calendar and full event details never leave your device.")
        }
    }

    // MARK: Helpers

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - Add Bill sheet

struct AddBillSheet: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var amount = ""
    @State private var cadence: BillCadence = .monthly
    @State private var nextDue = Date.now

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (Double(amount) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Bill") {
                    TextField("Name (e.g. Cloud Storage)", text: $name)
                    HStack {
                        Text("$")
                        TextField("Amount", text: $amount)
                            .keyboardType(.decimalPad)
                    }
                    Picker("Cadence", selection: $cadence) {
                        ForEach(BillCadence.allCases) { c in Text(c.label).tag(c) }
                    }
                    DatePicker("Next due", selection: $nextDue, displayedComponents: .date)
                }
            }
            .navigationTitle("Add bill")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        appModel.addBill(name: name.trimmingCharacters(in: .whitespaces),
                                         amount: Double(amount) ?? 0,
                                         dueDay: Calendar.current.component(.day, from: nextDue),
                                         cadence: cadence, nextDue: nextDue)
                        Haptics.success()
                        Task { await appModel.generate(force: true) }
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - Add Deadline sheet

struct AddDeadlineSheet: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var dueDate = Calendar.current.date(byAdding: .day, value: 2, to: .now) ?? .now

    private var canSave: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("Deadline") {
                    TextField("What's due (e.g. Send the Q3 deck)", text: $title)
                    DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                }
            }
            .navigationTitle("Add deadline")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        appModel.addDeadline(title: title.trimmingCharacters(in: .whitespaces), dueDate: dueDate)
                        Haptics.success()
                        Task { await appModel.generate(force: true) }
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - Payday sheet

struct PaydaySheet: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var nextPayday = Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Next payday", selection: $nextPayday, displayedComponents: .date)
                } footer: {
                    Text("Headstart uses this to warn you when a charge lands before you're paid.")
                }
            }
            .navigationTitle("Payday")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        appModel.setPayday(dayOfMonth: Calendar.current.component(.day, from: nextPayday),
                                           next: nextPayday)
                        Haptics.success()
                        Task { await appModel.generate(force: true) }
                        dismiss()
                    }
                }
            }
        }
    }
}
