import SwiftUI

// MARK: - Section header

/// A small uppercase section label used inside cards and forms.
struct HeadstartSectionHeader: View {
    let title: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.headstartAccent)
            }
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(0.5)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Severity dot

struct SeverityDot: View {
    let severity: Severity
    var size: CGFloat = 10
    var body: some View {
        Circle()
            .fill(severity.tint)
            .frame(width: size, height: size)
    }
}

// MARK: - Meta chip (date / source)

struct MetaChip: View {
    let symbol: String
    let text: String
    var tint: Color = .secondary
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2.weight(.semibold))
            Text(text).font(.caption.weight(.medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.headstartField, in: Capsule())
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(.secondary)
            Text(title).font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - Warning card (the centerpiece of This Week)

struct WarningCard: View {
    let warning: Warning
    var onResolve: () -> Void = {}
    var onSnooze: () -> Void = {}
    var onDismiss: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: warning.categoryValue.symbol)
                    .font(.headline)
                    .foregroundStyle(warning.severityValue.tint)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(warning.headline)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(warning.explanation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                SeverityDot(severity: warning.severityValue)
                    .padding(.top, 6)
            }

            HStack(spacing: 8) {
                if let d = warning.firstRelatedDate {
                    MetaChip(symbol: "calendar", text: TimeFmt.dueText(d), tint: warning.severityValue.tint)
                }
                MetaChip(symbol: warning.sourceTagValue.symbol, text: warning.sourceTagValue.label)
                Spacer(minLength: 0)
            }

            if !warning.suggestedFix.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.caption).foregroundStyle(Color.headstartAccent)
                    Text(warning.suggestedFix)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.headstartAccent.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 10) {
                Button { Haptics.success(); onResolve() } label: {
                    Label("Resolve", systemImage: "checkmark")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.headstartAccent)
                .controlSize(.small)

                Button { Haptics.tap(); onSnooze() } label: {
                    Label("Snooze", systemImage: "clock")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
                .controlSize(.small)

                Spacer()

                Button { Haptics.tap(); onDismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
                .controlSize(.small)
            }
        }
        .padding(16)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Pro lock row

struct ProLockRow: View {
    let title: String
    let subtitle: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.headline)
                .foregroundStyle(Color.headstartAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color.headstartCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
